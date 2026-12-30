// Pure parsing of shell command output.

class CpuTicks {
  const CpuTicks(this.busy, this.total);

  final int busy;
  final int total;

  /// Usage in percent since [previous], or null if no time has passed.
  double? usageSince(CpuTicks previous) {
    final elapsed = total - previous.total;
    if (elapsed <= 0) return null;
    return ((busy - previous.busy) / elapsed * 100).clamp(0, 100).toDouble();
  }
}

/// Parses /proc/stat into 'cpu' (all cores), 'cpu0', 'cpu1', ...
Map<String, CpuTicks> parseProcStat(String text) {
  final result = <String, CpuTicks>{};
  for (final line in text.split('\n')) {
    if (!line.startsWith('cpu')) continue;
    final parts = line.trim().split(RegExp(r'\s+'));
    if (parts.length < 6) continue;
    // user nice system idle iowait irq softirq steal; guest time is already in user.
    final values = parts.skip(1).take(8).map((v) => int.tryParse(v) ?? 0).toList();
    final total = values.fold(0, (a, b) => a + b);
    result[parts.first] = CpuTicks(total - values[3] - values[4], total);
  }
  return result;
}

class ProcessRow {
  const ProcessRow({
    required this.pid,
    required this.uid,
    required this.memory,
    required this.cpuSeconds,
    required this.name,
  });

  final int pid;
  final int uid;
  final int memory; // bytes
  final double cpuSeconds; // total CPU time used since the process started
  final String name;
}

/// Parses toybox `TIME+` such as `1:02.34` or `2:03:04` into seconds.
double parseCpuTime(String text) {
  var seconds = 0.0;
  for (final part in text.split(':')) {
    seconds = seconds * 60 + (double.tryParse(part) ?? 0);
  }
  return seconds;
}

/// Parses `ps -A -w -o PID,UID,RSS,TIME+,NAME`.
List<ProcessRow> parsePs(String text) {
  final rows = <ProcessRow>[];
  final pattern = RegExp(r'^\s*(\d+)\s+(\d+)\s+(\d+)\s+([\d:.]+)\s+(.+?)\s*$');
  for (final line in text.split('\n')) {
    final match = pattern.firstMatch(line);
    if (match == null) continue; // header or noise
    rows.add(ProcessRow(
      pid: int.parse(match[1]!),
      uid: int.parse(match[2]!),
      memory: int.parse(match[3]!) * 1024,
      cpuSeconds: parseCpuTime(match[4]!),
      name: match[5]!,
    ));
  }
  return rows;
}

/// Parses `cmd appops query-op`, which prints one package name per line.
Set<String> parsePackageList(String text) =>
    text.split('\n').map((line) => line.trim()).where(isPackageName).toSet();

final _packageName = RegExp(r'^[A-Za-z][A-Za-z0-9_]*(\.[A-Za-z0-9_]+)+$');
final _className = RegExp(r'^[A-Za-z0-9_.$]+$');

bool isPackageName(String value) => value == 'android' || _packageName.hasMatch(value);

bool isClassName(String value) => _className.hasMatch(value);

// ---- File tracker ----

/// One file or folder found by the tracker.
class FileEntry {
  const FileEntry({required this.path, required this.size, this.modified, required this.isDir});

  final String path;
  final int size; // bytes
  final DateTime? modified;
  final bool isDir;

  String get name => path.substring(path.lastIndexOf('/') + 1);
  bool get hidden => isHiddenPath(path);
}

bool isHiddenPath(String path) =>
    path.split('/').any((segment) => segment.length > 1 && segment.startsWith('.'));

/// Quotes [value] for use as a single shell word.
String shellQuote(String value) {
  if (value.contains('\n') || value.contains('\u0000')) {
    throw ArgumentError('Nama berkas memuat karakter yang tidak didukung');
  }
  return "'${value.replaceAll("'", r"'\''")}'";
}

final _statLine = RegExp(r'^(\d+)\|(\d+)\|([a-z ]+)\|(/.+)$');
final _duLine = RegExp(r'^(\d+)\s+(/.+)$');

