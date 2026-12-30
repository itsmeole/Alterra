import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import '../file_ops.dart';
import '../parsers.dart';
import '../system.dart';
import '../widgets.dart';
import 'settings.dart';

/// Cleans only what is safe to lose: background processes, app caches, and, when chosen,
/// installer files and Alterra's own trash. Photos, documents and thumbnails are never touched.
class CleanerPage extends StatefulWidget {
  const CleanerPage({super.key, required this.system});

  final SystemService system;

  @override
  State<CleanerPage> createState() => _CleanerPageState();
}

class _CleanerPageState extends State<CleanerPage> {
  bool _busy = true;
  bool _ram = true;
  bool _cache = true;
  bool _apk = false;
  bool _trash = false;
  int? _cacheBytes;
  List<(String, int)> _cacheApps = [];
  List<(String, int)> _processes = [];
  List<FileEntry> _trashItems = [];
  Map<String, AppInfo> _apps = {};
  List<FileEntry> _installers = [];
  int _trashBytes = 0;
  int _available = 0;

  bool get _privileged => widget.system.access.privileged;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<String> _try(String command) async {
    try {
      return await widget.system.run(command, timeoutSeconds: 120);
    } catch (_) {
      return '';
    }
  }

  Future<void> _scan() async {
    final stats = await widget.system.stats();
    final disk = _privileged
        ? await _try('dumpsys diskstats | grep -E "^(App Cache Size|Package Names|Cache Sizes):"; true')
        : '';
    final memory = _privileged ? await _try('dumpsys meminfo; true') : '';
    final apps = {for (final app in await widget.system.apps()) app.package: app};
    final apk = await _try('find $storageRoot/Download -type f -iname \'*.apk\' '
        '-exec stat -c \'%s|%Y|%F|%n\' {} + 2>/dev/null; true');
    final bin = shellQuote(trashFolder);
    final trash = await _try('du -sk $bin 2>/dev/null; true');
    final trashItems = await _try('du -sk $bin/* $bin/.[!.]* 2>/dev/null; true');
    if (!mounted) return;
    final cache = RegExp(r'App Cache Size:\s*(\d+)').firstMatch(disk);
    setState(() {
      _available = stats['ramAvailable'] as int;
      _cacheBytes = cache == null ? null : int.parse(cache[1]!);
      _installers = parseEntries(apk);
      _apps = apps;
      _cacheApps = parseCacheSizes(disk);
      _processes = parseCachedProcesses(memory);
      _trashItems = parseEntries(trashItems).where((e) => e.name != '.nomedia').toList()
        ..sort((a, b) => b.size.compareTo(a.size));
      _trashBytes = parseEntries(trash).fold(0, (sum, e) => sum + e.size);
      if (_installers.isEmpty) _apk = false;
      if (_trashBytes == 0) _trash = false;
      _busy = false;
    });
  }

