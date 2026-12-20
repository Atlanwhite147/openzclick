import 'package:openzclick_core/openzclick_core.dart';
import 'package:test/test.dart';

void main() {
  group('battery frames', () {
    int? level(List<int> frame) =>
        (ControllerCodec.decode(frame) as BatteryMessage?)?.percent;

    test('field 1: 19 08 4B reads 75 %', () {
      expect(level(<int>[0x19, 0x08, 0x4B]), 75);
    });

    test('field 2 (Click v1): 19 10 5D reads 93 %', () {
      expect(level(<int>[0x19, 0x10, 0x5D]), 93);
    });

    test('a one-byte body keeps the raw reading', () {
      expect(level(<int>[0x19, 0x08]), 8);
    });

    test('an empty body is not a level', () {
      expect(ControllerCodec.decode(<int>[0x19]), isNull);
    });
  });
}
