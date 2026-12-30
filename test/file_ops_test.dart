import 'package:flutter_test/flutter_test.dart';
import 'package:task_manajer/file_ops.dart';

void main() {
  test('only items inside internal storage can be modified', () {
    expect(canModify('$storageRoot/Download/a.txt'), isTrue);
    expect(canModify(storageRoot), isFalse);
    expect(canModify('$storageRoot/Android/data'), isFalse);
    expect(canModify('$storageRoot/a/../../x'), isFalse);
    expect(canModify('/data/local/tmp/x'), isFalse);
  });

  test('names with a slash or only dots are rejected', () {
    expect(nameError('foto.jpg'), isNull);
    expect(nameError('a/b'), isNotNull);
    expect(nameError('..'), isNotNull);
    expect(nameError('  '), isNotNull);
  });

  test('a folder cannot be pasted into itself', () {
    expect(isInside('/a/b/c', ['/a/b']), isTrue);
    expect(isInside('/a/bc', ['/a/b']), isFalse);
  });
}
