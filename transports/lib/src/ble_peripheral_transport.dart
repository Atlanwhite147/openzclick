/// Bluetooth peripheral transport: the bridge presents itself as a controller,
/// and a training application connects to it as a central.
///
/// The GATT layout is the one in the OpenBikeControl specification, not a
/// project-local one: service `d273f680-d548-419d-b9d1-fa0472345229`, buttons on
/// `d273f681` (read and notify), haptics on `d273f682` (write), application
/// information on `d273f683` (write), and the standard Device Information
/// service `0x180A` beside them. A third-party application discovers the
/// announced service UUID and finds exactly what the specification promises; the
/// previous `526f7565…` identifiers reached nothing.
///
/// Two details decide whether a central sees a coherent button state, and both
/// come from other implementations' failure modes:
///
///  * **Android drops concurrent notifications.** Sending a press and a release
///    without waiting gets one of them discarded, and a lost release leaves the
///    button stuck down on the application side. Every notification therefore
///    goes through one serialized queue ([BleNotificationQueue]), spaced by
///    [BlePeripheralTransport.notificationInterval].
///  * **A frame is at most 20 bytes**, so at most nine buttons travel together;
///    buttons changed at the same moment share one frame
///    ([ButtonFrameBatcher]), which keeps a chord from costing two notifications.
///
/// **What is not wired here**: the native backend. Publishing a GATT peripheral
/// needs a platform API (`BluetoothGattServer` on Android,
/// `CBPeripheralManager` on iOS), hence a plugin, and this package may only
/// depend on `openzclick_core`, `meta` and `test`. Without a backend,
/// [BlePeripheralTransport.start] throws [UnimplementedError] naming exactly
/// what is missing: no code path pretends to work.
library;

import 'dart:async';
import 'dart:collection';

import 'events.dart';
import 'transport.dart';
import 'package:openzclick_core/openzclick_core.dart';

/// Property of a GATT characteristic, as the platform backends declare it.
enum BleProperty {
  /// The central can read the current value.
  read,

  /// The central can write with a response.
  write,

  /// The central can write without a response.
  writeWithoutResponse,

  /// The bridge notifies subscribers.
  notify,
}

/// One characteristic of the peripheral.
class BleGattCharacteristic {
  /// Builds a characteristic.
  ///
  /// [read] answers a read from the central and returns the current value; it
  /// is required when [properties] contains [BleProperty.read].
  const BleGattCharacteristic({
    required this.uuid,
    required this.properties,
    this.read,
  });

  /// 128-bit identifier, lowercase.
  final String uuid;

  /// What the central may do with this characteristic.
  final Set<BleProperty> properties;

  /// Value returned on a read, `null` when the characteristic is not readable.
  final List<int> Function()? read;

  /// True when the central can read it.
  bool get isReadable => properties.contains(BleProperty.read);
}

/// One GATT service of the peripheral.
class BleGattService {
  /// Builds a service from its characteristics.
  const BleGattService({required this.uuid, required this.characteristics});

  /// 128-bit identifier, lowercase.
  final String uuid;

  /// Characteristics, in declaration order.
  final List<BleGattCharacteristic> characteristics;
}

/// GATT identifiers of the OpenBikeControl specification.
///
/// The specification fixes the service and its three characteristics; the
/// Device Information service is the Bluetooth SIG one, so that a central can
/// name the manufacturer without a private record.
abstract final class BleGatt {
  /// OpenBikeControl service, announced as the only 128-bit UUID.
  static const String serviceUuid = 'd273f680-d548-419d-b9d1-fa0472345229';

  /// Button state (`0x01`) and device status (`0x02`), read and notified.
  ///
  /// One characteristic carries both: the specification gives the device one
  /// channel for everything it says to the application, and the first byte of
  /// each frame says which message it is.
  static const String buttonStateUuid = 'd273f681-d548-419d-b9d1-fa0472345229';

  /// Haptic commands (`0x03`), written by the application.
  static const String hapticUuid = 'd273f682-d548-419d-b9d1-fa0472345229';

  /// Application information (`0x04`), written by the application.
  static const String appInfoUuid = 'd273f683-d548-419d-b9d1-fa0472345229';

  /// Device Information service, Bluetooth SIG `0x180A`.
  static const String deviceInformationUuid =
      '0000180a-0000-1000-8000-00805f9b34fb';

  /// Manufacturer name string, SIG `0x2A29`.
  static const String manufacturerNameUuid =
      '00002a29-0000-1000-8000-00805f9b34fb';

