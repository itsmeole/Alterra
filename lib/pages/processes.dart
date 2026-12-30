import 'package:flutter/material.dart';

import '../parsers.dart';
import '../system.dart';
import '../widgets.dart';
import 'settings.dart';

enum Scope { user, system, all }

enum Order { cpu, memory, name }

/// One app (or native program) with all of its processes.
class ProcessGroup {
  ProcessGroup(this.name, this.app);

  final String name;
  final AppInfo? app;
  final processes = <ProcessRow>[];
  double cpu = 0; // percent of the whole device

  String get label => app?.label ?? name;
  bool get system => app?.system ?? true;
  int get memory => processes.fold(0, (sum, p) => sum + p.memory);
}

class ProcessesPage extends StatefulWidget {
  const ProcessesPage({super.key, required this.system, required this.active});

  final SystemService system;
  final bool active;

  @override
  State<ProcessesPage> createState() => _ProcessesPageState();
}

class _ProcessesPageState extends State<ProcessesPage> with WidgetsBindingObserver, Polling {
  List<ProcessGroup> _groups = [];
  List<AppInfo> _activeApps = []; // limited mode only
  Set<String> _protected = {};
  Map<int, double> _cpuTimes = {};
  DateTime? _lastSample;
  int _cores = 1;
  bool _loaded = false;
  String? _error;
  String _query = '';
  Scope _scope = Scope.user;
  Order _order = Order.memory;

  @override
  bool get pageActive => widget.active;

  @override
  Duration get interval => const Duration(seconds: 3);