/// Parses `stat -c '%s|%Y|%F|%n'` lines and `du -sk` lines (both kinds may be mixed).
List<FileEntry> parseEntries(String text) {
  final entries = <FileEntry>[];
  for (final line in text.split('\n')) {
    final stat = _statLine.firstMatch(line);
    if (stat != null) {
      final seconds = int.parse(stat[2]!);
      entries.add(FileEntry(
        path: stat[4]!,
        size: int.parse(stat[1]!),
        modified: seconds == 0 ? null : DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
        isDir: stat[3] == 'directory',
      ));
      continue;
    }
    final du = _duLine.firstMatch(line);
    if (du != null) {
      entries.add(FileEntry(path: du[2]!, size: int.parse(du[1]!) * 1024, isDir: true));
    }
  }
  return entries;
}

/// Android keeps a deleted photo as `.trashed-<expiry>-<name>` until it expires.
({DateTime expires, String name})? parseTrashed(String fileName) {
  final match = RegExp(r'^\.trashed-(\d+)-(.+)$').firstMatch(fileName);
  if (match == null) return null;
  return (
    expires: DateTime.fromMillisecondsSinceEpoch(int.parse(match[1]!) * 1000),
    name: match[2]!,
  );
}

bool isImageName(String name) =>
    RegExp(r'\.(jpe?g|png|gif|webp|heic|bmp)$', caseSensitive: false).hasMatch(name);

bool isVideoName(String name) =>
    RegExp(r'\.(mp4|mkv|mov|3gp|webm|avi)$', caseSensitive: false).hasMatch(name);

/// Groups files that have identical contents. [hashes] is `md5sum` output.
List<List<FileEntry>> groupDuplicates(List<FileEntry> files, String hashes) {
  final byPath = {for (final file in files) file.path: file};
  final groups = <String, List<FileEntry>>{};
  for (final line in hashes.split('\n')) {
    final match = RegExp(r'^([0-9a-f]{32})  (.+)$').firstMatch(line);
    final file = match == null ? null : byPath[match[2]];
    if (file != null) groups.putIfAbsent(match![1]!, () => []).add(file);
  }
  return groups.values.where((group) => group.length > 1).toList()
    ..sort((a, b) =>
        (b.first.size * (b.length - 1)).compareTo(a.first.size * (a.length - 1)));
}

class FileType {
  const FileType(this.label, [this.extension]);

  final String label;
  final String? extension;
}

/// Parses `od -An -tx1` output into byte values.
List<int> parseHexBytes(String text) => text
    .split(RegExp(r'\s+'))
    .where((token) => token.length == 2)
    .map((token) => int.tryParse(token, radix: 16))
    .whereType<int>()
    .toList();

/// Guesses a file type from its first bytes; null means unrecognised (often encrypted).
FileType? detectFileType(List<int> b) {
  bool starts(List<int> magic, [int at = 0]) {
    if (b.length < at + magic.length) return false;
    for (var i = 0; i < magic.length; i++) {
      if (b[at + i] != magic[i]) return false;
    }
    return true;
  }

  List<int> ascii(String text) => text.codeUnits;

  if (starts([0xFF, 0xD8, 0xFF])) return const FileType('Gambar JPEG', 'jpg');
  if (starts([0x89, 0x50, 0x4E, 0x47])) return const FileType('Gambar PNG', 'png');
  if (starts(ascii('GIF8'))) return const FileType('Gambar GIF', 'gif');
  if (starts(ascii('RIFF'))) {
    if (starts(ascii('WEBP'), 8)) return const FileType('Gambar WebP', 'webp');
    if (starts(ascii('AVI '), 8)) return const FileType('Video AVI', 'avi');
    if (starts(ascii('WAVE'), 8)) return const FileType('Audio WAV', 'wav');
  }
  if (starts(ascii('ftyp'), 4)) {
    final brand = b.length >= 12 ? String.fromCharCodes(b.sublist(8, 12)) : '';
    if (const ['heic', 'heix', 'mif1', 'msf1', 'heif'].contains(brand)) {
      return const FileType('Gambar HEIC', 'heic');
    }
    if (brand == 'qt  ') return const FileType('Video QuickTime', 'mov');
    if (brand == 'M4A ') return const FileType('Audio M4A', 'm4a');
    return const FileType('Video MP4', 'mp4');
  }
  if (starts(ascii('%PDF'))) return const FileType('Dokumen PDF', 'pdf');
  if (starts([0x50, 0x4B, 0x03, 0x04])) {
    return const FileType('Arsip ZIP (bisa juga docx, xlsx, apk)', 'zip');
  }
  if (starts(ascii('ID3')) || starts([0xFF, 0xFB]) || starts([0xFF, 0xF3]) || starts([0xFF, 0xF2])) {
    return const FileType('Audio MP3', 'mp3');
  }
  if (starts(ascii('OggS'))) return const FileType('Audio OGG', 'ogg');
  if (starts(ascii('fLaC'))) return const FileType('Audio FLAC', 'flac');
  if (starts([0x1A, 0x45, 0xDF, 0xA3])) return const FileType('Video MKV/WebM', 'mkv');
  if (starts([0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C])) return const FileType('Arsip 7z', '7z');
  if (starts(ascii('Rar!'))) return const FileType('Arsip RAR', 'rar');
  if (starts(ascii('SQLite format 3'))) return const FileType('Basis data SQLite', 'db');
  if (b.isNotEmpty && b.every((v) => (v >= 0x20 && v <= 0x7E) || v == 9 || v == 10 || v == 13)) {
    return const FileType('Teks', 'txt');
  }
  return null;
}