  /// Model number string, SIG `0x2A24`.
  static const String modelNumberUuid = '00002a24-0000-1000-8000-00805f9b34fb';

  /// Firmware revision string, SIG `0x2A26`.
  static const String firmwareRevisionUuid =
      '00002a26-0000-1000-8000-00805f9b34fb';

  /// Manufacturer announced in `0x2A29`.
  static const String manufacturerName = 'openzclick';

  /// Model announced in `0x2A24`.
  static const String modelNumber = 'bridge';

  /// Firmware revision announced in `0x2A26`: the protocol version, which is
  /// the only number an application can act on.
  static const String firmwareRevision = '1';

  /// Readable role to UUID map, in service order.
  ///
  /// Kept for the advertisement log and the diagnostics screen.
  static const Map<String, String> characteristics = <String, String>{
    'buttonState': buttonStateUuid,
    'haptic': hapticUuid,
    'appInfo': appInfoUuid,
  };
}

/// Event reported by a Bluetooth peripheral backend.
sealed class BleCentralEvent {
  /// Builds an event attributed to the central [centralId].
  const BleCentralEvent({required this.centralId});

  /// Central identifier (the device connected to the bridge).
  final String centralId;
}

/// A central subscribed to the bridge.
class BleCentralConnected extends BleCentralEvent {
  /// Builds a connection event.
  const BleCentralConnected({required super.centralId});
}

/// A central disconnected.
class BleCentralDisconnected extends BleCentralEvent {
  /// Builds a disconnection event.
  const BleCentralDisconnected({required super.centralId, this.reason});

  /// Readable cause, `null` when the disconnection is intentional.
  final String? reason;
}

/// A central wrote a value into a characteristic.
class BleCentralWrite extends BleCentralEvent {
  /// Builds a write event.
  const BleCentralWrite({
    required super.centralId,
    required this.characteristicUuid,
    required this.value,
    this.withResponse = true,
  });

  /// Written characteristic.
  final String characteristicUuid;

  /// Received bytes, as is.
  final List<int> value;

  /// Whether the central waits for a response.
  final bool withResponse;
}

/// Native backend to be supplied by the application.
///
/// A real implementation relies on a platform API; a test implementation may
/// stay in memory. The transport assumes nothing beyond this contract: it hands
/// over the services to publish, then sends notifications and reads writes.
abstract interface class BlePeripheralBackend {
  /// Publishes the peripheral, its services and its advertisement, and starts
  /// accepting centrals.
  ///
  /// The advertisement carries the service UUIDs of [services] and no
  /// manufacturer data, which iOS requires and the specification asks for.
  Future<void> advertise({
    required String deviceName,
    required List<BleGattService> services,
  });

  /// Notifies [value] on [characteristicUuid] to every subscribed central.
  Future<void> notify(String characteristicUuid, List<int> value);

  /// Central events (connection, disconnection, write).
  Stream<BleCentralEvent> get events;

  /// Removes the announcement, disconnects the centrals and releases the
  /// backend.
  Future<void> stop();
}

/// Serialized notification queue, spaced by [interval].
///
/// Android drops notifications sent concurrently: the second one can be lost,
/// and a lost release leaves a button pressed on the application side until the
/// next frame for that button. One queue, one sender, one notification at a
/// time, at least [interval] apart. The first notification leaves immediately:
/// a gear change should not wait half a second.
class BleNotificationQueue {
  /// Creates a queue sending through [send].
  BleNotificationQueue({
    required this.send,
    this.interval = const Duration(milliseconds: 500),
  });

  /// Effective sender: the platform notification call.
  final Future<void> Function(String characteristicUuid, List<int> frame) send;

  /// Minimum delay between two notifications.
  final Duration interval;

  final ListQueue<({String uuid, List<int> frame})> _items =
      ListQueue<({String uuid, List<int> frame})>();
  bool _sending = false;
  Completer<void>? _idle;

  /// Number of notifications waiting for their turn.
  int get length => _items.length;

  /// True while a notification is being sent or awaited.
  bool get isSending => _sending;

  /// Future completed when the queue is empty and the sender is idle.
  Future<void> get idle {
    if (!_sending && _items.isEmpty) return Future<void>.value();
    return (_idle ??= Completer<void>()).future;
  }

  /// Queues [frame] on [characteristicUuid].
  void add(String characteristicUuid, List<int> frame) {
    _items.add((uuid: characteristicUuid, frame: frame));
    _pump();
  }

