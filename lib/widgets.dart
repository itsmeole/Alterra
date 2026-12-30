import 'dart:async';

import 'package:flutter/material.dart';

import 'system.dart';

String formatBytes(num bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var value = bytes.toDouble();
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(unit == 0 || value >= 100 ? 0 : 1)} ${units[unit]}';
}

void showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

Future<bool> confirm(BuildContext context, String title, String body, String action) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Batal')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(action)),
      ],
    ),
  );
  return result ?? false;
}

/// Calls [onTick] repeatedly while the page is visible and the app is in the foreground.
mixin Polling<T extends StatefulWidget> on State<T>, WidgetsBindingObserver {
  Timer? _timer;
  bool _busy = false;
  bool _foreground = true;

  bool get pageActive;
  Duration get interval;
  Future<void> onTick();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sync();
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    _sync();
  }

  void _sync() {
    final shouldRun = pageActive && _foreground;
    if (shouldRun && _timer == null) {
      _timer = Timer.periodic(interval, (_) => tick());
      tick();
    } else if (!shouldRun) {
      _timer?.cancel();
      _timer = null;
    }
  }

  /// Runs one refresh, skipping it if the previous one is still in progress.
  Future<void> tick() async {
    if (_busy) return;
    _busy = true;
    try {
      await onTick();
    } finally {
      _busy = false;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

class AppIcon extends StatelessWidget {
  const AppIcon(this.system, this.package, {super.key});

  final SystemService system;
  final String? package;

  @override
  Widget build(BuildContext context) {
    const fallback = Icon(Icons.memory, size: 36);
    if (package == null) return fallback;
    return FutureBuilder(
      future: system.icon(package!),
      builder: (context, snapshot) => snapshot.data == null
          ? fallback
          : Image.memory(snapshot.data!, width: 36, height: 36, gaplessPlayback: true),
    );
  }
}

/// Scrolling line chart of recent samples.
class HistoryChart extends StatelessWidget {
  const HistoryChart({super.key, required this.values, required this.color, this.max = 100});

  static const capacity = 60;

  final List<double> values;
  final Color color;
  final double max;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 90,
        width: double.infinity,
        child: CustomPaint(
          painter: _ChartPainter(
              List.of(values), color, max, Theme.of(context).colorScheme.outlineVariant),
        ),
      );
}

class _ChartPainter extends CustomPainter {
  _ChartPainter(this.values, this.color, this.max, this.gridColor);

  final List<double> values;
  final Color color;
  final double max;
  final Color gridColor;

  @override
  void paint(Canvas canvas, Size size) {
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 0.5;
    for (var i = 0; i <= 4; i++) {
      final y = size.height * i / 4;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    if (values.length < 2 || max <= 0) return;

    final step = size.width / (HistoryChart.capacity - 1);
    final start = size.width - step * (values.length - 1);
    final line = Path();
    for (var i = 0; i < values.length; i++) {
      final x = start + step * i;
      final y = size.height * (1 - (values[i] / max).clamp(0, 1));
      i == 0 ? line.moveTo(x, y) : line.lineTo(x, y);
    }
    final area = Path.from(line)
      ..lineTo(size.width, size.height)
      ..lineTo(start, size.height)
      ..close();
    canvas.drawPath(area, Paint()..color = color.withValues(alpha: 0.2));
    canvas.drawPath(
        line,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
  }

  @override
  bool shouldRepaint(_ChartPainter old) => true;
}
