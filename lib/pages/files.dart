import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../file_ops.dart';
import '../parsers.dart';
import '../prefs.dart';
import '../system.dart';
import '../thumbnail.dart';
import '../widgets.dart';
import 'android_trash.dart';
import 'archive.dart';
import 'settings.dart';
import 'viewer.dart';

const _root = '/storage/emulated/0';
const _statFormat = '%s|%Y|%F|%n';
const _safeFolder = '$_root/Download/Pemulihan';

/// Largest items first, limited so the result fits through the Shizuku channel.
String _statFind(String findArgs) =>
    "find $_root $findArgs -exec stat -c '$_statFormat' {} + 2>/dev/null"
    " | sort -t'|' -k1,1nr | head -n 400";

final _mapScan =
    'for d in $_root/* $_root/.[!.]* $_root/Android/data/*; do '
    '[ -d "\$d" ] && du -sk "\$d" 2>/dev/null; done | sort -nr | head -n 150';

final _hiddenScan =
    "find $_root -type d -name '.*' -prune -exec du -sk {} + 2>/dev/null"
    ' | sort -nr | head -n 150; '
    "${_statFind("-type f -name '.*' ! -name '.nomedia' -size +0")}";

final _noExtensionScan = _statFind("-type f ! -name '*.*' -size +50k");

// Folders where file managers commonly keep their private data.
final _fileManagerFolders =
    'for d in $_root/Android/data/com.mi.android.globalFileexplorer '
    '$_root/Android/data/com.android.fileexplorer '
    '$_root/Android/media/com.mi.android.globalFileexplorer '
    '$_root/Android/media/com.android.fileexplorer $_root/MIUI; do '
    '[ -d "\$d" ] && echo "0|0|directory|\$d"; done';

enum _Sort { size, date, name }

/// What the list showed before, so the back button can return to it without rescanning.
typedef _View = ({
  String title,
  String? browsing,
  _Sort sort,
  List<FileEntry> entries,
  String? summary,
  String? error,
});

class FilesPage extends StatefulWidget {
  const FilesPage(
      {super.key, required this.system, required this.active, required this.selection});

  final SystemService system;
  final bool active;

  /// (selected items, busy) so the home screen can swap its bottom bar.
  final ValueNotifier<(int, bool)> selection;

  @override
  State<FilesPage> createState() => FilesPageState();
}

class FilesPageState extends State<FilesPage> {
  final _history = <_View>[];

  @override
  void setState(VoidCallback fn) {
    super.setState(fn);
    widget.selection.value = (_selected.length, _working);
  }

  /// Returns false when there is nothing to go back to.
  bool goBack() {
    if (_selected.isNotEmpty) {
      setState(_selected.clear);
      return true;
    }
    if (_history.isEmpty) return false;
    final view = _history.removeLast();
    setState(() {
      _job++; // Ignore the result of a scan that is still running.
      _loading = false;
      _title = view.title;
      _browsing = view.browsing;
      _sort = view.sort;
      _selected.clear();
      _entries = view.entries;
      _summary = view.summary;
      _error = view.error;
    });
    return true;
  }

  List<FileEntry> _entries = [];
  String _title = '';
  String? _browsing;
  bool _loading = false;
  bool _started = false;
  String? _error;
  String? _summary;
  _Sort _sort = _Sort.name;
  int _job = 0;
  final _selected = <String>{};
  List<String> _clipboard = [];
  bool _cut = false;
  bool _working = false;