  Future<void> _clean() async {
    final installers = _apk ? _installers.map((e) => e.path).where(canModify).toList() : <String>[];
    if ((installers.isNotEmpty || _trash) &&
        !await confirm(
            context,
            'Hapus permanen?',
            [
              for (final path in installers.take(8)) path.split('/').last,
              if (installers.length > 8) 'dan ${installers.length - 8} file lain',
              if (_trash) 'Seluruh isi Sampah Alterra',
            ].join('\n'),
            'Hapus')) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    // What to say while it runs, and the command. Android itself picks which processes are safe.
    final steps = <(String, String)>[
      if (_ram && _privileged) ('Menutup proses latar', 'am kill-all'),
      if (_cache && _privileged) ('Menghapus cache', 'pm trim-caches 999999999999'),
      if (installers.isNotEmpty) ('Menghapus file APK', deleteCommand(installers)),
      if (_trash) ('Mengosongkan Sampah', deleteCommand([trashFolder])),
    ];
    final ram = _ram && _privileged;
    final storage = (_cache && _privileged) || installers.isNotEmpty || _trash;
    final progress = ValueNotifier(const CleanProgress('Menyiapkan', 0));
    final sheet = showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      isDismissible: false,
      enableDrag: false,
      builder: (context) => _ProgressSheet(progress),
    );
    final failed = <String>[];
    String result;
    try {
      final before = await widget.system.stats();
      for (var i = 0; i < steps.length; i++) {
        final (label, command) = steps[i];
        progress.value = CleanProgress(label, i / steps.length);
        // Quick steps stay on screen long enough to be read.
        final pause = Future<void>.delayed(const Duration(milliseconds: 900));
        try {
          await widget.system.run(command, timeoutSeconds: 600);
        } catch (_) {
          failed.add(label);
        }
        await pause;
      }
      progress.value = const CleanProgress('Menghitung hasil', 1);
      await Future<void>.delayed(const Duration(seconds: 1));
      final after = await widget.system.stats();
      String gain(String key) =>
          formatBytes(((after[key] as int) - (before[key] as int)).clamp(0, 1 << 62));
      result = [
        if (ram) 'RAM bertambah ${gain('ramAvailable')}',
        if (storage) 'Penyimpanan bertambah ${gain('storageFree')}',
        if (failed.isNotEmpty) 'Gagal: ${failed.join(', ')}',
      ].join('\n');
    } catch (error) {
      result = 'Gagal: $error';
    }
    progress.value = CleanProgress(result, 1, done: true, failed: failed.isNotEmpty);
    await sheet;
    progress.dispose();
    if (mounted) await _scan();
  }

  /// A list of exactly what an option covers.
  void _details(String title, String note, List<Widget> rows) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.7,
            child: ListView(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(title, style: Theme.of(context).textTheme.titleLarge),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(note),
                ),
                ...rows,
              ],
            ),
          ),
        ),
      );

  Widget _app(String name, int bytes, {bool opens = false}) {
    // Processes are named "package" or "package:suffix".
    final package = name.split(':').first;
    final app = _apps[package];
    return ListTile(
      leading: AppIcon(widget.system, app?.package),
      title: Text(app?.label ?? name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      trailing: Text(formatBytes(bytes)),
      onTap: opens && app != null ? () => widget.system.openAppSettings(package) : null,
    );
  }

  Widget _file(FileEntry entry) => ListTile(
        dense: true,
        leading: Icon(entry.isDir ? Icons.folder : Icons.insert_drive_file_outlined),
        title: Text(entry.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        trailing: Text(formatBytes(entry.size)),
      );

  Widget _option(String title, String detail, bool value, bool enabled, ValueChanged<bool> set,
          VoidCallback? show) =>
      CheckboxListTile(
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(title),
        subtitle: Text(detail),
        secondary: IconButton(
          icon: const Icon(Icons.chevron_right),
          tooltip: 'Detail $title',
          onPressed: _busy ? null : show,
        ),
        value: enabled && value,
        onChanged: enabled && !_busy ? (v) => setState(() => set(v!)) : null,
      );

  @override
  Widget build(BuildContext context) {
    final something = (_privileged && (_ram || _cache)) || _apk || _trash;
    return Scaffold(
      appBar: AppBar(title: const Text('Bersihkan')),
      body: ListView(
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (!_privileged) AccessNotice(widget.system),
          _option(
            'RAM',
            'Tutup proses latar. Tersedia ${formatBytes(_available)}',
            _ram,
            _privileged,
            (v) => _ram = v,
            _processes.isEmpty
                ? null
                : () => _details(
                    'Proses latar',
                    'Perkiraan yang akan ditutup. Yang sedang dipakai tidak disentuh.',
                    [for (final (name, bytes) in _processes) _app(name, bytes)]),
          ),
          _option(
            'Cache aplikasi',
            _cacheBytes == null
                ? 'Data sementara, dibuat lagi oleh aplikasi'
                : 'Sekitar ${formatBytes(_cacheBytes!)}. Login dan data tetap ada',
            _cache,
            _privileged,
            (v) => _cache = v,
            _cacheApps.isEmpty
                ? null
                : () => _details(
                    'Cache per aplikasi',
                    'Dicatat sistem secara berkala, jadi bisa sedikit berbeda. Ketuk aplikasi '
                        'kalau hanya ingin membersihkan yang itu lewat Setelan.',
                    [for (final (name, bytes) in _cacheApps) _app(name, bytes, opens: true)]),
          ),
          _option(
            'File installer APK',
            '${_installers.length} file di Download · '
                '${formatBytes(_installers.fold(0, (sum, e) => sum + e.size))}',
            _apk,
            _installers.isNotEmpty,
            (v) => _apk = v,
            _installers.isEmpty
                ? null
                : () => _details('File APK', 'Akan dihapus permanen.',
                    [for (final entry in _installers) _file(entry)]),
          ),
          _option(
            'Sampah Alterra',
            formatBytes(_trashBytes),
            _trash,
            _trashBytes > 0,
            (v) => _trash = v,
            _trashItems.isEmpty
                ? null
                : () => _details('Isi Sampah', 'Akan dihapus permanen.',
                    [for (final entry in _trashItems) _file(entry)]),
          ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              onPressed: _busy || !something ? null : _clean,
              child: const Text('Bersihkan'),
            ),
          ),
        ],
      ),
    );
  }
}

