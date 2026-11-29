/// Tests for the Bluetooth peripheral transport, driven by an in-memory backend.
library;

import 'dart:async';

import 'package:openzclick_transports/src/openzclick_transports.dart';
import 'package:openzclick_core/openzclick_core.dart';
import 'package:test/test.dart';

import 'socket_client.dart';

/// Backend double: records what would be published, never touches Bluetooth.
class FakeBleBackend implements BlePeripheralBackend {
  final StreamController<BleCentralEvent> _events =
      StreamController<BleCentralEvent>.broadcast();

  final List<({String deviceName, List<BleGattService> services})>
      advertisements = <({String deviceName, List<BleGattService> services})>[];
  final List<({String uuid, List<int> value, DateTime at})> notifications =
      <({String uuid, List<int> value, DateTime at})>[];
  bool stopped = false;

  @override
  Future<void> advertise({
    required String deviceName,
    required List<BleGattService> services,
  }) async {
    advertisements.add((
      deviceName: deviceName,
      services: List<BleGattService>.of(services),
    ));
  }

  @override
  Future<void> notify(String characteristicUuid, List<int> value) async {
    notifications.add((
      uuid: characteristicUuid,
      value: List<int>.of(value),
      at: DateTime.now(),
    ));
  }

  @override
  Stream<BleCentralEvent> get events => _events.stream;

  @override
  Future<void> stop() async {
    stopped = true;
  }

  void connect(String centralId) =>
      _events.add(BleCentralConnected(centralId: centralId));

  void disconnect(String centralId, {String? reason}) =>
      _events.add(BleCentralDisconnected(centralId: centralId, reason: reason));

  void write(
    String centralId,
    List<int> value, {
    String? characteristicUuid,
  }) =>
      _events.add(
        BleCentralWrite(
          centralId: centralId,
          characteristicUuid: characteristicUuid ?? BleGatt.hapticUuid,
          value: value,
        ),
      );

  Future<void> close() => _events.close();
}

