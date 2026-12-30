import 'package:flutter/material.dart';

import '../system.dart';
import '../widgets.dart';
import 'settings.dart';

class StartupApp {
  StartupApp(this.app, this.receivers, this.restricted);

  final AppInfo app;
  final List<BootReceiver> receivers;
  final bool restricted;

  bool get enabled => !restricted && receivers.any((r) => r.enabled);
}

class StartupPage extends StatefulWidget {
  const StartupPage({super.key, required this.system, required this.active});

  final SystemService system;
  final bool active;

  @override
  State<StartupPage> createState() => _StartupPageState();
}

class _StartupPageState extends State<StartupPage> {
  List<StartupApp>? _apps;
  Set<String> _protected = {};
  String? _error;
  bool _showSystem = false;
  bool _busy = false;
  String _loadedMode = '';

  @override
  void didUpdateWidget(StartupPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    final opened = widget.active && !oldWidget.active;
    final accessChanged = widget.active && widget.system.access.mode != _loadedMode;
    if (opened || accessChanged) _load();
  }

  Future<void> _load() async {
    _loadedMode = widget.system.access.mode;
    try {
      _protected = await widget.system.protectedPackages();
      final apps = {for (final app in await widget.system.apps()) app.package: app};
      final restricted = widget.system.access.privileged
          ? await widget.system.restrictedPackages()
          : <String>{};
      final receivers = <String, List<BootReceiver>>{};
      for (final receiver in await widget.system.bootReceivers()) {
        receivers.putIfAbsent(receiver.package, () => []).add(receiver);
      }
      final result = [
        for (final entry in receivers.entries)
          if (apps[entry.key] case final app?)
            StartupApp(app, entry.value, restricted.contains(entry.key)),
      ]..sort((a, b) => a.app.label.toLowerCase().compareTo(b.app.label.toLowerCase()));
      if (mounted) {
        setState(() {
          _apps = result;
          _error = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _apps ??= [];
          _error = '$error';
        });
      }
    }
  }

  Future<void> _change(StartupApp item, bool enabled, Future<void> Function() action) async {
    if (!enabled &&
        item.app.system &&
        !await confirm(
            context,
            'Nonaktifkan startup ${item.app.label}?',
            'Ini aplikasi sistem. Notifikasi, alarm, atau fungsi lain bisa berhenti bekerja.',
            'Nonaktifkan')) {
      return;
    }
    setState(() => _busy = true);
    try {
      await action();
    } catch (error) {
      if (mounted) showMessage(context, 'Gagal: $error');
    }
    await _load();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _toggleApp(StartupApp item, bool enabled) => _change(item, enabled, () async {
        final system = widget.system;
        if (!system.access.isRoot) {
          await system.setBackgroundAllowed(item.app.package, enabled);
          return;
        }
        for (final receiver in item.receivers) {
          await system.setReceiver(receiver, enabled);
        }
        if (enabled && item.restricted) {
          await system.setBackgroundAllowed(item.app.package, true);
        }
      });

  @override
  Widget build(BuildContext context) {
    final apps = _apps;
    if (apps == null) return const Center(child: CircularProgressIndicator());
    final access = widget.system.access;
    final visible = apps.where((a) => _showSystem || !a.app.system).toList();

    final explanation = access.isRoot
        ? 'Sakelar mematikan pemicu boot aplikasi.'
        : 'Matikan sakelar agar aplikasi tidak jalan sendiri di latar belakang.';

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (access.privileged)
            Padding(padding: const EdgeInsets.all(16), child: Text(explanation))
          else
            AccessNotice(widget.system),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ),
          SwitchListTile(
            title: const Text('Tampilkan aplikasi sistem'),
            value: _showSystem,
            onChanged: (value) => setState(() => _showSystem = value),
          ),
          const Divider(height: 1),
          for (final item in visible) _tile(item, access),
        ],
      ),
    );
  }

  Widget _tile(StartupApp item, Access access) {
    final locked = _protected.contains(item.app.package);
    // Without root a component that is already disabled cannot be turned back on.
    final componentsOff = item.receivers.every((r) => !r.enabled);
    final canToggle =
        access.privileged && !locked && !_busy && (access.isRoot || !componentsOff);
    final status = locked
        ? 'Dilindungi'
        : item.enabled
            ? 'Aktif'
            : item.restricted
                ? 'Dibatasi'
                : 'Nonaktif';
    final toggle = Switch(
      value: item.enabled,
      onChanged: canToggle ? (value) => _toggleApp(item, value) : null,
    );
    final title = Text(item.app.label);
    final subtitle = Text('$status · ${item.receivers.length} pemicu boot');
    final icon = AppIcon(widget.system, item.app.package);

    if (!access.isRoot) {
      return ListTile(
        leading: icon,
        title: title,
        subtitle: subtitle,
        trailing: toggle,
        onTap: () => widget.system.openAppSettings(item.app.package),
      );
    }
    return ExpansionTile(
      key: ValueKey(item.app.package),
      leading: icon,
      title: title,
      subtitle: subtitle,
      trailing: toggle,
      children: [
        for (final receiver in item.receivers)
          SwitchListTile(
            dense: true,
            title: Text(receiver.name),
            value: receiver.enabled,
            onChanged: locked || _busy
                ? null
                : (value) =>
                    _change(item, value, () => widget.system.setReceiver(receiver, value)),
          ),
      ],
    );
  }
}
