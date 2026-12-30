import 'package:flutter/material.dart';

import '../prefs.dart';
import '../system.dart';
import '../widgets.dart';
import 'legal.dart';

const _dnsHost = 'dns.adguard-dns.com';

/// Preinstalled ad and analytics services that are known to be safe to switch off.
const _services = {
  'Layanan iklan bawaan': ['com.miui.msa.global', 'com.miui.systemAdSolution'],
  'Layanan analitik bawaan': ['com.miui.analytics'],
};

void openSettings(BuildContext context, SystemService system) => Navigator.push(
    context, MaterialPageRoute<void>(builder: (_) => SettingsPage(system: system)));

/// Shown on tabs that only get partial data without elevated access.
class AccessNotice extends StatelessWidget {
  const AccessNotice(this.system, {super.key});

  final SystemService system;

  @override
  Widget build(BuildContext context) => Card(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: ListTile(
          title: const Text('Nyalakan ADB untuk kendali penuh'),
          trailing: FilledButton(
              onPressed: () => openSettings(context, system), child: const Text('Nyalakan')),
        ),
      );
}

/// Connection to the phone and ad blocking, kept short on purpose.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key, required this.system});

  final SystemService system;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _busy = false;
  bool _dns = false;
  Set<String> _installed = {};
  Set<String> _disabled = {};
  String? _error;

  bool get _privileged => widget.system.access.privileged;

  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    widget.system.addListener(_onAccess);
    _onAccess();
  }

  @override
  void dispose() {
    widget.system.removeListener(_onAccess);
    super.dispose();
  }

  /// The connection can appear while this page is open.
  void _onAccess() {
    if (_privileged && !_loaded) {
      _loaded = true;
      _run(() async {});
    } else if (mounted) {
      setState(() {
        if (!_privileged) _loaded = false;
      });
    }
  }

  /// Runs a change, then reads the real state back from the system.
  Future<void> _run(Future<void> Function() change) async {
    setState(() => _busy = true);
    String? error;
    try {
      await change();
    } catch (e) {
      // Only the first line: system errors come with a long trace.
      error = '$e'.split('\n').first;
    }
    try {
      final dns = await widget.system.run('settings get global private_dns_mode; '
          'settings get global private_dns_specifier');
      final port = await widget.system.run('getprop service.adb.tcp.port');
      _withoutWifi = port.trim() == '5555';
      // -u also lists apps removed for this user, so they can still be switched back on.
      final all = await widget.system.run('pm list packages -u');
      final present = await widget.system.run('pm list packages');
      final off = await widget.system.run('pm list packages -d');
      final lines = dns.split('\n').map((line) => line.trim()).toList();
      _dns = lines.length > 1 && lines[0] == 'hostname' && lines[1] == _dnsHost;
      _installed = _names(all);
      _disabled = _names(off).union(_installed.difference(_names(present)));
    } catch (e) {
      error ??= '$e';
    }
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  Set<String> _names(String output) => {
        for (final line in output.split('\n'))
          if (line.startsWith('package:')) line.substring(8).trim(),
      };

  Future<void> _setDns(bool on) => _run(() async {
        await widget.system.run(on
            ? 'settings put global private_dns_specifier $_dnsHost && '
                'settings put global private_dns_mode hostname'
            : 'settings put global private_dns_mode opportunistic');
      });

  Future<void> _setBlocked(List<String> packages, bool blocked) => _run(() async {
        for (final package in packages) {
          if (!blocked) {
            // Brings it back whether it was disabled or removed for this user.
            await widget.system.run('cmd package install-existing --user 0 $package >/dev/null; '
                'pm enable --user 0 $package');
            continue;
          }
          try {
            await widget.system.run('pm disable-user --user 0 $package');
          } on CommandException {
            // Some phones refuse to disable system apps. Removing it for this user only keeps
            // the app on the system, so switching back restores it.
            final result = await widget.system.run('pm uninstall -k --user 0 $package; true');
            if (!result.contains('Success')) {
              throw CommandException('HP ini tidak mengizinkan layanan tersebut dimatikan');
            }
          }
        }
      });

  Widget _header(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(title,
            style: Theme.of(context)
                .textTheme
                .titleSmall
                ?.copyWith(color: Theme.of(context).colorScheme.secondary)),
      );

  Widget _item(String title, VoidCallback onTap, [String? hint]) => ListTile(
        title: Text(title),
        subtitle: hint == null ? null : Text(hint),
        trailing: const Icon(Icons.chevron_right),
        onTap: onTap,
      );

  bool _connecting = false;
  bool _withoutWifi = false;

  /// One button for both cases: reconnect if this phone was paired before, else pair it.
  Future<void> _connect() async {
    final system = widget.system;
    if (system.access.paired) {
      setState(() => _connecting = true);
      await system.resume();
      for (var i = 0; i < 16 && mounted && !_privileged; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
        await system.refreshAccess();
      }
      if (!mounted) return;
      setState(() => _connecting = false);
      if (_privileged) return;
    }
    await system.startPairing();
  }

  bool _switching = false;

  Future<void> _setWithoutWifi(bool on) async {
    setState(() => _switching = true);
    var done = false;
    try {
      done = await widget.system.keepWithoutWifi(on);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _switching = false;
      if (done) _withoutWifi = on;
    });
    if (!done) showMessage(context, 'Gagal, pastikan Wi-Fi menyala');
  }

  List<Widget> _connection() {
    final system = widget.system;
    final access = system.access;
    return [
      _header('ADB'),
      if (!access.privileged) ...[
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 4, 16, 12),
          child: Text('1. Nyalakan Wi-Fi.\n'
              '2. Tekan Sambungkan, lalu aktifkan "Proses debug nirkabel".\n'
              '3. Pilih "Sambungkan perangkat dengan kode penyambungan".\n'
              '4. Ketik kodenya di notifikasi Alterra.\n\n'
              'Opsi Pengembang belum ada? Ketuk "Versi OS" 7 kali di Tentang ponsel.'),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: FilledButton(
            onPressed: _connecting ? null : _connect,
            child: Text(_connecting ? 'Menyambungkan…' : 'Sambungkan'),
          ),
        ),
        if (_connecting) const Padding(padding: EdgeInsets.all(16), child: LinearProgressIndicator()),
        if (!_connecting && access.paired && access.error.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('Belum tersambung: ${access.error}',
                style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
      ] else
        ListTile(
          leading: const Icon(Icons.check_circle, color: Colors.green),
          title: Text('Tersambung (${access.label})'),
        ),
      if (access.mode == 'adb') ...[
        SwitchListTile(
          title: const Text('Gunakan tanpa Wi-Fi'),
          value: _withoutWifi,
          onChanged: _switching ? null : _setWithoutWifi,
        ),
        ListTile(
          title: const Text('Matikan ADB'),
          trailing: FilledButton.tonal(
            onPressed: () async {
              _withoutWifi = false;
              await system.safeMode();
              if (mounted) showMessage(context, 'ADB diputus. Matikan juga Debugging.');
            },
            child: const Text('Matikan'),
          ),
        ),
      ],
      if (!access.allFiles) _item('Izinkan akses semua berkas', system.requestAllFiles),
      if (!access.privileged)
        ExpansionTile(
          title: const Text('Cara lain'),
          shape: const Border(),
          children: [
            if (access.shizukuRunning) _item('Pakai Shizuku', system.requestShizuku),
            _item('Pakai root', () async {
              if (!await system.requestRoot() && mounted) {
                showMessage(context, 'Root tidak tersedia');
              }
            }),
          ],
        ),
    ];
  }

  Widget _accentPicker() => ValueListenableBuilder(
        valueListenable: prefs.accent,
        builder: (context, selected, _) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Row(
            children: [
              for (final color in accentColors)
                Padding(
                  padding: const EdgeInsets.only(right: 16),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => prefs.setAccent(color),
                    child: CircleAvatar(
                      radius: 20,
                      backgroundColor: color,
                      child: color == selected
                          ? Icon(Icons.check,
                              color: ThemeData.estimateBrightnessForColor(color) == Brightness.dark
                                  ? Colors.white
                                  : Colors.black)
                          : null,
                    ),
                  ),
                ),
            ],
          ),
        ),
      );

  List<Widget> _adBlock() => [
        _header('Blokir iklan sistem'),
        SwitchListTile(
          title: const Text('DNS anti-iklan'),
          subtitle: _privileged ? null : const Text('Sambungkan ADB untuk memakai'),
          value: _privileged && _dns,
          onChanged: _busy || !_privileged ? null : _setDns,
        ),
        if (_privileged)
          for (final entry in _services.entries)
            if (entry.value.where(_installed.contains).toList() case final found
                when found.isNotEmpty)
              SwitchListTile(
                title: Text('Matikan ${entry.key.toLowerCase()}'),
                value: found.every(_disabled.contains),
                onChanged: _busy ? null : (value) => _setBlocked(found, value),
              ),
      ];

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Pengaturan')),
        body: ListView(
          children: [
            if (_busy) const LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            ..._connection(),
            ..._adBlock(),
            _header('Warna aksen'),
            _accentPicker(),
            _header('Tentang'),
            for (final title in [privacyTitle, termsTitle])
              _item(title, () => openLegal(context, title)),
          ],
        ),
      );
}