  /// Drops everything that has not been sent yet.
  void clear() {
    _items.clear();
  }

  void _pump() {
    if (_sending) return;
    _sending = true;
    unawaited(_drain());
  }

  Future<void> _drain() async {
    try {
      while (_items.isNotEmpty) {
        final ({String uuid, List<int> frame}) item = _items.removeFirst();
        try {
          await send(item.uuid, item.frame);
        } catch (_) {
          // A refused notification means the central is gone; the platform
          // reports the disconnection itself, and the queue keeps its spacing
          // for the frames that follow.
        }
        if (_items.isNotEmpty) {
          await Future<void>.delayed(interval);
        }
      }
    } finally {
      _sending = false;
      final Completer<void>? idle = _idle;
      _idle = null;
      if (idle != null && !idle.isCompleted) idle.complete();
    }
  }
}

/// Button changes waiting for their frame.
///
/// One frame carries each button once, so a chord of two presses travels as a
/// single notification. A press followed by a release of the same button cannot
/// share a frame: the second change starts a new one, and the order is kept.
class ButtonFrameBatcher {
  final List<({int id, int value})> _pending = <({int id, int value})>[];
  final Map<int, int> _lastEnqueued = <int, int>{};

  /// Number of button changes waiting.
  int get length => _pending.length;

  /// Records that [id] is now at [value].
  ///
  /// A value identical to the one already queued is dropped: a controller that
  /// repeats a level must not produce a second notification.
  void set(int id, int value) {
    if (_lastEnqueued[id] == value) return;
    _lastEnqueued[id] = value;
    _pending.add((id: id, value: value));
  }

  /// Takes the next frame up to [max] buttons, `null` when nothing is left.
  ///
  /// Stops at the first button already present in the frame, so that the order
  /// of two changes of the same button is never inverted.
  Map<int, int>? nextBatch(int max) {
    if (_pending.isEmpty) return null;
    final Map<int, int> batch = <int, int>{};
    while (_pending.isNotEmpty) {
      final ({int id, int value}) next = _pending.first;
      if (batch.containsKey(next.id) || batch.length >= max) break;
      batch[next.id] = next.value;
      _pending.removeAt(0);
    }
    return batch;
  }

  /// Drops everything that has not been sent.
  void clear() {
    _pending.clear();
    _lastEnqueued.clear();
  }
}

/// Bluetooth peripheral transport.
///
/// Works as soon as a [backend] is supplied; without one, [start] fails
/// explicitly.
class BlePeripheralTransport extends ManagedTransport {
  /// Creates the transport.
  ///
  /// [backend] is the native backend: `null` until the platform wiring exists,
  /// which makes [start] immediately explicit. [keymap] translates received
  /// `0x01` frames into actions; without a table, frames are published raw.
  /// [deviceName] is the advertised name. [notificationInterval] is the spacing
  /// Android needs between two notifications.
  BlePeripheralTransport({
    this.backend,
    this.keymap,
    this.deviceName = 'openzclick',
    this.autoRelease = const Duration(milliseconds: 60),
    this.notificationInterval = const Duration(milliseconds: 500),
  });

  /// Native backend, `null` when not wired.
  final BlePeripheralBackend? backend;

  /// Button to action table.
  final Keymap? keymap;

  /// Advertised peripheral name.
  final String deviceName;

  /// Automatic release delay for presses, `null` to disable it.
  final Duration? autoRelease;

  /// Spacing between two notifications.
  final Duration notificationInterval;

  StreamSubscription<BleCentralEvent>? _subscription;
  final Map<String, List<int>> _buffers = <String, List<int>>{};
  final Set<Timer> _releaseTimers = <Timer>{};
  final List<String> _centrals = <String>[];
  final ButtonFrameBatcher _buttons = ButtonFrameBatcher();
  final Map<int, int> _pressed = <int, int>{};
  late final BleNotificationQueue _queue = BleNotificationQueue(
    send: (String uuid, List<int> frame) async {
      await backend?.notify(uuid, frame);
    },
    interval: notificationInterval,
  );

  /// Maximum buffered bytes per central before the buffer is considered bogus.
  static const int maxBufferBytes = 512;

  @override
  String get id => 'ble_peripheral';

  /// Identifiers of the connected centrals.
  List<String> get centralIds => List<String>.unmodifiable(_centrals);

  /// True when a backend was supplied (not necessarily started).
  bool get hasBackend => backend != null;