class CleanProgress {
  const CleanProgress(this.message, this.value, {this.done = false, this.failed = false});

  final String message;
  final double value;
  final bool done;
  final bool failed;
}

/// Rocket and progress bar while cleaning, then a check mark with what was gained.
class _ProgressSheet extends StatelessWidget {
  const _ProgressSheet(this.progress);

  final ValueNotifier<CleanProgress> progress;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: progress,
        builder: (context, state, _) => PopScope(
          // Leaving half way would hide work that keeps running.
          canPop: state.done,
          child: SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    height: 220,
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 500),
                      child: !state.done
                          ? const _Rocket()
                          : state.failed
                              ? const Icon(Icons.error_outline, size: 120, color: Colors.red)
                              : const _Success(),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(state.message,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 16),
                  if (state.done)
                    FilledButton(
                        onPressed: () => Navigator.pop(context), child: const Text('Selesai'))
                  else
                    LinearProgressIndicator(value: state.value == 0 ? null : state.value),
                ],
              ),
            ),
          ),
        ),
      );
}

class _Rocket extends StatelessWidget {
  const _Rocket();

  @override
  Widget build(BuildContext context) => Center(
        child: Container(
          width: 200,
          height: 200,
          // The animation brings its own white rectangle; trim it to the circle.
          clipBehavior: Clip.antiAlias,
          // The rocket is black line art, so it needs a light backdrop.
          decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
          child: Lottie.asset('assets/rocket.json', fit: BoxFit.cover),
        ),
      );
}

/// The check mark lands like jelly: it stretches wide and tall in turn, less each time.
class _Success extends StatelessWidget {
  const _Success();

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 1400),
        builder: (context, time, check) {
          final grow = Curves.easeOutCubic.transform((time / 0.3).clamp(0.0, 1.0));
          final wobble = math.sin(time * math.pi * 7) * math.exp(-time * 3.5) * 0.35;
          final size = 0.3 + 0.7 * grow;
          return Transform.scale(
            scaleX: size * (1 + wobble),
            scaleY: size * (1 - wobble),
            child: check,
          );
        },
        // The drawing only fills the middle of its canvas, so it is rendered oversized.
        child: OverflowBox(
          maxWidth: 380,
          maxHeight: 380,
          child: Lottie.asset('assets/check.json', width: 380, height: 380, repeat: false),
        ),
      );
}
