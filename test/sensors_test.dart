import 'package:flutter_test/flutter_test.dart';
import 'package:task_manajer/parsers.dart';

void main() {
  test('reads temperatures and leaves out what the phone does not report', () {
    final sensors = parseSensors('Current temperatures from HAL:\n'
        '\tTemperature{mValue=47.5, mType=0, mName=CPU, mStatus=0}\n'
        '\tTemperature{mValue=-274.0, mType=1, mName=GPU, mStatus=0}\n'
        'busy=\nhz=\n');
    expect(sensors.temperatures, {'CPU': 47.5});
    expect(sensors.gpuLoad, isNull);
    expect(sensors.gpuHz, isNull);
  });

  test('reads GPU load in the vendor formats', () {
    expect(parseSensors('busy=12 %\nhz=800000000').gpuLoad, 12);
    expect(parseSensors('busy=34 0 66').gpuLoad, 34);
  });
}