/// Prints whatever this phone exposes about the GPU and temperatures; many report only some.
const sensorCommand =
    r'''dumpsys thermalservice 2>/dev/null | sed -n '/Current temperatures from HAL/,/Current cooling/p'; '''
    r'''echo "busy=$(cat /sys/class/kgsl/kgsl-3d0/gpu_busy_percentage 2>/dev/null || cat /sys/kernel/ged/hal/gpu_utilization 2>/dev/null || cat /sys/class/misc/mali0/device/utilization 2>/dev/null)"; '''
    r'''echo "hz=$(cat /sys/class/kgsl/kgsl-3d0/gpuclk 2>/dev/null)"''';

class Sensors {
  const Sensors({this.gpuLoad, this.gpuHz, this.temperatures = const {}});

  final double? gpuLoad;
  final int? gpuHz;

  /// Degrees Celsius by sensor name (CPU, GPU, SKIN, ...).
  final Map<String, double> temperatures;
}

Sensors parseSensors(String output) {
  final temperatures = <String, double>{};
  final reading = RegExp(r'Temperature\{mValue=(-?[\d.]+), mType=-?\d+, mName=([^,]+),');
  for (final match in reading.allMatches(output)) {
    final value = double.tryParse(match[1]!);
    // Unused sensors report nonsense such as -274 or 0.
    if (value != null && value > 0 && value < 150) {
      temperatures.putIfAbsent(match[2]!, () => value);
    }
  }
  final load = RegExp(r'^busy=\s*(\d+)', multiLine: true).firstMatch(output);
  final hz = RegExp(r'^hz=(\d+)', multiLine: true).firstMatch(output);
  return Sensors(
    gpuLoad: load == null ? null : double.parse(load[1]!).clamp(0, 100).toDouble(),
    gpuHz: hz == null ? null : int.parse(hz[1]!),
    temperatures: temperatures,
  );
}

/// Cache bytes by package from `dumpsys diskstats`, largest first.
List<(String, int)> parseCacheSizes(String output) {
  List<String> list(String name) {
    final match = RegExp('^$name: \\[(.*)\\]', multiLine: true).firstMatch(output);
    return match == null ? const [] : match[1]!.split(',');
  }

  final packages = list('Package Names');
  final sizes = list('Cache Sizes');
  final result = <(String, int)>[];
  for (var i = 0; i < packages.length && i < sizes.length; i++) {
    final size = int.tryParse(sizes[i].trim()) ?? 0;
    if (size > 0) result.add((packages[i].replaceAll('"', '').trim(), size));
  }
  return result..sort((a, b) => b.$2.compareTo(a.$2));
}

/// Processes in the "Cached" group of `dumpsys meminfo`: the ones Android may end safely.
List<(String, int)> parseCachedProcesses(String output) {
  final start = output.indexOf('Total PSS by OOM adjustment:');
  if (start < 0) return const [];
  final group = RegExp(r'^\s*[\d,]+K: ([A-Z][^(]*)$');
  final process = RegExp(r'^\s*([\d,]+)K: (\S+) \(pid ');
  final result = <(String, int)>[];
  var cached = false;
  for (final line in output.substring(start).split('\n').skip(1)) {
    final row = line.trimRight();
    if (row.isEmpty) break;
    final found = process.firstMatch(row);
    if (found == null) {
      final header = group.firstMatch(row);
      if (header != null) cached = header[1]!.trim() == 'Cached';
    } else if (cached) {
      result.add((found[2]!, int.parse(found[1]!.replaceAll(',', '')) * 1024));
    }
  }
  return result;
}
