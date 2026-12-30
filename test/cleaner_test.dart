import 'package:flutter_test/flutter_test.dart';
import 'package:task_manajer/parsers.dart';

void main() {
  test('pairs cache sizes with packages and drops empty ones', () {
    final result = parseCacheSizes('App Cache Size: 30\n'
        'Package Names: ["a.one","b.two","c.three"]\n'
        'Cache Sizes: [10,0,20]\n');
    expect(result, [('c.three', 20), ('a.one', 10)]);
  });

  test('takes only the cached group from meminfo', () {
    final result = parseCachedProcesses('Total PSS by OOM adjustment:\n'
        '    307,487K: Foreground\n'
        '        199,111K: com.example.open (pid 1)\n'
        '    468,496K: Cached\n'
        '        1,024K: com.example.old (pid 2)\n'
        '\n'
        'Total PSS by category:\n'
        '      999K: com.example.other (pid 3)\n');
    expect(result, [('com.example.old', 1024 * 1024)]);
  });
}
