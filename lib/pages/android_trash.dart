import 'package:flutter/material.dart';

import '../file_ops.dart';
import '../parsers.dart';
import '../system.dart';
import '../thumbnail.dart';
import '../widgets.dart';

/// Photos and videos that the gallery deleted but Android still keeps until they expire.
class AndroidTrashPage extends StatefulWidget {
  const AndroidTrashPage({super.key, required this.system});

  final SystemService system;

  @override
  State<AndroidTrashPage> createState() => _AndroidTrashPageState();
}

class _AndroidTrashPageState extends State<AndroidTrashPage> {
  List<FileEntry>? _files;
  String? _error;
  bool _busy = false;
  final _selected = <String>{};

  @override
  void initState() {
    super.initState();
    _scan();
  }

  Future<void> _scan() async {
    try {
      final output = await widget.system.run(
          "find $storageRoot -type f -name '.trashed-*' -exec stat -c '%s|%Y|%F|%n' {} + "
          '2>/dev/null; true',
          timeoutSeconds: 300,
          local: true);
      // Soonest to disappear first.
      final files = parseEntries(output).where((f) => parseTrashed(f.name) != null).toList()
        ..sort((a, b) {
          final order =
              parseTrashed(a.name)!.expires.compareTo(parseTrashed(b.name)!.expires);
          return order != 0 ? order : b.size.compareTo(a.size);
        });
      if (mounted) {
        setState(() {
          _files = files;
          _selected.clear();
        });
      }
    } catch (error) {
      if (mounted) setState(() => _error = '$error');
    }
  }

  Future<void> _apply(String command, String done) async {
    setState(() => _busy = true);
    var message = done;
    try {
      await widget.system.run(command, timeoutSeconds: 1800, local: true);
    } catch (error) {
      message = 'Gagal: $error';
    }
    await _scan();
    if (!mounted) return;
    setState(() => _busy = false);
    showMessage(context, message);
  }

  Future<void> _delete() async {
    final paths = _selected.where(canModify).toList();
    if (!await confirm(context, 'Hapus ${paths.length} item permanen?',
        'Tidak bisa dikembalikan lagi.', 'Hapus')) {
      return;
    }
    await _apply(deleteCommand(paths), '${paths.length} item dihapus');
  }

  Widget _cell(FileEntry file) {
    final trashed = parseTrashed(file.name)!;
    final days = trashed.expires.difference(DateTime.now()).inDays;
    final selected = _selected.contains(file.path);
    void toggle() => setState(() {
          if (!_selected.remove(file.path)) _selected.add(file.path);
        });
    return InkWell(
      onTap: _selected.isEmpty
          ? () {
              if (!previewMedia(context, file)) toggle();
            }
          : toggle,
      onLongPress: toggle,
      child: Column(
        children: [
          Stack(
            children: [
              FileThumbnail(widget.system, file, size: 104),
              Positioned(
                right: 0,
                top: 0,
                child: Checkbox(value: selected, onChanged: (_) => toggle()),
              ),
            ],
          ),
          Text(trashed.name,
              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
          Text(days <= 0 ? 'hari ini' : '$days hari lagi',
              style: TextStyle(
                  fontSize: 11,
                  color: days <= 7 ? Theme.of(context).colorScheme.error : null)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final files = _files;
    final total = files?.fold(0, (sum, f) => sum + f.size) ?? 0;
    final size = files
            ?.where((f) => _selected.contains(f.path))
            .fold(0, (sum, f) => sum + f.size) ??
        0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Sampah HP'),
        actions: [
          if (files != null && files.isNotEmpty)
            TextButton(
              onPressed: () => setState(() {
                if (_selected.length == files.length) {
                  _selected.clear();
                } else {
                  _selected.addAll(files.map((f) => f.path));
                }
              }),
              child: Text(_selected.length == files.length ? 'Batal pilih' : 'Pilih semua'),
            ),
        ],
      ),
      body: files == null
          ? Center(child: _error == null ? const CircularProgressIndicator() : Text(_error!))
          : files.isEmpty
              ? const Center(child: Text('Sampah HP kosong.'))
              : Column(
                  children: [
                    if (_busy) const LinearProgressIndicator(),
                    Padding(
                      padding: const EdgeInsets.all(8),
                      child: Text('${files.length} item · ${formatBytes(total)}'),
                    ),
                    Expanded(
                      child: GridView.builder(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 130, mainAxisExtent: 148),
                        itemCount: files.length,
                        itemBuilder: (context, index) => _cell(files[index]),
                      ),
                    ),
                  ],
                ),
      bottomNavigationBar: _selected.isEmpty
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                          onPressed: _busy ? null : _delete, child: const Text('Hapus permanen')),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: _busy
                            ? null
                            : () => _apply(restoreCommand(_selected.toList()),
                                '${_selected.length} item dipulihkan'),
                        child: Text('Pulihkan · ${formatBytes(size)}'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
    );
  }
}
