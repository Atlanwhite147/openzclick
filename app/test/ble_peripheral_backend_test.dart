import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openzclick/ble/ble_peripheral_backend.dart';
import 'package:openzclick_transports/openzclick_transports.dart';

/// The channel between Dart and `BlePeripheralServer.kt`.
///
/// What matters here is the payload: the platform builds its GATT objects from
/// it, so a wrong UUID or a misplaced property would produce a service that
/// exists and that nothing can use.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(blePeripheralChannelName);
  final List<MethodCall> calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          return call.method == 'advertise' ? true : null;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'advertise sends the specification services and their properties',
    () async {
      final MethodChannelBlePeripheral backend = MethodChannelBlePeripheral();
      final BlePeripheralTransport transport = BlePeripheralTransport(
        backend: backend,
      );

      await backend.advertise(
        deviceName: 'openzclick',
        services: transport.services,
      );

      expect(backend.isAdvertising, isTrue);
      expect(calls, hasLength(1));
      expect(calls.single.method, 'advertise');
      final Map<Object?, Object?> arguments =
          calls.single.arguments as Map<Object?, Object?>;
      expect(arguments['deviceName'], 'openzclick');

      final List<Object?> services = arguments['services']! as List<Object?>;
      expect(services, hasLength(2));
      final Map<Object?, Object?> obc =
          services.first! as Map<Object?, Object?>;
      expect(obc['uuid'], 'd273f680-d548-419d-b9d1-fa0472345229');

      final List<Object?> characteristics =
          obc['characteristics']! as List<Object?>;
      final Map<Object?, Object?> buttons =
          characteristics.first! as Map<Object?, Object?>;
      expect(buttons['uuid'], 'd273f681-d548-419d-b9d1-fa0472345229');
      expect(buttons['properties'], <String>['read', 'notify']);
      expect(buttons['value'], <int>[0x01], reason: 'the empty button frame');

      final Map<Object?, Object?> haptic =
          characteristics[1]! as Map<Object?, Object?>;
      expect(haptic['properties'], <String>['write']);
      expect(haptic['value'], isEmpty);

      final Map<Object?, Object?> info = services[1]! as Map<Object?, Object?>;
      expect(info['uuid'], BleGatt.deviceInformationUuid);
      final Map<Object?, Object?> manufacturer =
          (info['characteristics']! as List<Object?>).first!
              as Map<Object?, Object?>;
      expect(
        String.fromCharCodes(
          (manufacturer['value']! as List<Object?>).map(
            (Object? unit) => (unit! as num).toInt(),
          ),
        ),
        'openzclick',
      );
    },
  );

  test('notify carries the characteristic and the frame', () async {
    final MethodChannelBlePeripheral backend = MethodChannelBlePeripheral();
    await backend.notify(BleGatt.buttonStateUuid, <int>[0x01, 0x02, 0x01]);

    expect(calls.single.method, 'notify');
    final Map<Object?, Object?> arguments =
        calls.single.arguments as Map<Object?, Object?>;
    expect(arguments['uuid'], BleGatt.buttonStateUuid);
    expect(arguments['value'], <int>[0x01, 0x02, 0x01]);
  });

  test('a refused advertisement is an error, not a silent success', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async => false);

    final MethodChannelBlePeripheral backend = MethodChannelBlePeripheral();
    await expectLater(
      backend.advertise(
        deviceName: 'openzclick',
        services: BlePeripheralTransport(backend: backend).services,
      ),
      throwsA(isA<StateError>()),
    );
    expect(backend.isAdvertising, isFalse);
  });

  test('a write from the central becomes an event with its channel', () async {
    final MethodChannelBlePeripheral backend = MethodChannelBlePeripheral();
    final List<BleCentralEvent> seen = <BleCentralEvent>[];
    backend.events.listen(seen.add);

    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          blePeripheralChannelName,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('write', <String, Object?>{
              'centralId': 'AA:BB:CC:DD:EE:FF',
              'uuid': 'd273f682-d548-419d-b9d1-fa0472345229',
              'value': <int>[0x03, 2, 5, 200],
            }),
          ),
          (ByteData? _) {},
        );
    await Future<void>.delayed(Duration.zero);

    final BleCentralWrite write = seen.single as BleCentralWrite;
    expect(write.centralId, 'AA:BB:CC:DD:EE:FF');
    expect(write.characteristicUuid, BleGatt.hapticUuid);
    expect(write.value, <int>[0x03, 2, 5, 200]);
  });

  test('a connection and a disconnection arrive as events', () async {
    final MethodChannelBlePeripheral backend = MethodChannelBlePeripheral();
    final List<BleCentralEvent> seen = <BleCentralEvent>[];
    backend.events.listen(seen.add);

    for (final String method in <String>['connected', 'disconnected']) {
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            blePeripheralChannelName,
            const StandardMethodCodec().encodeMethodCall(
              MethodCall(method, 'AA:BB:CC:DD:EE:FF'),
            ),
            (ByteData? _) {},
          );
    }
    await Future<void>.delayed(Duration.zero);

    expect(seen.first, isA<BleCentralConnected>());
    expect(seen.last, isA<BleCentralDisconnected>());
  });
}