  /// The GATT services the peripheral publishes.
  ///
  /// Exposed so that the platform backend, the diagnostics screen and the tests
  /// read the same description: the specification's service, then the SIG
  /// Device Information one.
  List<BleGattService> get services => <BleGattService>[
        BleGattService(
          uuid: BleGatt.serviceUuid,
          characteristics: <BleGattCharacteristic>[
            BleGattCharacteristic(
              uuid: BleGatt.buttonStateUuid,
              properties: const <BleProperty>{
                BleProperty.read,
                BleProperty.notify,
              },
              read: buttonsFrame,
            ),
            const BleGattCharacteristic(
              uuid: BleGatt.hapticUuid,
              properties: <BleProperty>{BleProperty.write},
            ),
            const BleGattCharacteristic(
              uuid: BleGatt.appInfoUuid,
              properties: <BleProperty>{BleProperty.write},
            ),
          ],
        ),
        BleGattService(
          uuid: BleGatt.deviceInformationUuid,
          characteristics: <BleGattCharacteristic>[
            BleGattCharacteristic(
              uuid: BleGatt.manufacturerNameUuid,
              properties: const <BleProperty>{BleProperty.read},
              read: () => _ascii(BleGatt.manufacturerName),
            ),
            BleGattCharacteristic(
              uuid: BleGatt.modelNumberUuid,
              properties: const <BleProperty>{BleProperty.read},
              read: () => _ascii(BleGatt.modelNumber),
            ),
            BleGattCharacteristic(
              uuid: BleGatt.firmwareRevisionUuid,
              properties: const <BleProperty>{BleProperty.read},
              read: () => _ascii(BleGatt.firmwareRevision),
            ),
          ],
        ),
      ];

  /// Current button state as a `0x01` frame, which is what a read returns.
  ///
  /// The bare header (`[0x01]`) when no button is down.
  List<int> buttonsFrame() => ButtonStateMessage(_pressed).encode();

  /// Notifications waiting for their turn.
  int get pendingNotifications => _queue.length;

  /// Completes when every queued notification has been sent.
  Future<void> whenIdle() => _queue.idle;

  @override
  Future<void> onStart() async {
    final BlePeripheralBackend? backend = this.backend;
    if (backend == null) {
      throw UnimplementedError(
        'Bluetooth peripheral not wired: supply a BlePeripheralBackend '
        '(BluetoothGattServer on Android, CBPeripheralManager on iOS) to the '
        'constructor of $id before start()',
      );
    }
    _subscription = backend.events.listen(_onCentralEvent);
    try {
      await backend.advertise(deviceName: deviceName, services: services);
    } catch (_) {
      await _subscription?.cancel();
      _subscription = null;
      rethrow;
    }
  }

  @override
  Future<void> onStop() async {
    for (final Timer timer in _releaseTimers) {
      timer.cancel();
    }
    _releaseTimers.clear();
    _queue.clear();
    _buttons.clear();
    _pressed.clear();
    await _subscription?.cancel();
    _subscription = null;
    _buffers.clear();
    _centrals.clear();
    await backend?.stop();
  }

  /// Notifies the press matching [action] to the subscribed centrals.
  @override
  Future<void> emit(Action action) async {
    if (!isRunning) {
      throw StateError(
          'transport $id stopped: start() is required before emit()');
    }
    final int buttonId = _buttonIdFor(action);
    _setButton(buttonId, 1);
    final Duration? delay = autoRelease;
    if (delay != null) {
      late final Timer timer;
      timer = Timer(delay, () {
        _releaseTimers.remove(timer);
        if (isRunning) {
          _setButton(buttonId, 0);
        }
      });
      _releaseTimers.add(timer);
    }
  }

  /// Explicitly notifies the release of [action].
  Future<void> release(Action action) async {
    if (!isRunning) {
      throw StateError(
          'transport $id stopped: start() is required before release()');
    }
    _setButton(_buttonIdFor(action), 0);
  }

  /// Notifies the device status (`0x02`).
  Future<void> publishStatus({
    required int battery,
    required bool connected,
  }) async {
    if (!isRunning) {
      throw StateError(
        'transport $id stopped: start() is required before publishStatus()',
      );
    }
    _queue.add(
      BleGatt.buttonStateUuid,
      DeviceStatusMessage(battery: battery, connected: connected).encode(),
    );
  }

