import 'package:flutter/material.dart';

import '../file_ops.dart';
import '../parsers.dart';
import '../system.dart';
import '../thumbnail.dart';
import '../widgets.dart';

const _stat = "-exec stat -c '%s|%Y|%F|%n' {} +";

// Android/data and obb belong to other apps, and both trashes are handled elsewhere.
const _skip = "\\( -path '$storageRoot/Android/data' -o -path '$storageRoot/Android/obb' "
    "-o -path '$trashFolder' -o -name '.trashed-*' \\) -prune -o";

Future<String> _read(SystemService system, String command) =>
    system.run(command, timeoutSeconds: 600, local: true);

String _date(DateTime? date) =>
    date == null ? '-' : '${date.day}/${date.month}/${date.year}';

/// Asks first; true when the files were moved to the trash or deleted.
Future<bool> _remove(BuildContext context, SystemService system, List<String> paths) async {
  final safe = paths.where(canModify).toList();
  if (safe.isEmpty) return false;
  final choice = await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('Hapus ${safe.length} berkas?'),
      content: const Text('Sampah Alterra masih bisa dikembalikan, tapi ruang baru lega setelah '
          'Sampah dikosongkan. Hapus permanen tidak bisa dibatalkan.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Batal')),
        TextButton(
            onPressed: () => Navigator.pop(context, 'delete'),
            child: const Text('Hapus permanen')),
        FilledButton(
            onPressed: () => Navigator.pop(context, 'trash'), child: const Text('Ke Sampah')),
      ],
    ),
  );
  if (choice == null) return false;
  try {
    await system.run(choice == 'trash' ? trashCommand(safe) : deleteCommand(safe),
        timeoutSeconds: 600, local: true);
  } catch (error) {
    if (context.mounted) showMessage(context, 'Gagal: $error');
  }
  return true;
}

/// A file with a checkbox; tapping the picture or name previews it.
class _FileRow extends StatelessWidget {
  const _FileRow(this.system, this.entry, this.selected, this.onToggle);

  final SystemService system;
  final FileEntry entry;
  final bool selected;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) => ListTile(
        leading: FileThumbnail(system, entry, size: 48),
        // Losing the newest of these means losing the chats on a reinstall.
        isThreeLine: entry.name.startsWith('msgstore'),
        title: Text(entry.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          '${formatBytes(entry.size)} · ${_date(entry.modified)}\n'
          '${entry.name.startsWith('msgstore') ? 'Cadangan chat WhatsApp\n' : ''}'
          '${parentOf(entry.path).replaceFirst(storageRoot, '')}',
          maxLines: 3,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Checkbox(value: selected, onChanged: (_) => onToggle()),
        onTap: () {
          if (!previewMedia(context, entry)) onToggle();
        },
      );
}

Widget _deleteBar(int count, int bytes, VoidCallback onPressed) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: count == 0 ? null : onPressed,
            child: Text(count == 0 ? 'Pilih berkas' : 'Hapus $count · ${formatBytes(bytes)}'),
          ),
        ),
      ),
    );

Widget _status(String? message) => Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: message == null
            ? const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  CircularProgressIndicator(),
                  SizedBox(height: 16),
                  Text('Memindai…'),
                ],
              )
            : Text(message, textAlign: TextAlign.center),
      ),
    );

/// Where the space went: the biggest files, copies of the same file and WhatsApp media.
class StoragePage extends StatelessWidget {
  const StoragePage({super.key, required this.system});

  final SystemService system;

  @override
  Widget build(BuildContext context) => DefaultTabController(
        length: 3,
        child: Scaffold(
          appBar: AppBar(
            title: const Text('Analisis penyimpanan'),
            bottom: const TabBar(
                tabs: [Tab(text: 'Besar'), Tab(text: 'Duplikat'), Tab(text: 'WhatsApp')]),
          ),
          body: !system.access.canBrowse
              ? Center(
                  child: FilledButton(
                      onPressed: system.requestAllFiles,
                      child: const Text('Izinkan akses berkas')),
                )
              : TabBarView(children: [
                  _LargeFiles(system,
                      command: 'find $storageRoot $_skip -type f -size +20M $_stat 2>/dev/null'
                          " | sort -t'|' -k1,1nr | head -n 200"),
                  _Duplicates(system),
                  _WhatsApp(system),
                ]),
        ),
      );
}

class _LargeFiles extends StatefulWidget {
  const _LargeFiles(this.system, {required this.command});

  final SystemService system;
  final String command;

  @override
  State<_LargeFiles> createState() => _LargeFilesState();
}

class _LargeFilesState extends State<_LargeFiles> with AutomaticKeepAliveClientMixin {
  List<FileEntry>? _files;
  String? _error;
  final _selected = <String>{};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    setState(() {
      _files = null;
      _error = null;
      _selected.clear();
    });
    try {
      final output = await _read(widget.system, widget.command);
      if (mounted) setState(() => _files = parseEntries(output));
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final files = _files;
    if (files == null) return _status(_error);
    if (files.isEmpty) return _status('Tidak ada berkas besar di sini.');
    final chosen = files.where((f) => _selected.contains(f.path)).toList();
    return Column(
      children: [
        Expanded(
          child: ListView.builder(
            itemCount: files.length,
            itemBuilder: (context, index) {
              final file = files[index];
              return _FileRow(widget.system, file, _selected.contains(file.path),
                  () => setState(() {
                        if (!_selected.remove(file.path)) _selected.add(file.path);
                      }));
            },
          ),
        ),
        _deleteBar(chosen.length, chosen.fold(0, (sum, f) => sum + f.size), () async {
          if (await _remove(context, widget.system, _selected.toList()) && mounted) _scan();
        }),
      ],
    );
  }
}