void main() {
  group('BlePeripheralTransport', () {
    late FakeBleBackend backend;
    late BlePeripheralTransport transport;
    late EventLog<TransportEvent> log;

    setUp(() async {
      backend = FakeBleBackend();
      transport = BlePeripheralTransport(
        backend: backend,
        keymap: Keymap.defaults('test-app'),
        autoRelease: null,
      );
      log = EventLog<TransportEvent>(transport.events);
      await transport.start();
    });

    tearDown(() async {
      await log.cancel();
      await transport.dispose();
      await backend.close();
    });

    test('fails explicitly when no native backend is wired', () async {
      final BlePeripheralTransport unwired = BlePeripheralTransport();
      expect(unwired.hasBackend, isFalse);
      expect(unwired.centralIds, isEmpty);

      await expectLater(
        unwired.start(),
        throwsA(
          isA<UnimplementedError>().having(
            (UnimplementedError e) => e.message,
            'message',
            allOf(contains('BlePeripheralBackend'), contains('ble_peripheral')),
          ),
        ),
      );
      expect(unwired.isRunning, isFalse);
      await unwired.dispose();
    });

    test('advertises the specification service, and the SIG one beside it', () {
      expect(transport.hasBackend, isTrue);
      expect(transport.isRunning, isTrue);
      expect(backend.advertisements, hasLength(1));

      final ({String deviceName, List<BleGattService> services}) advertisement =
          backend.advertisements.single;
      expect(advertisement.deviceName, 'openzclick');
      expect(
        advertisement.services.map((BleGattService s) => s.uuid),
        <String>[
          'd273f680-d548-419d-b9d1-fa0472345229',
          '0000180a-0000-1000-8000-00805f9b34fb',
        ],
      );

      final BleGattService obc = advertisement.services.first;
      expect(
        obc.characteristics.map((BleGattCharacteristic c) => c.uuid),
        <String>[
          'd273f681-d548-419d-b9d1-fa0472345229',
          'd273f682-d548-419d-b9d1-fa0472345229',
          'd273f683-d548-419d-b9d1-fa0472345229',
        ],
      );
      expect(
        obc.characteristics[0].properties,
        <BleProperty>{BleProperty.read, BleProperty.notify},
      );
      expect(
        obc.characteristics[1].properties,
        <BleProperty>{BleProperty.write},
      );
      expect(obc.characteristics[0].isReadable, isTrue);

      final BleGattService info = advertisement.services[1];
      expect(
        info.characteristics.map((BleGattCharacteristic c) => c.uuid),
        containsAll(<String>[
          BleGatt.manufacturerNameUuid,
          BleGatt.modelNumberUuid,
          BleGatt.firmwareRevisionUuid,
        ]),
      );
      expect(
        String.fromCharCodes(info.characteristics[0].read!()),
        'openzclick',
      );
    });

    test('notifies a button press and its release on the buttons channel',
        () async {
      await transport.emit(Action.shiftDown);
      await transport.whenIdle();

      expect(backend.notifications, hasLength(1));
      final ({String uuid, List<int> value, DateTime at}) first =
          backend.notifications.single;
      expect(first.uuid, BleGatt.buttonStateUuid);
      // 0x02 is the default button for Action.shiftDown.
      expect(first.value, <int>[0x01, 0x02, 0x01]);

      await transport.release(Action.shiftDown);
      await transport.whenIdle();
      expect(backend.notifications.last.value, <int>[0x01, 0x02, 0x00]);
    });

    test('a read answers the button state currently held', () async {
      expect(transport.buttonsFrame(), <int>[0x01]);

      await transport.emit(Action.shiftUp);
      await transport.whenIdle();
      // 0x01 is the default button for Action.shiftUp.
      expect(transport.buttonsFrame(), <int>[0x01, 0x01, 0x01]);

      await transport.release(Action.shiftUp);
      await transport.whenIdle();
      expect(transport.buttonsFrame(), <int>[0x01]);
    });

    test('releases a press automatically when configured', () async {
      await log.cancel();
      await transport.dispose();

      final FakeBleBackend fast = FakeBleBackend();
      final BlePeripheralTransport auto = BlePeripheralTransport(
        backend: fast,
        keymap: Keymap.defaults('test-app'),
        autoRelease: const Duration(milliseconds: 30),
        notificationInterval: const Duration(milliseconds: 5),
      );
      log = EventLog<TransportEvent>(auto.events);
      await auto.start();

      await auto.emit(Action.menu);
      await Future<void>.delayed(const Duration(milliseconds: 150));

      expect(fast.notifications, hasLength(2));
      expect(fast.notifications.first.value.last, 1);
      expect(fast.notifications.last.value.last, 0);

      await auto.dispose();
      await fast.close();
    });

    test('publishes the device status on the buttons channel too', () async {
      await transport.publishStatus(battery: 73, connected: true);
      await transport.whenIdle();
      final ({String uuid, List<int> value, DateTime at}) last =
          backend.notifications.single;
      expect(last.uuid, BleGatt.buttonStateUuid);
      expect(last.value, <int>[0x02, 73, 0x01]);
    });

    test('spaces two notifications by the configured interval', () async {
      await log.cancel();
      await transport.dispose();

      final FakeBleBackend spaced = FakeBleBackend();
      final BlePeripheralTransport steady = BlePeripheralTransport(
        backend: spaced,
        keymap: Keymap.defaults('test-app'),
        autoRelease: null,
        notificationInterval: const Duration(milliseconds: 60),
      );
      log = EventLog<TransportEvent>(steady.events);
      await steady.start();

      steady.emit(Action.shiftUp);
      steady.release(Action.shiftUp);
      await steady.whenIdle();

      expect(spaced.notifications, hasLength(2));
      final Duration gap =
          spaced.notifications[1].at.difference(spaced.notifications[0].at);
      expect(
        gap.inMilliseconds,
        greaterThanOrEqualTo(50),
        reason: 'Android drops a notification sent too close to the previous '
            'one; the queue exists to prevent exactly that',
      );

      await steady.dispose();
      await spaced.close();
    });

    test('reports a connected central and reassembles split writes', () async {
      backend.connect('central-1');
      final TransportConnected connected = await log.next<TransportConnected>();
      expect(connected.peerId, 'central-1');
      expect(connected.transportId, 'ble_peripheral');
      expect(transport.centralIds, <String>['central-1']);

      final List<int> frame = ButtonStateMessage(<int, int>{0x10: 1}).encode();
      backend.write(
        'central-1',
        frame.sublist(0, 1),
        characteristicUuid: BleGatt.buttonStateUuid,
      );
      await log.expectNone<TransportActionReceived>();

      backend.write(
        'central-1',
        frame.sublist(1),
        characteristicUuid: BleGatt.buttonStateUuid,
      );
      final TransportActionReceived action =
          await log.next<TransportActionReceived>();
      expect(action.action, Action.navigateUp);
      expect(action.peerId, 'central-1');
    });

    test('decodes a haptic command and the application information', () async {
      backend.connect('central-1');
      await log.next<TransportConnected>();

      final List<int> haptic = HapticMessage(
        pattern: 2,
        duration10ms: 5,
        intensity: 200,
      ).encode();
      final List<int> info = AppInfoMessage(
        appId: 'target-app',
        appVersion: '1.0.0',
        supportedButtons: <int>[0x01],
      ).encode();

      backend.write('central-1', haptic,
          characteristicUuid: BleGatt.hapticUuid);
      backend.write('central-1', info, characteristicUuid: BleGatt.appInfoUuid);

      final TransportMessageReceived first =
          await log.next<TransportMessageReceived>();
      final TransportMessageReceived second =
          await log.next<TransportMessageReceived>();
      expect(first.message, isA<HapticCommand>());
      expect(second.message, isA<AppInfo>());
    });

    test('a frame written to a channel that does not carry it is refused',
        () async {
      backend.connect('central-1');
      await log.next<TransportConnected>();

      final List<int> haptic = HapticMessage(
        pattern: 1,
        duration10ms: 1,
        intensity: 10,
      ).encode();
      backend.write(
        'central-1',
        haptic,
        characteristicUuid: BleGatt.appInfoUuid,
      );

      final TransportError error = await log.next<TransportError>();
      expect(error.message, contains('does not carry it'));
    });

    test('drops the buffer of a central that disconnects', () async {
      backend.connect('central-1');
      await log.next<TransportConnected>();

      final List<int> frame = ButtonStateMessage(<int, int>{0x10: 1}).encode();
      backend.write(
        'central-1',
        frame.sublist(0, 1),
        characteristicUuid: BleGatt.buttonStateUuid,
      );

      backend.disconnect('central-1', reason: 'out of range');
      final TransportDisconnected gone =
          await log.next<TransportDisconnected>();
      expect(gone.reason, 'out of range');
      expect(transport.centralIds, isEmpty);

      // The partial frame is gone: reconnecting starts from a clean buffer.
      backend.connect('central-1');
      await log.next<TransportConnected>();
      backend.write(
        'central-1',
        frame.sublist(1),
        characteristicUuid: BleGatt.buttonStateUuid,
      );
      await log.expectNone<TransportActionReceived>();
    });

    test('stops the backend and notes nothing else', () async {
      await transport.stop();
      expect(backend.stopped, isTrue);
      expect(transport.isRunning, isFalse);
      expect(transport.centralIds, isEmpty);
    });

    test('refuses to emit while stopped or without a binding', () async {
      final BlePeripheralTransport idle = BlePeripheralTransport(
        backend: FakeBleBackend(),
      );
      await expectLater(idle.emit(Action.shiftUp), throwsA(isA<StateError>()));
      await idle.dispose();

      final FakeBleBackend other = FakeBleBackend();
      final BlePeripheralTransport unbound = BlePeripheralTransport(
        backend: other,
        keymap: Keymap.empty('test-app'),
      );
      await unbound.start();
      await expectLater(
          unbound.emit(Action.shiftUp), throwsA(isA<ArgumentError>()));
      await unbound.dispose();
      await other.close();
    });
  });

  group('ButtonFrameBatcher', () {
    test('two buttons changed together share one frame', () {
      final ButtonFrameBatcher batcher = ButtonFrameBatcher()
        ..set(0x01, 1)
        ..set(0x02, 1);
      expect(batcher.nextBatch(9), <int, int>{0x01: 1, 0x02: 1});
      expect(batcher.nextBatch(9), isNull);
    });

    test('a press then a release of one button cannot share a frame', () {
      final ButtonFrameBatcher batcher = ButtonFrameBatcher()
        ..set(0x01, 1)
        ..set(0x01, 0);
      expect(batcher.nextBatch(9), <int, int>{0x01: 1});
      expect(batcher.nextBatch(9), <int, int>{0x01: 0});
    });

    test('a repeated value is dropped, not sent twice', () {
      final ButtonFrameBatcher batcher = ButtonFrameBatcher()
        ..set(0x01, 1)
        ..set(0x01, 1);
      expect(batcher.nextBatch(9), <int, int>{0x01: 1});
      expect(batcher.nextBatch(9), isNull);
    });

    test('a frame stops at nine buttons, the 20-byte limit', () {
      final ButtonFrameBatcher batcher = ButtonFrameBatcher();
      for (int id = 1; id <= 12; id++) {
        batcher.set(id, 1);
      }
      final Map<int, int> first = batcher.nextBatch(9)!;
      final Map<int, int> second = batcher.nextBatch(9)!;
      expect(first, hasLength(9));
      expect(second, hasLength(3));
      expect(ButtonStateMessage(first).encode().length, lessThanOrEqualTo(20));
      expect(ButtonStateMessage(second).encode().length, lessThanOrEqualTo(20));
    });
  });
}