  @override
  void didUpdateWidget(FilesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && widget.system.access.canBrowse && !_started) {
      _started = true;
      _browse(_root);
    }
  }

  Future<void> _scan(String title, String command,
      {int timeoutSeconds = 240, String? browse, _Sort? sort, bool local = false}) async {
    final job = ++_job;
    final started = DateTime.now();
    // A view that is still loading is not worth returning to.
    if (!_loading && _title.isNotEmpty && (title != _title || browse != _browsing)) {
      _history.add((
        title: _title,
        browsing: _browsing,
        sort: _sort,
        entries: _entries,
        summary: _summary,
        error: _error,
      ));
      if (_history.length > 30) _history.removeAt(0);
    }
    setState(() {
      _selected.clear();
      _loading = true;
      _error = null;
      _title = title;
      _browsing = browse;
      _sort = sort ?? (browse != null ? _Sort.name : _Sort.size);
    });
    try {
      final output = await widget.system
          .run(command, timeoutSeconds: timeoutSeconds, local: local);
      if (!mounted || job != _job) return;
      final entries = parseEntries(output);
      final seconds = DateTime.now().difference(started).inMilliseconds / 1000;
      setState(() {
        _entries = entries;
        _summary = '${entries.length} item · ${seconds.toStringAsFixed(1)} dtk';
        _loading = false;
      });
    } catch (error) {
      if (!mounted || job != _job) return;
      setState(() {
        _entries = [];
        _summary = null;
        _error = '$error';
        _loading = false;
      });
    }
  }

  void _browse(String path) => _scan(
        path.replaceFirst(_root, 'Penyimpanan internal'),
        'find ${shellQuote(path)} -mindepth 1 -maxdepth 1 -exec stat -c '
        "'$_statFormat' {} + 2>/dev/null | head -n 1500",
        timeoutSeconds: 30,
        browse: path,
        // Only Android/data and obb are closed to the app itself.
        local: path != '$_root/Android' && !path.startsWith('$_root/Android/'),
      );

  void _up() {
    final path = _browsing;
    if (path == null || path == _root) return;
    _browse(path.substring(0, path.lastIndexOf('/')));
  }

  /// Selected paths that may be moved, renamed or deleted; null if any of them may not.
  List<String>? _modifiable() {
    if (_selected.every(canModify)) return _selected.toList();
    showMessage(context, 'Folder sistem tidak boleh diubah');
    return null;
  }

  /// Runs a file command with the list locked, then reloads it.
  Future<void> _apply(Future<String> Function() action) async {
    setState(() => _working = true);
    String message;
    try {
      message = await action();
    } catch (error) {
      message = 'Gagal: $error';
    }
    if (!mounted) return;
    setState(() {
      _working = false;
      _selected.clear();
    });
    showMessage(context, message);
    final folder = _browsing;
    if (folder != null) {
      _browse(folder);
    } else {
      // Search results cannot be reloaded cheaply; drop the items that are gone.
      final output = await widget.system.run(
          'for f in ${_entries.map((e) => shellQuote(e.path)).join(' ')}; do [ -e "\$f" ] && echo "\$f"; done; true');
      final left = output.split('\n').toSet();
      if (mounted) setState(() => _entries = _entries.where((e) => left.contains(e.path)).toList());
    }
  }

  void _take(bool cut) {
    final paths = cut ? _modifiable() : _selected.toList();
    if (paths == null) return;
    setState(() {
      _clipboard = paths;
      _cut = cut;
      _selected.clear();
    });
  }

  Future<void> _paste() async {
    final folder = _browsing!;
    if (isInside(folder, _clipboard)) {
      showMessage(context, 'Folder tidak bisa ditempel ke dalam dirinya sendiri');
      return;
    }
    final cut = _cut;
    // Moving something into the folder it is already in changes nothing.
    final sources = cut ? _clipboard.where((p) => parentOf(p) != folder).toList() : _clipboard;
    if (sources.isEmpty) {
      setState(() => _clipboard = []);
      return;
    }
    await _apply(() async {
      if (!cut) {
        final size = await widget.system.run(sizeCommand(sources), timeoutSeconds: 300);
        final bytes = (int.tryParse(size.split(RegExp(r'\s')).first) ?? 0) * 1024;
        final free = (await widget.system.stats())['storageFree'] as int;
        if (bytes + 300 * 1024 * 1024 > free) return 'Ruang penyimpanan kurang';
      }
      await widget.system.run(
          cut ? moveCommand(sources, folder) : copyCommand(sources, folder),
          timeoutSeconds: 1800);
      if (cut) _clipboard = [];
      return '${sources.length} item ${cut ? 'dipindahkan' : 'disalin'}';
    });
  }

  Future<void> _delete() async {
    final paths = _modifiable();
    if (paths == null) return;
    final inTrash = paths.every((p) => p.startsWith('$trashFolder/'));
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Hapus ${paths.length} item?'),
        content: Text(inTrash
            ? 'Item di Sampah akan dihapus permanen dan tidak bisa dikembalikan.'
            : 'Sampah menyimpan item di folder .AlterraSampah, masih bisa dikembalikan. '
                'Hapus permanen tidak bisa dibatalkan.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          TextButton(
              onPressed: () => Navigator.pop(context, 'delete'),
              child: const Text('Hapus permanen')),
          if (!inTrash)
            FilledButton(
                onPressed: () => Navigator.pop(context, 'trash'),
                child: const Text('Ke Sampah')),
        ],
      ),
    );
    if (choice == null || !mounted) return;
    await _apply(() async {
      await widget.system.run(
          choice == 'trash' ? trashCommand(paths) : deleteCommand(paths),
          timeoutSeconds: 600);
      return choice == 'trash' ? 'Dipindahkan ke Sampah' : 'Dihapus permanen';
    });
  }

  Future<String?> _askName(String title, String initial) async {
    final controller = TextEditingController(text: initial);
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: controller,
          autofocus: true,
          onSubmitted: (value) => Navigator.pop(context, value),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text),
              child: const Text('Simpan')),
        ],
      ),
    );
    if (name == null || !mounted) return null;
    final error = nameError(name);
    if (error != null) {
      showMessage(context, error);
      return null;
    }
    return name;
  }

  Future<void> _rename() async {
    final paths = _modifiable();
    if (paths == null) return;
    final source = paths.single;
    final old = source.substring(source.lastIndexOf('/') + 1);
    final name = await _askName('Ganti nama', old);
    if (name == null || name == old) return;
    await _apply(() async {
      await widget.system.run(renameCommand(source, name));
      return 'Nama diganti';
    });
  }

  Future<void> _newFolder() async {
    final folder = _browsing!;
    final name = await _askName('Folder baru', '');
    if (name == null) return;
    await _apply(() async {
      await widget.system.run(newFolderCommand(folder, name));
      return 'Folder dibuat';
    });
  }

  Future<void> _openTrash() async {
    try {
      await widget.system.run('mkdir -p ${shellQuote(trashFolder)}');
      if (mounted) _browse(trashFolder);
    } catch (error) {
      if (mounted) showMessage(context, 'Gagal: $error');
    }
  }

  Future<void> _openArchive(FileEntry entry) async {
    final extract = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.unarchive_outlined),
              title: const Text('Ekstrak di sini'),
              subtitle: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              onTap: () => Navigator.pop(context, true),
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('Rincian'),
              onTap: () => Navigator.pop(context, false),
            ),
          ],
        ),
      ),
    );
    if (extract == null || !mounted) return;
    if (extract) {
      await _archive(() => extractArchive(context, widget.system, entry.path));
    } else {
      _details(entry);
    }
  }

  void _toggle(FileEntry entry) => setState(() {
        if (!_selected.remove(entry.path)) _selected.add(entry.path);
      });

  void _details(FileEntry entry) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _FileSheet(system: widget.system, entry: entry),
      );

  /// Copies the selection where other apps may read it, then hands it over.
  Future<void> _share({bool view = false}) async {
    final chosen = _entries.where((e) => _selected.contains(e.path)).toList();
    if (chosen.any((e) => e.isDir)) {
      showMessage(context, 'Folder tidak bisa dikirim, pilih berkas saja');
      return;
    }
    setState(() => _working = true);
    try {
      final free = (await widget.system.stats())['storageFree'] as int;
      final total = chosen.fold(0, (sum, e) => sum + e.size);
      if (total + 300 * 1024 * 1024 > free) throw CommandException('Ruang penyimpanan kurang');
      final folder = '${await widget.system.cacheDir()}/share';
      await widget.system.run(
          'rm -rf ${shellQuote(folder)}; mkdir -p ${shellQuote(folder)} && '
          '${copyCommand([for (final e in chosen) e.path], folder)}',
          timeoutSeconds: 900);
      final copies = await widget.system.run('ls -1 ${shellQuote(folder)}');
      await widget.system.share(
          [for (final name in copies.split('\n')) if (name.isNotEmpty) '$folder/$name'],
          view: view);
      if (mounted) setState(_selected.clear);
    } catch (error) {
      if (mounted) showMessage(context, 'Gagal: $error');
    }
    if (mounted) setState(() => _working = false);
  }

  Future<void> _archive(Future<bool> Function() job) async {
    if (await job() && mounted) {
      setState(_selected.clear);
      final folder = _browsing;
      if (folder != null) _browse(folder);
    }
  }

  Widget _selectionHeader() => Row(
        children: [
          IconButton(
              icon: const Icon(Icons.close),
              tooltip: 'Batal',
              onPressed: () => setState(_selected.clear)),
          Expanded(
              child: Text('${_selected.length} item terpilih',
                  style: Theme.of(context).textTheme.titleLarge)),
          TextButton(
              onPressed: () => setState(() => _selected.addAll(_entries.map((e) => e.path))),
              child: const Text('Pilih semua')),
        ],
      );

  Widget selectionBar() {
    Widget action(IconData icon, String label, VoidCallback onPressed) => Expanded(
          child: InkWell(
            onTap: _working ? null : onPressed,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [Icon(icon), const SizedBox(height: 4), Text(label)],
              ),
            ),
          ),
        );
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainer,
      child: SafeArea(
        child: Row(
          children: [
            action(Icons.ios_share, 'Kirim', _share),
            action(Icons.drive_file_move_outline, 'Pindah', () => _take(true)),
            action(Icons.copy, 'Salin', () => _take(false)),
            action(Icons.delete_outline, 'Hapus', _delete),
            Expanded(
              child: Builder(
                builder: (button) => InkWell(
                  onTap: _working ? null : () => _more(button),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [Icon(Icons.more_horiz), SizedBox(height: 4), Text('Lainnya')],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The extra actions, rising from just above the bar that [button] sits in.
  Future<void> _more(BuildContext button) async {
    final top = (button.findRenderObject()! as RenderBox).localToGlobal(Offset.zero).dy;
    final bottom = MediaQuery.sizeOf(context).height - top + 8;
    final single = _selected.length == 1;
    final actions = <String, VoidCallback>{
      'Salin path': () async {
        await Clipboard.setData(ClipboardData(text: _selected.join('\n')));
        if (mounted) showMessage(context, 'Path disalin');
      },
      'Kompres': () =>
          _archive(() => compressFiles(context, widget.system, _selected.toList())),
      if (single && isArchive(_selected.single))
        'Ekstrak di sini': () =>
            _archive(() => extractArchive(context, widget.system, _selected.single)),
      if (single) ...{
        'Ganti nama': _rename,
        'Buka di aplikasi lain': () => _share(view: true),
        'Rincian': () => _details(_entries.firstWhere((e) => e.path == _selected.single)),
      },
    };
    final chosen = await showGeneralDialog<VoidCallback>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Tutup',
      barrierColor: Colors.black38,
      transitionDuration: const Duration(milliseconds: 180),
      pageBuilder: (menu, _, _) => Align(
        alignment: Alignment.bottomRight,
        child: Padding(
          padding: EdgeInsets.fromLTRB(48, 24, 8, bottom),
          child: Material(
            color: Theme.of(menu).colorScheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: SizedBox(
              width: 240,
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 8),
                children: [
                  for (final entry in actions.entries)
                    ListTile(
                        title: Text(entry.key),
                        onTap: () => Navigator.pop(menu, entry.value)),
                ],
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (_, animation, _, child) => FadeTransition(
        opacity: animation,
        child: SlideTransition(
          position: Tween(begin: const Offset(0, 0.12), end: Offset.zero)
              .animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
          child: child,
        ),
      ),
    );
    if (mounted) chosen?.call();
  }

  Widget _pasteBar() => Material(
        color: Theme.of(context).colorScheme.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Row(
            children: [
              Expanded(child: Text('${_clipboard.length} item ${_cut ? 'dipotong' : 'disalin'}')),
              TextButton(
                  onPressed: _working ? null : () => setState(() => _clipboard = []),
                  child: const Text('Batal')),
              FilledButton(
                  onPressed: _working || _loading || _browsing == null ? null : _paste,
                  child: const Text('Tempel di sini')),
            ],
          ),
        ),
      );

  Future<void> _copyPath() async {
    await Clipboard.setData(ClipboardData(text: _browsing!));
    if (mounted) showMessage(context, 'Path disalin');
  }

  /// Opens the path on the clipboard: a folder directly, a file through its folder.
  Future<void> _pastePath() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    var path = (data?.text ?? '').trim().split('\n').first.trim();
    if (path == '/sdcard' || path.startsWith('/sdcard/')) {
      path = path.replaceFirst('/sdcard', _root);
    }
    while (path.endsWith('/')) {
      path = path.substring(0, path.length - 1);
    }
    if (path != _root && !path.startsWith('$_root/')) {
      showMessage(context, 'Papan klip tidak berisi path penyimpanan internal');
      return;
    }
    try {
      final quoted = shellQuote(path);
      final kind = await widget.system.run(
          'if [ -d $quoted ]; then echo dir; elif [ -e $quoted ]; then echo file; else echo none; fi');
      if (!mounted) return;
      switch (kind.trim()) {
        case 'dir':
          _browse(path);
        case 'file':
          _browse(path.substring(0, path.lastIndexOf('/')));
        default:
          showMessage(context, 'Path tidak ditemukan');
      }
    } catch (error) {
      if (mounted) showMessage(context, 'Gagal: $error');
    }
  }

  String _two(int value) => value.toString().padLeft(2, '0');

  // Format for `touch -t`: YYYYMMDDhhmm.ss
  String _touchTime(DateTime t) =>
      '${t.year}${_two(t.month)}${_two(t.day)}${_two(t.hour)}${_two(t.minute)}.${_two(t.second)}';

  Future<void> _scanDates() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2015),
      lastDate: now,
      helpText: 'Berkas diubah pada rentang tanggal',
    );
    if (range == null) return;
    final end = DateTime(range.end.year, range.end.month, range.end.day, 23, 59, 59);
    const a = '/data/local/tmp/tm_from';
    const b = '/data/local/tmp/tm_to';
    final command = 'touch -t ${_touchTime(range.start)} $a; touch -t ${_touchTime(end)} $b; '
        '${_statFind('-type f -size +0 -newer $a ! -newer $b')}; rm -f $a $b';
    await _scan('Diubah ${range.start.day}/${range.start.month}/${range.start.year}'
        ' - ${end.day}/${end.month}/${end.year}', command);
  }

  Future<void> _searchName() async {
    final controller = TextEditingController();
    final query = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cari nama berkas'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Sebagian nama, misalnya foto'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
          FilledButton(
              onPressed: () => Navigator.pop(context, controller.text.trim()),
              child: const Text('Cari')),
        ],
      ),
    );
    if (query == null || query.isEmpty || !mounted) return;
    if (!RegExp(r'^[A-Za-z0-9 ._-]+$').hasMatch(query)) {
      showMessage(context, 'Gunakan huruf, angka, spasi, titik, garis bawah, atau tanda minus');
      return;
    }
    await _scan('Nama berisi "$query"', _statFind('-iname ${shellQuote('*$query*')}'));
  }

  List<FileEntry> get _sorted {
    final list = List.of(_entries);
    int byName(FileEntry a, FileEntry b) =>
        a.name.toLowerCase().compareTo(b.name.toLowerCase());
    list.sort((a, b) {
      if (_browsing != null && a.isDir != b.isDir) return a.isDir ? -1 : 1;
      return switch (_sort) {
        _Sort.size => b.size.compareTo(a.size),
        _Sort.date => (b.modified ?? DateTime(0)).compareTo(a.modified ?? DateTime(0)),
        _Sort.name => byName(a, b),
      };
    });
    return list;
  }

  String _date(DateTime? date) => date == null
      ? '-'
      : '${date.day}/${date.month}/${date.year} ${_two(date.hour)}:${_two(date.minute)}';

  @override
  Widget build(BuildContext context) {
    if (!widget.system.access.checked) return const Center(child: CircularProgressIndicator());
    if (!widget.system.access.canBrowse) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.folder_off_outlined, size: 48),
              const SizedBox(height: 12),
              const Text(
                'File manager butuh izin akses semua berkas. Folder Android/data butuh ADB.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: widget.system.requestAllFiles,
                child: const Text('Izinkan akses berkas'),
              ),
              TextButton(
                onPressed: () => openSettings(context, widget.system),
                child: const Text('Pengaturan'),
              ),
            ],
          ),
        ),
      );
    }
    if (!_started && widget.active) {
      _started = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _browse(_root));
    }

    final entries = _sorted;
    return Column(
      children: [
        if (_selected.isNotEmpty)
          _selectionHeader()
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Row(
              children: [
                IconButton(
                  onPressed: _browsing == null || _browsing == _root || _loading ? null : _up,
                  icon: const Icon(Icons.arrow_upward),
                  tooltip: 'Naik satu folder',
                ),
                Expanded(child: Text(_title, maxLines: 2, overflow: TextOverflow.ellipsis)),
                ValueListenableBuilder(
                  valueListenable: prefs.grid,
                  builder: (context, grid, _) => IconButton(
                    onPressed: () => prefs.setGrid(!grid),
                    icon: Icon(grid ? Icons.view_list : Icons.grid_view),
                    tooltip: grid ? 'Tampilan daftar' : 'Tampilan kisi',
                  ),
                ),
                IconButton(
                  onPressed: _menu,
                  icon: const Icon(Icons.article_outlined),
                  tooltip: 'Menu berkas',
                ),
              ],
            ),
          ),
        if (_working) const LinearProgressIndicator(),
        if (_loading) ...[
          const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(_browsing != null
                ? 'Memuat folder…'
                : 'Memindai… bisa makan waktu beberapa menit. Biarkan aplikasi tetap terbuka.'),
          ),
        ] else if (_error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          )
        else if (_summary != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Align(alignment: Alignment.centerLeft, child: Text(_summary!)),
          ),
        Expanded(
          child: ValueListenableBuilder(
            valueListenable: prefs.grid,
            builder: (context, grid, _) => grid
                ? GridView.builder(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: 100, mainAxisExtent: 112),
                    itemCount: entries.length,
                    itemBuilder: (context, index) => _cell(entries[index]),
                  )
                : ListView.builder(
                    itemCount: entries.length,
                    itemBuilder: (context, index) => _tile(entries[index]),
                  ),
          ),
        ),
        if (_clipboard.isNotEmpty && _selected.isEmpty) _pasteBar(),
      ],
    );
  }

  /// Every folder shortcut and search, in one grid.
  Future<void> _menu() async {
    final inFolder = _browsing != null;
    final idle = !_loading && !_working;
    final items = <(IconData, String, VoidCallback?)>[
      (Icons.create_new_folder_outlined, 'Folder baru', inFolder && idle ? _newFolder : null),
      (Icons.search, 'Cari nama', idle ? _searchName : null),
      (Icons.copy, 'Salin path', inFolder ? _copyPath : null),
      (Icons.content_paste_go, 'Buka path', idle ? _pastePath : null),
      (Icons.phone_android, 'Internal', idle ? () => _browse(_root) : null),
      (Icons.folder_special_outlined, 'Android/data',
          idle ? () => _browse('$_root/Android/data') : null),
      (
        Icons.drive_folder_upload_outlined,
        'File Manager',
        idle
            ? () => _scan('Folder File Manager', _fileManagerFolders,
                timeoutSeconds: 30, sort: _Sort.name)
            : null
      ),
      (Icons.gps_fixed, 'Pelacak', widget.system.startTracker),
      (Icons.pie_chart_outline, 'Peta', idle ? () => _scan('Folder terbesar', _mapScan) : null),
      (Icons.visibility_off_outlined, 'Tersembunyi',
          idle ? () => _scan('Tersembunyi', _hiddenScan) : null),
      (
        Icons.help_outline,
        'Tanpa ekstensi',
        idle ? () => _scan('Berkas tanpa ekstensi (>50 KB)', _noExtensionScan) : null
      ),
      (Icons.date_range, 'Tanggal', idle ? _scanDates : null),
      (Icons.delete_outline, 'Sampah', idle ? _openTrash : null),
      (
        Icons.auto_delete_outlined,
        'Sampah HP',
        () async {
          await Navigator.push(context,
              MaterialPageRoute<void>(builder: (_) => AndroidTrashPage(system: widget.system)));
          if (mounted && _browsing != null) _browse(_browsing!);
        }
      ),
    ];
    final chosen = await showModalBottomSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) {
        final disabled = Theme.of(sheet).disabledColor;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                GridView.count(
                  crossAxisCount: 4,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  children: [
                    for (final (icon, label, action) in items)
                      InkWell(
                        borderRadius: BorderRadius.circular(16),
                        onTap: action == null ? null : () => Navigator.pop(sheet, action),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(icon, color: action == null ? disabled : null),
                            const SizedBox(height: 6),
                            Text(label,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: 12, color: action == null ? disabled : null)),
                          ],
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                SegmentedButton<_Sort>(
                  segments: const [
                    ButtonSegment(value: _Sort.name, label: Text('Nama')),
                    ButtonSegment(value: _Sort.size, label: Text('Ukuran')),
                    ButtonSegment(value: _Sort.date, label: Text('Tanggal')),
                  ],
                  selected: {_sort},
                  onSelectionChanged: (value) {
                    setState(() => _sort = value.first);
                    Navigator.pop(sheet);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
    if (mounted) chosen?.call();
  }

  Widget _tile(FileEntry entry) {
    final parent = entry.path.substring(0, entry.path.lastIndexOf('/'));
    return ListTile(
      dense: true,
      leading: Icon(entry.isDir ? Icons.folder : Icons.insert_drive_file_outlined,
          color: entry.hidden ? Colors.amber : null),
      title: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${entry.name.startsWith('.thumb_') ? 'Thumbnail (buram) · ' : ''}'
        '${formatBytes(entry.size)} · ${_date(entry.modified)}'
        '${_browsing == null ? '\n${parent.replaceFirst(_root, '')}' : ''}',
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
      selected: _selected.contains(entry.path),
      trailing: _selected.isNotEmpty
          ? Checkbox(value: _selected.contains(entry.path), onChanged: (_) => _toggle(entry))
          : entry.hidden
              ? const Icon(Icons.visibility_off, size: 18)
              : null,
      onTap: () => _tap(entry),
      onLongPress: _working ? null : () => _toggle(entry),
    );
  }

  void _tap(FileEntry entry) {
    if (_working) return;
    if (_selected.isNotEmpty) {
      _toggle(entry);
    } else if (entry.isDir) {
      if (!_loading) _browse(entry.path);
    } else if (isArchive(entry.name)) {
      _openArchive(entry);
    } else {
      _details(entry);
    }
  }

  Widget _cell(FileEntry entry) {
    final selected = _selected.contains(entry.path);
    final colors = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _tap(entry),
      onLongPress: _working ? null : () => _toggle(entry),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          color: selected ? colors.secondaryContainer : null,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          children: [
            Stack(
              children: [
                FileThumbnail(widget.system, entry, size: 64),
                if (selected)
                  Positioned(
                      right: 0,
                      bottom: 0,
                      child: Icon(Icons.check_circle, color: colors.secondary)),
              ],
            ),
            const SizedBox(height: 4),
            Text(entry.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

class _FileSheet extends StatefulWidget {
  const _FileSheet({required this.system, required this.entry});

  final SystemService system;
  final FileEntry entry;

  @override
  State<_FileSheet> createState() => _FileSheetState();
}

class _FileSheetState extends State<_FileSheet> {
  FileType? _type;
  bool _detected = false;
  bool _busy = false;
  String? _message;

  FileEntry get _entry => widget.entry;

  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    String? message;
    try {
      message = await action();
    } catch (error) {
      message = 'Gagal: $error';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _message = message;
      });
    }
  }

  Future<String?> _detect() async {
    final output = await widget.system
        .run('head -c 16 ${shellQuote(_entry.path)} | od -An -tx1 -v');
    _type = detectFileType(parseHexBytes(output));
    _detected = true;
    return null;
  }

  bool get _isThumbnail => _entry.name.startsWith('.thumb_');

  /// Copies the file into the app's cache and shows it; the original is only read.
  Future<String?> _open() async {
    if (!_detected) await _detect();
    final type = _type;
    final image = const ['jpg', 'png', 'gif', 'webp', 'heic'].contains(type?.extension);
    final playable =
        const ['mp4', 'mov', 'mkv', 'avi', 'm4a', 'mp3', 'ogg', 'wav', 'flac'].contains(type?.extension);
    if (!image && !playable) return 'Bukan gambar, video, atau audio yang bisa dibuka.';
    final free = (await widget.system.stats())['storageFree'] as int;
    if (_entry.size + 300 * 1024 * 1024 > free) {
      return 'Ruang penyimpanan kurang untuk membuat pratinjau.';
    }
    final path = '${await widget.system.cacheDir()}/preview.${type!.extension}';
    await widget.system.run('cp ${shellQuote(_entry.path)} ${shellQuote(path)}', timeoutSeconds: 900);
    final file = File(path);
    if (!mounted) return null;
    // The same path is reused, so an older picture must not come from the image cache.
    await FileImage(file).evict();
    if (!mounted) return null;
    await Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => MediaViewer(file: file, name: _entry.name, isImage: image),
      ),
    );
    if (await file.exists()) await file.delete();
    return null;
  }

  Future<String?> _copy() async {
    final free = (await widget.system.stats())['storageFree'] as int;
    // Leave room for the system: a nearly full phone must not be filled completely.
    if (_entry.size + 300 * 1024 * 1024 > free) {
      return 'Ruang penyimpanan kurang untuk menyalin berkas ini dengan aman.';
    }
    var name = _entry.path.startsWith('$_root/')
        ? _entry.path.substring(_root.length + 1).replaceAll('/', '_')
        : _entry.name;
    if (name.length > 120) name = name.substring(name.length - 120);
    // Without the right extension the gallery does not list the copy.
    if (!_entry.isDir && !_detected) await _detect();
    final extension = _type?.extension;
    if (!_entry.isDir && extension != null && !name.toLowerCase().endsWith('.$extension')) {
      name = '$name.$extension';
    }
    final target = '$_safeFolder/$name';
    // Large files and folders take far longer than the default limit.
    await widget.system.run(
        'mkdir -p ${shellQuote(_safeFolder)} && cp -r ${shellQuote(_entry.path)} ${shellQuote(target)}',
        timeoutSeconds: 900);
    if (mounted) await _showCopied(name, target);
    return 'Disalin ke Download/Pemulihan/$name';
  }

  Future<void> _showCopied(String name, String target) => showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.check_circle, color: Colors.green, size: 48),
          title: const Text('Berhasil disalin'),
          content: Text('$name\n\nTersimpan di Download/Pemulihan. Berkas asli tidak diubah.'),
          actions: [
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: target));
                if (context.mounted) showMessage(context, 'Path disalin');
              },
              child: const Text('Salin path'),
            ),
            FilledButton(onPressed: () => Navigator.pop(context), child: const Text('OK')),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final date = _entry.modified;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_entry.name, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            SelectableText(_entry.path),
            const SizedBox(height: 8),
            Text('Ukuran: ${formatBytes(_entry.size)}'
                '${date == null ? '' : '\nDiubah: $date'}'
                '${_entry.hidden ? '\nTersembunyi' : ''}'),
            if (_detected) ...[
              const SizedBox(height: 8),
              Text(
                _type == null
                    ? 'Jenis: tidak dikenali. Isinya mungkin terenkripsi atau berformat khusus.'
                    : 'Jenis: ${_type!.label}. Berkas ini kemungkinan bisa dibuka setelah '
                        'disalin dengan ekstensi .${_type!.extension}.',
              ),
            ],
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!),
            ],
            if (_busy) const Padding(
              padding: EdgeInsets.only(top: 12),
              child: LinearProgressIndicator(),
            ),
            if (_isThumbnail) ...[
              const SizedBox(height: 8),
              Text(
                'Ini thumbnail kecil, jadi buram. Berkas aslinya bernama sama tanpa awalan '
                '".thumb_", kalau masih ada.',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
            const SizedBox(height: 12),
            if (!_entry.isDir)
              FilledButton.tonalIcon(
                onPressed: _busy ? null : () => _run(_open),
                icon: const Icon(Icons.play_circle_outline),
                label: const Text('Buka'),
              ),
            if (!_entry.isDir)
              OutlinedButton(
                onPressed: _busy ? null : () => _run(_detect),
                child: const Text('Deteksi jenis berkas'),
              ),
            OutlinedButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _entry.path));
                if (context.mounted) showMessage(context, 'Path disalin');
              },
              child: const Text('Salin path'),
            ),
            FilledButton(
              onPressed: _busy ? null : () => _run(_copy),
              child: const Text('Salin ke Download/Pemulihan'),
            ),
          ],
        ),
      ),
    );
  }
}
