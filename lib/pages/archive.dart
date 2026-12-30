import 'dart:async';

import 'package:flutter/material.dart';

import '../system.dart';
import '../widgets.dart';

const archiveExtensions = ['zip', 'rar', '7z', 'tar', 'gz', 'bz2', 'xz', 'iso', 'apk', 'jar'];

bool isArchive(String name) => archiveExtensions.contains(name.split('.').last.toLowerCase());

/// Archives are handled by the app itself, so it needs its own access to storage.
Future<bool> _ensureAccess(BuildContext context, SystemService system) async {
  await system.refreshAccess();
  if (system.access.allFiles) return true;
  if (!context.mounted) return false;
  if (await confirm(context, 'Izin diperlukan',
      'Untuk membuat dan mengekstrak arsip, izinkan "Akses semua berkas", lalu ulangi.', 'Buka setelan')) {
    await system.requestAllFiles();
  }
  return false;
}

/// Runs the job behind a progress dialog; returns the error message, or null on success.
Future<String?> _follow(BuildContext context, SystemService system, String title) async {
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ProgressDialog(system: system, title: title),
  );
}

class _ProgressDialog extends StatefulWidget {
  const _ProgressDialog({required this.system, required this.title});

  final SystemService system;
  final String title;

  @override
  State<_ProgressDialog> createState() => _ProgressDialogState();
}

class _ProgressDialogState extends State<_ProgressDialog> {
  late final Timer _timer;
  double _progress = 0;
  bool _closed = false;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(milliseconds: 400), (_) => _poll());
  }

  Future<void> _poll() async {
    final status = await widget.system.archiveStatus();
    if (!mounted || _closed) return;
    if (status['running'] == true) {
      setState(() => _progress = status['progress'] as double);
    } else {
      _closed = true;
      Navigator.pop(context, status['error'] as String?);
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
        canPop: false,
        child: AlertDialog(
          title: Text(widget.title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LinearProgressIndicator(value: _progress == 0 ? null : _progress),
              const SizedBox(height: 8),
              Text('${(_progress * 100).round()}%'),
            ],
          ),
          actions: [
            TextButton(onPressed: widget.system.cancelArchive, child: const Text('Batalkan')),
          ],
        ),
      );
}

/// The card both archive dialogs use: fields on top, then two buttons side by side.
Widget _card(BuildContext context,
        {String? title, required List<Widget> children, required String action,
        required VoidCallback onAction}) =>
    Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 40, vertical: 24),
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (title != null) ListTile(title: Text(title)),
            ...children,
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.tonal(
                        onPressed: () => Navigator.pop(context), child: const Text('Batal')),
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: FilledButton(onPressed: onAction, child: Text(action))),
                ],
              ),
            ),
          ],
        ),
      ),
    );

Widget _field(TextEditingController controller, String hint,
        {bool secret = false, bool focus = false, ValueChanged<String>? onSubmitted}) =>
    Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: TextField(
        controller: controller,
        obscureText: secret,
        autofocus: focus,
        onSubmitted: onSubmitted,
        decoration: InputDecoration(hintText: hint, isDense: true),
      ),
    );

Future<String?> _askPassword(BuildContext context, String title) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (context) => _card(
      context,
      title: title,
      action: 'Ekstrak',
      onAction: () => Navigator.pop(context, controller.text),
      children: [
        _field(controller, 'Kata sandi',
            secret: true, focus: true, onSubmitted: (value) => Navigator.pop(context, value)),
      ],
    ),
  );
}

/// Extracts into a new folder beside the archive. Returns true when something was created.
Future<bool> extractArchive(BuildContext context, SystemService system, String path) async {
  if (!await _ensureAccess(context, system)) return false;
  var password = '';
  while (context.mounted) {
    await system.extract(path, password);
    if (!context.mounted) return false;
    final error = await _follow(context, system, 'Mengekstrak');
    if (!context.mounted) return false;
    if (error == null) {
      showMessage(context, 'Selesai diekstrak ke folder baru');
      return true;
    }
    if (error != 'PASSWORD' && !error.startsWith('Kata sandi salah')) {
      showMessage(context, error);
      return false;
    }
    final next = await _askPassword(
        context, error == 'PASSWORD' ? 'Arsip terkunci' : 'Kata sandi salah, coba lagi');
    if (next == null || next.isEmpty) return false;
    password = next;
  }
  return false;
}

Future<bool> compressFiles(BuildContext context, SystemService system, List<String> paths) async {
  if (!await _ensureAccess(context, system) || !context.mounted) return false;
  final first = paths.first.split('/').last;
  final name = TextEditingController(text: paths.length == 1 ? first.split('.').first : 'Arsip');
  final password = TextEditingController();
  var sevenZip = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        Widget format(bool value, String label, String hint) => ListTile(
              title: Text(label),
              subtitle: Text(hint),
              trailing: sevenZip == value ? const Icon(Icons.check) : null,
              onTap: () => setState(() => sevenZip = value),
            );
        return _card(
          context,
          action: 'Kompres',
          onAction: () => Navigator.pop(context, true),
          children: [
            _field(name, 'Nama arsip'),
            _field(password, 'Kata sandi (opsional)', secret: true),
            format(false, 'ZIP', 'Bisa dibuka di mana saja'),
            format(true, '7z', 'Lebih kecil, sandi lebih kuat'),
          ],
        );
      },
    ),
  );
  final title = name.text.trim();
  if (ok != true || !context.mounted) return false;
  if (title.isEmpty || title.contains('/') || title == '.' || title == '..') {
    showMessage(context, 'Nama arsip tidak valid');
    return false;
  }
  await system.compress(paths, title, sevenZip, password.text);
  if (!context.mounted) return false;
  final error = await _follow(context, system, 'Mengompres');
  if (context.mounted) showMessage(context, error ?? 'Arsip dibuat');
  return error == null;
}