  /// Records a button value and queues the frames that carry it.
  ///
  /// Buttons changed before the queue takes the next frame share it; a button
  /// that appears twice is split into two frames, in order.
  void _setButton(int buttonId, int value) {
    if (value == 0) {
      _pressed.remove(buttonId);
    } else {
      _pressed[buttonId] = value;
    }
    _buttons.set(buttonId, value);
    Map<int, int>? batch = _buttons.nextBatch(ButtonStateMessage.maxButtons);
    while (batch != null) {
      _queue.add(BleGatt.buttonStateUuid, ButtonStateMessage(batch).encode());
      batch = _buttons.nextBatch(ButtonStateMessage.maxButtons);
    }
  }

  int _buttonIdFor(Action action) {
    final Keymap? table = keymap;
    if (table == null) {
      throw ArgumentError(
        'no binding table: cannot translate ${action.name} into a button '
        'identifier',
      );
    }
    final List<int> candidates = table.bindings.entries
        .where((MapEntry<int, Action> entry) => entry.value == action)
        .map((MapEntry<int, Action> entry) => entry.key)
        .toList()
      ..sort();
    if (candidates.isEmpty) {
      throw ArgumentError(
        'action ${action.name} is not bound to any button in the table',
      );
    }
    return candidates.first;
  }

  void _onCentralEvent(BleCentralEvent event) {
    switch (event) {
      case BleCentralConnected(:final String centralId):
        if (!_centrals.contains(centralId)) {
          _centrals.add(centralId);
        }
        publish(TransportConnected(transportId: id, peerId: centralId));
      case BleCentralDisconnected(
          :final String centralId,
          :final String? reason,
        ):
        _centrals.remove(centralId);
        _buffers.removeWhere(
          (String key, List<int> _) => key.startsWith('$centralId/'),
        );
        publish(
          TransportDisconnected(
            transportId: id,
            peerId: centralId,
            reason: reason,
          ),
        );
      case BleCentralWrite(
          :final String centralId,
          :final String characteristicUuid,
          :final List<int> value,
        ):
        _onWrite(centralId, characteristicUuid, value);
    }
  }

  void _onWrite(String centralId, String characteristicUuid, List<int> value) {
    final String key = '$centralId/$characteristicUuid';
    final List<int> buffer = _buffers.putIfAbsent(key, () => <int>[])
      ..addAll(value);
    while (true) {
      final ({ObcMessage message, int consumed})? decoded =
          ObcCodec.tryDecode(buffer);
      if (decoded == null) {
        final int discard = ObcCodec.discardCount(buffer);
        if (discard > 0) {
          buffer.removeRange(0, discard);
        }
        if (buffer.length > maxBufferBytes) {
          // Bogus write: start over from a clean buffer.
          publishError('BLE buffer overflow for $centralId', peerId: centralId);
          buffer.clear();
        }
        return;
      }
      buffer.removeRange(0, decoded.consumed);
      _publishMessage(centralId, characteristicUuid, decoded.message);
    }
  }

  void _publishMessage(
    String centralId,
    String characteristicUuid,
    ObcMessage message,
  ) {
    // A frame written to a characteristic that does not carry it is not a
    // message: the specification gives each channel one direction and one type,
    // and accepting anything lets a mistake pass for a command.
    final bool expectedOnCharacteristic = switch (message) {
      HapticCommand() => characteristicUuid == BleGatt.hapticUuid,
      AppInfo() => characteristicUuid == BleGatt.appInfoUuid,
      ButtonState() => characteristicUuid == BleGatt.buttonStateUuid,
      DeviceStatus() => characteristicUuid == BleGatt.buttonStateUuid,
    };
    if (!expectedOnCharacteristic) {
      publishError(
        'message 0x${message.type.code.toRadixString(16)} written to '
        '$characteristicUuid, which does not carry it',
        peerId: centralId,
      );
      return;
    }
    if (message is ButtonState) {
      final Keymap? table = keymap;
      if (table != null) {
        for (final MapEntry<int, int> entry in message.buttons.entries) {
          if (entry.value == 0) {
            continue;
          }
          final Action action = table.actionFor(entry.key);
          if (action == Action.none) {
            continue;
          }
          publish(TransportActionReceived(
            transportId: id,
            action: action,
            peerId: centralId,
            value: entry.value,
          ));
        }
      }
    }
    publish(TransportMessageReceived(
      transportId: id,
      message: message,
      peerId: centralId,
    ));
  }

  static List<int> _ascii(String value) =>
      value.codeUnits.map((int unit) => unit & 0x7F).toList();
}
