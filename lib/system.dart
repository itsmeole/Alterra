import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'parsers.dart';

class AppInfo {
  AppInfo(Map<dynamic, dynamic> map)
      : package = map['package'] as String,
        label = map['label'] as String,
        uid = map['uid'] as int,
        system = map['system'] as bool,
        stopped = map['stopped'] as bool;

  final String package;
  final String label;
  final int uid;
  final bool system;
  final bool stopped;
}

class BootReceiver {
  BootReceiver(Map<dynamic, dynamic> map)
      : package = map['package'] as String,
        name = map['receiver'] as String,
        enabled = map['enabled'] as bool;

  final String package;
  final String name;
  final bool enabled;
}

class Access {
  const Access({this.mode = 'none', this.uid = -1, this.shizukuRunning = false, this.paired = false, this.allFiles = false, this.error = '', this.checked = false});

  final String mode; // none, adb, shizuku, root
  final int uid;
  final bool shizukuRunning;
  final bool paired;
  final bool allFiles;
  final String error; // why the last ADB connection attempt failed
  final bool checked; // false until the phone has answered once

  /// Files can be browsed with elevated access or with the storage permission alone.
  bool get canBrowse => privileged || allFiles;

  bool get privileged => mode != 'none';
  bool get isRoot => uid == 0;

  String get label => switch (mode) {
        'root' => 'Root',
        'adb' => 'ADB',
        'shizuku' => isRoot ? 'Shizuku (root)' : 'Shizuku',
        _ => 'Terbatas',
      };
}

class CommandException implements Exception {
  CommandException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Bridge to the Android side, and the commands this app runs with elevated access.
class SystemService extends ChangeNotifier {
  static const _channel = MethodChannel('task_manajer/native');
  final _icons = <String, Future<Uint8List?>>{};

  Access access = const Access();

  Future<void> refreshAccess() async {
    final map = (await _channel.invokeMapMethod<String, dynamic>('status'))!;
    final next = Access(
      mode: map['mode'] as String,
      uid: map['uid'] as int,
      shizukuRunning: map['shizukuRunning'] as bool,
      paired: map['paired'] as bool,
      allFiles: map['allFiles'] as bool,
      error: map['error'] as String,
      checked: true,
    );
    final changed = !access.checked ||
        next.error != access.error ||
        next.mode != access.mode ||
        next.uid != access.uid ||
        next.shizukuRunning != access.shizukuRunning ||
        next.paired != access.paired ||
        next.allFiles != access.allFiles;
    access = next;
    if (changed) notifyListeners();
  }

  /// A folder both the app and the shell can write, used for previews.
  Future<String> cacheDir() async => (await _channel.invokeMethod<String>('cacheDir'))!;

  Future<void> launchApp(String package) =>
      _channel.invokeMethod('launchApp', {'package': package});

  /// Sends the files to another app, or opens the first one with it.
  Future<void> share(List<String> paths, {bool view = false}) =>
      _channel.invokeMethod('share', {'paths': paths, 'view': view});

  /// Drops the ADB link and the floating button so stricter apps (banking) see less.
  Future<void> safeMode() => _channel.invokeMethod('safeMode');

  Future<void> resume() => _channel.invokeMethod('resume');

  Future<void> requestAllFiles() => _channel.invokeMethod('requestAllFiles');

  Future<void> extract(String path, String password) =>
      _channel.invokeMethod('extract', {'path': path, 'password': password});

  Future<void> compress(List<String> paths, String name, bool sevenZip, String password) =>
      _channel.invokeMethod('compress',
          {'paths': paths, 'name': name, 'sevenZip': sevenZip, 'password': password});

  Future<Map<String, dynamic>> archiveStatus() async =>
      (await _channel.invokeMapMethod<String, dynamic>('archiveStatus'))!;

  Future<void> cancelArchive() => _channel.invokeMethod('cancelArchive');

  final _thumbnails = <String, Future<Uint8List?>>{};

  Future<Uint8List?> videoThumbnail(String path) => _thumbnails.putIfAbsent(
      path, () => _channel.invokeMethod<Uint8List>('videoThumbnail', {'path': path}));

  Future<void> startTracker() => _channel.invokeMethod('startTracker');

  Future<void> startPairing() => _channel.invokeMethod('startPairing');

  /// Returns whether the change was made.
  Future<bool> keepWithoutWifi(bool enabled) async =>
      (await _channel.invokeMethod<bool>('keepWithoutWifi', {'enabled': enabled}))!;

  Future<void> requestShizuku() async {
    await _channel.invokeMethod('requestShizuku');
    await refreshAccess();
  }

  Future<bool> requestRoot() async {
    final granted = (await _channel.invokeMethod<bool>('requestRoot'))!;
    await refreshAccess();
    return granted;
  }

  /// [local] runs as the app itself when it may, so plain file work never waits for ADB.
  Future<String> run(String command, {int timeoutSeconds = 20, bool local = false}) async {
    final raw = (await _channel
        .invokeMethod<String>((local || !access.privileged) && access.allFiles ? 'execLocal' : 'exec',
            {'command': command, 'timeout': timeoutSeconds}))!;
    final split = raw.indexOf('\n');
    final code = int.tryParse(raw.substring(0, split));
    final output = raw.substring(split + 1);
    if (code != 0) {
      throw CommandException(output.trim().isEmpty ? 'Perintah gagal (kode $code)' : output.trim());
    }
    return output;
  }

  Future<Map<String, dynamic>> stats() async =>
      (await _channel.invokeMapMethod<String, dynamic>('stats'))!;

  Future<List<AppInfo>> apps() async =>
      (await _channel.invokeListMethod<Map>('apps'))!.map(AppInfo.new).toList();

  Future<List<BootReceiver>> bootReceivers() async =>
      (await _channel.invokeListMethod<Map>('bootReceivers'))!.map(BootReceiver.new).toList();

  Future<Set<String>> protectedPackages() async =>
      (await _channel.invokeListMethod<String>('protectedPackages'))!.toSet();

  Future<Uint8List?> icon(String package) => _icons.putIfAbsent(
      package, () => _channel.invokeMethod<Uint8List>('icon', {'package': package}));

  Future<void> openAppSettings(String package) =>
      _channel.invokeMethod('openAppSettings', {'package': package});

  // Names are validated before being placed in a shell command.
  String _quotedPackage(String package) {
    if (!isPackageName(package)) throw CommandException('Nama paket tidak valid: $package');
    return "'$package'";
  }

  Future<void> forceStop(String package) =>
      run('am force-stop --user current ${_quotedPackage(package)}');

  Future<void> killProcess(int pid) => run('kill -9 $pid');

  /// Root only: switches a single boot receiver on or off.
  Future<void> setReceiver(BootReceiver receiver, bool enabled) async {
    if (!isClassName(receiver.name)) throw CommandException('Nama komponen tidak valid');
    if (!isPackageName(receiver.package)) throw CommandException('Nama paket tidak valid');
    final verb = enabled ? 'enable' : 'disable';
    await run("pm $verb --user current '${receiver.package}/${receiver.name}'");
  }

  /// Works with adb-level access: a restricted app is not started in the background.
  Future<void> setBackgroundAllowed(String package, bool allowed) => run(
      'cmd appops set ${_quotedPackage(package)} RUN_ANY_IN_BACKGROUND ${allowed ? 'allow' : 'ignore'}');

  Future<Set<String>> restrictedPackages() async =>
      parsePackageList(await run('cmd appops query-op RUN_ANY_IN_BACKGROUND ignore'));
}