  @override
  Future<void> onTick() async {
    try {
      final apps = await widget.system.apps();
      // Read each time: the default launcher or keyboard can change.
      _protected = await widget.system.protectedPackages();
      if (_cores == 1) {
        _cores = ((await widget.system.stats())['cores'] as List).length;
      }
      if (!widget.system.access.privileged) {
        if (!mounted) return;
        setState(() {
          _activeApps = apps.where((a) => !a.stopped).toList();
          _loaded = true;
          _error = null;
        });
        return;
      }
      final rows = parsePs(await widget.system.run('ps -A -w -o PID,UID,RSS,TIME+,NAME'));
      if (!mounted) return;
      setState(() {
        _groups = _group(rows, apps);
        _loaded = true;
        _error = null;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loaded = true;
          _error = '$error';
        });
      }
    }
  }

  List<ProcessGroup> _group(List<ProcessRow> rows, List<AppInfo> apps) {
    final byPackage = {for (final app in apps) app.package: app};
    final byUid = <int, AppInfo>{};
    for (final app in apps) {
      if (app.uid >= 10000) byUid[app.uid] = app;
    }

    final now = DateTime.now();
    final elapsed =
        _lastSample == null ? 0.0 : now.difference(_lastSample!).inMilliseconds / 1000;
    final groups = <String, ProcessGroup>{};

    for (final row in rows) {
      // Kernel threads use no user memory and cannot be stopped.
      if (row.memory == 0) continue;
      // App processes are named "package" or "package:suffix".
      final app = byPackage[row.name.split(':').first] ?? byUid[row.uid];
      final group = groups.putIfAbsent(
          app?.package ?? row.name, () => ProcessGroup(app?.package ?? row.name, app));
      group.processes.add(row);
      final previous = _cpuTimes[row.pid];
      if (previous != null && elapsed > 0) {
        group.cpu += ((row.cpuSeconds - previous) / elapsed / _cores * 100).clamp(0, 100);
      }
    }
    _cpuTimes = {for (final row in rows) row.pid: row.cpuSeconds};
    _lastSample = now;
    return groups.values.toList();
  }

  bool _matches(String label, String name, bool system) {
    if (_scope == Scope.user && system) return false;
    if (_scope == Scope.system && !system) return false;
    final query = _query.toLowerCase();
    return label.toLowerCase().contains(query) || name.toLowerCase().contains(query);
  }

  Future<void> _stop(ProcessGroup group) async {
    final app = group.app;
    final warning = app == null
        ? 'Proses native ini akan dimatikan. Sistem bisa menjadi tidak stabil.'
        : app.system
            ? 'Ini aplikasi sistem. Menghentikannya bisa mengganggu fungsi HP.'
            : 'Data yang belum disimpan bisa hilang.';
    if (!await confirm(context, 'Paksa berhenti ${group.label}?', warning, 'Paksa berhenti')) {
      return;
    }
    try {
      if (app != null) {
        await widget.system.forceStop(app.package);
      } else {
        for (final process in group.processes) {
          await widget.system.killProcess(process.pid);
        }
      }
      if (mounted) showMessage(context, '${group.label} dihentikan');
    } catch (error) {
      if (mounted) showMessage(context, 'Gagal: $error');
    }
    await tick();
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const Center(child: CircularProgressIndicator());
    final privileged = widget.system.access.privileged;

    final groups = _groups.where((g) => _matches(g.label, g.name, g.system)).toList()
      ..sort((a, b) => switch (_order) {
            Order.cpu => b.cpu.compareTo(a.cpu),
            Order.memory => b.memory.compareTo(a.memory),
            Order.name => a.label.toLowerCase().compareTo(b.label.toLowerCase()),
          });
    final activeApps = _activeApps.where((a) => _matches(a.label, a.package, a.system)).toList()
      ..sort((a, b) => a.label.toLowerCase().compareTo(b.label.toLowerCase()));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Cari proses',
              isDense: true,
              border: OutlineInputBorder(),
            ),
            onChanged: (value) => setState(() => _query = value),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            children: [
              Expanded(
                child: SegmentedButton<Scope>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: Scope.user, label: Text('Aplikasi')),
                    ButtonSegment(value: Scope.system, label: Text('Sistem')),
                    ButtonSegment(value: Scope.all, label: Text('Semua')),
                  ],
                  selected: {_scope},
                  onSelectionChanged: (value) => setState(() => _scope = value.first),
                ),
              ),
              if (privileged)
                PopupMenuButton<Order>(
                  icon: const Icon(Icons.sort),
                  initialValue: _order,
                  onSelected: (value) => setState(() => _order = value),
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: Order.cpu, child: Text('Urutkan: CPU')),
                    PopupMenuItem(value: Order.memory, child: Text('Urutkan: Memori')),
                    PopupMenuItem(value: Order.name, child: Text('Urutkan: Nama')),
                  ],
                ),
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        if (!privileged) AccessNotice(widget.system),
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(privileged
              ? '${groups.length} item · ${groups.fold(0, (n, g) => n + g.processes.length)} proses'
              : '${activeApps.length} aplikasi aktif'),
        ),
        Expanded(
          child: privileged
              ? ListView.builder(
                  itemCount: groups.length,
                  itemBuilder: (context, index) => _groupTile(groups[index]),
                )
              : ListView.builder(
                  itemCount: activeApps.length,
                  itemBuilder: (context, index) {
                    final app = activeApps[index];
                    return ListTile(
                      leading: AppIcon(widget.system, app.package),
                      title: Text(app.label),
                      subtitle: Text(app.package),
                      trailing: const Icon(Icons.open_in_new),
                      onTap: () => widget.system.openAppSettings(app.package),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _groupTile(ProcessGroup group) {
    final app = group.app;
    // Killing native processes needs root; adb access may only stop apps.
    final canStop =
        app == null ? widget.system.access.isRoot : !_protected.contains(app.package);
    return ExpansionTile(
      key: ValueKey(group.name),
      leading: AppIcon(widget.system, app?.package),
      title: Text(group.label, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text('CPU ${group.cpu.toStringAsFixed(1)}% · ${formatBytes(group.memory)}'),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(group.name),
        for (final process in group.processes)
          Text('PID ${process.pid} · ${formatBytes(process.memory)} · ${process.name}'),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: canStop ? () => _stop(group) : null,
          icon: const Icon(Icons.stop_circle_outlined),
          label: Text(canStop
              ? 'Paksa berhenti'
              : app == null
                  ? 'Butuh root'
                  : 'Dilindungi'),
        ),
      ],
    );
  }
}
