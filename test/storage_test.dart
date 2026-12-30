import 'package:flutter_test/flutter_test.dart';
import 'package:task_manajer/file_ops.dart';
import 'package:task_manajer/parsers.dart';

void main() {
  test('reads the name and expiry of a trashed file', () {
    final trashed = parseTrashed('.trashed-1800230400-IMG 1.jpg')!;
    expect(trashed.name, 'IMG 1.jpg');
    expect(trashed.expires.millisecondsSinceEpoch, 1800230400000);
    expect(parseTrashed('IMG.jpg'), isNull);
  });

  test('restore only touches trashed files and never overwrites', () {
    final command = restoreCommand(['/storage/emulated/0/DCIM/.trashed-1-a.jpg', '/x/b.jpg']);
    expect(command, contains("unique '/storage/emulated/0/DCIM' 'a.jpg'"));
    expect(command, isNot(contains('b.jpg')));
  });

  test('duplicates are files with the same hash', () {
    final files = parseEntries('5|0|regular file|/a\n5|0|regular file|/b\n5|0|regular file|/c');
    final hash = 'a' * 32;
    final groups = groupDuplicates(files, '$hash  /a\n$hash  /b\n${'b' * 32}  /c\n');
    expect(groups.single.map((f) => f.path), ['/a', '/b']);
  });
}
