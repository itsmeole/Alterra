import 'package:flutter/material.dart';

import '../parsers.dart';
import '../system.dart';
import '../widgets.dart';
import 'cleaner.dart';
import 'storage.dart';

const _sensorNames = {'SKIN': 'Bodi HP', 'BATTERY': 'Baterai'};

class PerformancePage extends StatefulWidget {
  const PerformancePage({super.key, required this.system, required this.active});

  final SystemService system;
  final bool active;

  @override
  State<PerformancePage> createState() => _PerformancePageState();
}

class _PerformancePageState extends State<PerformancePage>
    with WidgetsBindingObserver, Polling {
  Map<String, dynamic>? _stats;
  Map<String, CpuTicks> _ticks = {};
  Map<String, double> _usage = {};
  final _cpu = <double>[];
  final _ram = <double>[];
  final _download = <double>[];
  final _upload = <double>[];
  final _gpu = <double>[]; // load, or temperature where load is not readable
  Sensors _sensors = const Sensors();
  String? _gpuName;
  int? _lastRx, _lastTx;
  DateTime? _lastSample;
  bool _measured = false; // whether _cpu holds real usage or the frequency estimate

  @override
  bool get pageActive => widget.active;

  @override
  Duration get interval => const Duration(milliseconds: 1500);

  void _push(List<double> history, double value) {
    history.add(value);
    if (history.length > HistoryChart.capacity) history.removeAt(0);
  }

  @override
  Future<void> onTick() async {
    final stats = await widget.system.stats();
    var ticks = <String, CpuTicks>{};
    if (widget.system.access.privileged) {
      try {
        ticks = parseProcStat(await widget.system.run('cat /proc/stat'));
      } catch (_) {
        // Access was withdrawn mid-refresh; fall back to the frequency estimate.
      }
    }
    var sensors = const Sensors();
    if (widget.system.access.privileged) {
      try {
        sensors = parseSensors(await widget.system.run(sensorCommand));
        _gpuName ??= (await widget.system.run('dumpsys SurfaceFlinger 2>/dev/null | grep -m1 GLES:; true'))
            .split(',')
            .elementAtOrNull(1)
            ?.trim();
      } catch (_) {}
    }
    if (!mounted) return;

    final usage = <String, double>{};
    ticks.forEach((name, value) {
      final previous = _ticks[name];
      final percent = previous == null ? null : value.usageSince(previous);
      if (percent != null) usage[name] = percent;
    });

    final now = DateTime.now();
    final rx = stats['rxBytes'] as int;
    final tx = stats['txBytes'] as int;
    final seconds =
        _lastSample == null ? 0.0 : now.difference(_lastSample!).inMilliseconds / 1000;

    setState(() {
      _stats = stats;
      // A load chart and a temperature chart share the list, so restart on change.
      if ((_sensors.gpuLoad == null) != (sensors.gpuLoad == null)) _gpu.clear();
      _sensors = sensors;
      final gpu = sensors.gpuLoad ?? sensors.temperatures['GPU'];
      if (gpu != null) _push(_gpu, gpu);
      _ticks = ticks;
      _usage = usage;
      // The two CPU measures are not comparable, so restart the chart when switching.
      if (_measured != ticks.isNotEmpty) _cpu.clear();
      _measured = ticks.isNotEmpty;
      final cpu = _measured ? usage['cpu'] : _frequencyLoad(stats);
      if (cpu != null) _push(_cpu, cpu);
      final total = stats['ramTotal'] as int;
      _push(_ram, (total - (stats['ramAvailable'] as int)) / total * 100);
      if (seconds > 0) {
        _push(_download, (rx - _lastRx!).clamp(0, double.maxFinite) / seconds);
        _push(_upload, (tx - _lastTx!).clamp(0, double.maxFinite) / seconds);
      }
      _lastRx = rx;
      _lastTx = tx;
      _lastSample = now;
    });
  }

  /// Average clock speed relative to maximum: the only CPU signal without privileges.
  double? _frequencyLoad(Map<String, dynamic> stats) {
    var current = 0, max = 0;
    for (final core in stats['cores'] as List) {
      current += core['current'] as int;
      max += core['max'] as int;
    }
    return max == 0 ? null : (current / max * 100).clamp(0, 100).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final stats = _stats;
    if (stats == null) return const Center(child: CircularProgressIndicator());

    final colors = Theme.of(context).colorScheme;
    final cores = stats['cores'] as List;
    final ramTotal = stats['ramTotal'] as int;
    final ramUsed = ramTotal - (stats['ramAvailable'] as int);
    final swapTotal = stats['swapTotal'] as int;
    final storageTotal = stats['storageTotal'] as int;
    final storageUsed = storageTotal - (stats['storageFree'] as int);
    var current = (stats['batteryCurrent'] as int).abs();
    // Android specifies microamps, but some vendors report milliamps.
    if (current >= 10000) current ~/= 1000;
    final uptime = Duration(milliseconds: stats['uptimeMs'] as int);

    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          child: ListTile(
            leading: const Icon(Icons.rocket_launch_outlined),
            title: const Text('Bersihkan RAM & sampah'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context,
                MaterialPageRoute<void>(builder: (_) => CleanerPage(system: widget.system))),
          ),
        ),
        Card(
          child: ListTile(
            leading: const Icon(Icons.donut_large),
            title: const Text('Analisis penyimpanan'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context,
                MaterialPageRoute<void>(builder: (_) => StoragePage(system: widget.system))),
          ),
        ),
        _section(
          _measured ? 'CPU' : 'CPU (perkiraan dari frekuensi)',
          _cpu.isEmpty ? '-' : '${_cpu.last.round()}%',
          [
            HistoryChart(values: _cpu, color: colors.primary),
            const SizedBox(height: 8),
            for (var i = 0; i < cores.length; i++) _coreRow(i, cores[i] as Map),
          ],
        ),
        if (_gpu.isNotEmpty || _gpuName != null) _gpuSection(),
        _section('Memori', '${(ramUsed / ramTotal * 100).round()}%', [
          HistoryChart(values: _ram, color: Colors.purple),
          _info('Terpakai', '${formatBytes(ramUsed)} dari ${formatBytes(ramTotal)}'),
          _info('Tersedia', formatBytes(ramTotal - ramUsed)),
          if (swapTotal > 0)
            _info('Swap/zRAM',
                '${formatBytes(swapTotal - (stats['swapFree'] as int))} dari ${formatBytes(swapTotal)}'),
        ]),
        _section('Penyimpanan', '${(storageUsed / storageTotal * 100).round()}%', [
          LinearProgressIndicator(value: storageUsed / storageTotal, minHeight: 10),
          _info('Terpakai', '${formatBytes(storageUsed)} dari ${formatBytes(storageTotal)}'),
        ]),
        _section('Jaringan', '', [
          _info('Unduh', '${formatBytes(_download.isEmpty ? 0 : _download.last)}/s'),
          HistoryChart(values: _download, color: Colors.green, max: _peak(_download)),
          _info('Unggah', '${formatBytes(_upload.isEmpty ? 0 : _upload.last)}/s'),
          HistoryChart(values: _upload, color: Colors.orange, max: _peak(_upload)),
        ]),
        _section('Baterai', '${stats['batteryLevel']}%', [
          _info('Status', stats['charging'] as bool ? 'Mengisi daya' : 'Memakai baterai'),
          _info('Suhu', '${(stats['batteryTemp'] as double).toStringAsFixed(1)} °C'),
          _info('Tegangan', '${stats['batteryVoltage']} mV'),
          _info('Arus', '$current mA'),
        ]),
        if (_sensors.temperatures.isNotEmpty)
          _section('Suhu', '', [
            for (final entry in _sensors.temperatures.entries)
              _info(_sensorNames[entry.key] ?? entry.key, _celsius(entry.value)),
          ]),
        _section('Perangkat', '', [
          _info('Model', stats['model'] as String),
          _info('Sistem', stats['android'] as String),
          if (stats['chip'] != null) _info('Chip', stats['chip'] as String),
          if (stats['screen'] != null) _info('Layar', stats['screen'] as String),
          _info('Waktu aktif',
              '${uptime.inDays} hari ${uptime.inHours % 24} jam ${uptime.inMinutes % 60} menit'),
        ]),
      ],
    );
  }

  String _celsius(double value) => '${value.toStringAsFixed(1)} °C';

  Widget _gpuSection() {
    final load = _sensors.gpuLoad;
    final temperature = _sensors.temperatures['GPU'];
    final hz = _sensors.gpuHz;
    return _section(
      'GPU',
      load != null ? '${load.round()}%' : (temperature == null ? '' : _celsius(temperature)),
      [
        if (_gpu.isNotEmpty) HistoryChart(values: _gpu, color: Colors.teal),
        if (_gpuName != null) _info('Model', _gpuName!),
        if (hz != null) _info('Frekuensi', '${(hz / 1e6).round()} MHz'),
        if (load != null && temperature != null) _info('Suhu', _celsius(temperature)),
        if (load == null && _gpu.isNotEmpty) _info('Grafik', 'Suhu (°C)'),
      ],
    );
  }

  double _peak(List<double> values) =>
      values.fold(1024, (peak, value) => value > peak ? value : peak);

  Widget _coreRow(int index, Map core) {
    final current = core['current'] as int;
    final max = core['max'] as int;
    final usage = _usage['cpu$index'];
    final fraction = usage != null ? usage / 100 : (max == 0 ? 0.0 : current / max);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: [
          SizedBox(width: 52, child: Text('Inti $index')),
          Expanded(child: LinearProgressIndicator(value: fraction.clamp(0, 1).toDouble())),
          SizedBox(
            width: 130,
            child: Text(
              '${usage == null ? '' : '${usage.round()}% · '}'
              '${current == 0 ? '-' : '${(current / 1e6).toStringAsFixed(2)} GHz'}',
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(String title, String value, List<Widget> children) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
                  Text(value, style: Theme.of(context).textTheme.titleLarge),
                ],
              ),
              const SizedBox(height: 10),
              ...children,
            ],
          ),
        ),
      );

  Widget _info(String label, String value) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(
          children: [
            Text(label),
            const SizedBox(width: 12),
            Expanded(child: Text(value, textAlign: TextAlign.end)),
          ],
        ),
      );
}
