import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import 'pages/files.dart';
import 'pages/legal.dart';
import 'pages/performance.dart';
import 'pages/processes.dart';
import 'pages/settings.dart';
import 'pages/startup.dart';
import 'prefs.dart';
import 'system.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await prefs.load();
  runApp(const TaskManagerApp());
}

class TaskManagerApp extends StatelessWidget {
  const TaskManagerApp({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: Listenable.merge([prefs.accepted, prefs.accent]),
        builder: (context, _) => MaterialApp(
          title: 'Alterra',
          debugShowCheckedModeBanner: false,
          theme: _theme(Brightness.light, prefs.accent.value),
          darkTheme: _theme(Brightness.dark, prefs.accent.value),
          home: prefs.accepted.value ? const HomeScreen() : const ConsentPage(),
        ),
      );
}

/// Menus, dialogs and sheets share one surface and corner radius. The accent colours the
/// controls; surfaces stay neutral, and text uses a readable tone of the accent.
ThemeData _theme(Brightness brightness, Color accent) {
  final base =
      ColorScheme.fromSeed(seedColor: const Color(0xFF0A74D0), brightness: brightness);
  final tone = ColorScheme.fromSeed(
      seedColor: accent,
      brightness: brightness,
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity);
  final colors = base.copyWith(
    primary: accent,
    onPrimary: ThemeData.estimateBrightnessForColor(accent) == Brightness.dark
        ? Colors.white
        : Colors.black,
    primaryContainer: tone.primaryContainer,
    onPrimaryContainer: tone.onPrimaryContainer,
    secondary: tone.primary,
    secondaryContainer: tone.secondaryContainer,
    onSecondaryContainer: tone.onSecondaryContainer,
  );
  final surface = colors.surfaceContainerHigh;
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(20));
  return ThemeData(
    colorScheme: colors,
    textButtonTheme:
        TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: tone.primary)),
    listTileTheme: ListTileThemeData(selectedColor: tone.primary),
    popupMenuTheme: PopupMenuThemeData(color: surface, shape: shape),
    dialogTheme: DialogThemeData(backgroundColor: surface, shape: shape),
    bottomSheetTheme: BottomSheetThemeData(backgroundColor: surface),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: colors.surfaceContainerHighest,
      border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
    ),
  );
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final _system = SystemService();
  late final Timer _accessTimer;
  int _tab = 0;
  final _tabHistory = <int>[];
  final _files = GlobalKey<FilesPageState>();
  final _selection = ValueNotifier<(int, bool)>((0, false));
  bool _navVisible = true;

  /// Scrolling down gives the list the whole screen; scrolling up brings the bar back.
  bool _onScroll(UserScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical) return false;
    final direction = notification.direction;
    if (direction == ScrollDirection.idle) return false;
    final visible = direction == ScrollDirection.forward;
    if (visible != _navVisible) setState(() => _navVisible = visible);
    return false;
  }

  void _openTab(int index) {
    if (index == _tab) return;
    setState(() {
      _navVisible = true;
      _tabHistory.remove(index);
      _tabHistory.add(_tab);
      _tab = index;
    });
  }

  /// Back returns to the previous folder or tab, and leaves the app only when there is none.
  void _back() {
    if (_tab == 3 && (_files.currentState?.goBack() ?? false)) return;
    if (_tabHistory.isEmpty) {
      SystemNavigator.pop();
    } else {
      setState(() {
        _navVisible = true;
        _tab = _tabHistory.removeLast();
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _system.refreshAccess();
    // Shizuku can be started, stopped or granted while the app is open.
    _accessTimer = Timer.periodic(const Duration(seconds: 2), (_) => _system.refreshAccess());
  }

  @override
  void dispose() {
    _accessTimer.cancel();
    _system.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: _system,
        builder: (context, _) => PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _back();
          },
          child: Scaffold(
          appBar: AppBar(
            title: const Text('Alterra'),
            actions: [
              IconButton(
                icon: const Icon(Icons.settings_outlined),
                tooltip: 'Pengaturan',
                onPressed: () => openSettings(context, _system),
              ),
            ],
          ),
          body: NotificationListener<UserScrollNotification>(
            onNotification: _onScroll,
            child: IndexedStack(
            index: _tab,
            children: [
              // Charts keep their own colours whatever accent is chosen.
              Theme(
                data: _theme(Theme.of(context).brightness, const Color(0xFF0A74D0)),
                child: PerformancePage(system: _system, active: _tab == 0),
              ),
              ProcessesPage(system: _system, active: _tab == 1),
              StartupPage(system: _system, active: _tab == 2),
              FilesPage(key: _files, system: _system, active: _tab == 3, selection: _selection),
            ],
          ),
          ),
          bottomNavigationBar: ValueListenableBuilder(
            valueListenable: _selection,
            builder: (context, selection, _) {
              final files = _files.currentState;
              if (_tab == 3 && selection.$1 > 0 && files != null) return files.selectionBar();
              return AnimatedSize(
                duration: const Duration(milliseconds: 180),
                child: !_navVisible
                    ? const SizedBox(width: double.infinity)
                    : NavigationBar(
            selectedIndex: _tab,
            onDestinationSelected: _openTab,
            destinations: const [
              NavigationDestination(icon: Icon(Icons.show_chart), label: 'Performa'),
              NavigationDestination(icon: Icon(Icons.apps), label: 'Proses'),
              NavigationDestination(icon: Icon(Icons.speed), label: 'Startup'),
              NavigationDestination(icon: Icon(Icons.folder_open), label: 'Berkas'),
            ],
          ),
              );
            },
          ),
        ),
        ),
      );
}