class _Duplicates extends StatefulWidget {
  const _Duplicates(this.system);

  final SystemService system;

  @override
  State<_Duplicates> createState() => _DuplicatesState();
}

class _DuplicatesState extends State<_Duplicates> with AutomaticKeepAliveClientMixin {
  List<List<FileEntry>>? _groups;
  String? _error;
  final _selected = <String>{};

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  /// Only files of equal size can be equal, so only those are read and hashed.
  Future<void> _scan() async {
    setState(() {
      _groups = null;
      _error = null;
      _selected.clear();
    });
    try {
      final output = await _read(
          widget.system, 'find $storageRoot $_skip -type f -size +1M $_stat 2>/dev/null; true');
      final bySize = <int, List<FileEntry>>{};
      for (final file in parseEntries(output)) {
        bySize.putIfAbsent(file.size, () => []).add(file);
      }
      final candidates = bySize.values.where((g) => g.length > 1).toList()
        ..sort((a, b) => b.first.size.compareTo(a.first.size));
      final files = [for (final group in candidates.take(300)) ...group];
      final hashes = StringBuffer();
      for (var i = 0; i < files.length && mounted; i += 25) {
        final batch = files.skip(i).take(25).map((f) => shellQuote(f.path)).join(' ');
        hashes.write(await _read(widget.system, 'md5sum $batch 2>/dev/null; true'));
      }
      if (mounted) setState(() => _groups = groupDuplicates(files, hashes.toString()));
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  void _toggle(List<FileEntry> group, FileEntry file) {
    if (_selected.contains(file.path)) {
      setState(() => _selected.remove(file.path));
    } else if (group.where((f) => !_selected.contains(f.path)).length > 1) {
      setState(() => _selected.add(file.path));
    } else {
      showMessage(context, 'Sisakan minimal satu salinan');
    }
  }

  /// Keeps the oldest copy of each group and ticks the rest.
  void _selectCopies() => setState(() {
        _selected.clear();
        for (final group in _groups!) {
          final oldest = group.reduce((a, b) =>
              (a.modified ?? DateTime(0)).isAfter(b.modified ?? DateTime(0)) ? b : a);
          _selected.addAll([for (final f in group) if (f != oldest) f.path]);
        }
      });

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final groups = _groups;
    if (groups == null) return _status(_error);
    if (groups.isEmpty) return _status('Tidak ada berkas ganda di atas 1 MB.');
    final chosen = [
      for (final group in groups)
        for (final f in group)
          if (_selected.contains(f.path)) f
    ];
    return Column(
      children: [
        TextButton(
            onPressed: _selectCopies, child: const Text('Pilih salinan, sisakan yang terlama')),
        Expanded(
          child: ListView.builder(
            itemCount: groups.length,
            itemBuilder: (context, index) {
              final group = groups[index];
              return Card(
                margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: Column(
                  children: [
                    for (final file in group)
                      _FileRow(widget.system, file, _selected.contains(file.path),
                          () => _toggle(group, file)),
                  ],
                ),
              );
            },
          ),
        ),
        _deleteBar(chosen.length, chosen.fold(0, (sum, f) => sum + f.size), () async {
          if (await _remove(context, widget.system, _selected.toList()) && mounted) _scan();
        }),
      ],
    );
  }
}

class _WhatsApp extends StatefulWidget {
  const _WhatsApp(this.system);

  final SystemService system;

  @override
  State<_WhatsApp> createState() => _WhatsAppState();
}

class _WhatsAppState extends State<_WhatsApp> with AutomaticKeepAliveClientMixin {
  List<FileEntry>? _folders;
  String? _error;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    try {
      // Both editions, old and new locations.
      final output = await _read(
          widget.system,
          'cd $storageRoot && for app in "Android/media/com.whatsapp/WhatsApp" '
          '"Android/media/com.whatsapp.w4b/WhatsApp Business" WhatsApp "WhatsApp Business"; do '
          'for d in "\$app"/Media/* "\$app"/Media/.[!.]* "\$app"/.Shared "\$app"/Databases; do '
          '[ -d "\$d" ] && du -sk "$storageRoot/\$d" 2>/dev/null; done; done; true');
      final folders = parseEntries(output).where((f) => f.size > 100 * 1024).toList()
        ..sort((a, b) => b.size.compareTo(a.size));
      if (mounted) setState(() => _folders = folders);
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final folders = _folders;
    if (folders == null) return _status(_error);
    if (folders.isEmpty) return _status('Tidak ada media WhatsApp di HP ini.');
    return ListView(
      children: [
        ListTile(
          title: const Text('Total'),
          trailing: Text(formatBytes(folders.fold(0, (sum, f) => sum + f.size))),
        ),
        for (final folder in folders)
          ListTile(
            leading: const Icon(Icons.folder),
            title: Text(folder.name),
            subtitle: Text(folder.path.contains('w4b') || folder.path.contains('Business')
                ? 'WhatsApp Business'
                : 'WhatsApp'),
            trailing: Text(formatBytes(folder.size)),
            onTap: () async {
              await Navigator.push(
                context,
                MaterialPageRoute<void>(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: Text(folder.name)),
                    body: _LargeFiles(widget.system,
                        command: 'find ${shellQuote(folder.path)} -type f ! -name .nomedia $_stat '
                            "2>/dev/null | sort -t'|' -k1,1nr | head -n 500"),
                  ),
                ),
              );
              if (mounted) _scan();
            },
          ),
      ],
    );
  }
}
