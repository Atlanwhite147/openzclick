/// The native Bluetooth peripheral backend.
///
/// The transport describes the services; this file hands them to the platform
/// and carries the events back. Android is the only host wired today, because it
/// is the one whose `BluetoothGattServer` can advertise from a normal
/// application without an Apple entitlement: on iOS and macOS the same contract
/// waits for a `CBPeripheralManager` implementation, and [create] returns `null`
/// there rather than a backend that fails on the first press.
///
/// Two conventions of the channel:
///
///  * **Reads are answered from the last value the bridge sent.** A GATT read is
///    synchronous on the platform side, and a round trip to Dart would need a
///    pending result per read. The backend therefore caches what it notified,
///    seeded at advertisement time with the value each readable characteristic
///    answered then, and a read returns that cache. It is the same value the
///    application would have received by notification.
///  * **One event per central action**: connection, disconnection and write
///    arrive as they happen, so that the transport can put them back in order.
library;

import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:openzclick_transports/openzclick_transports.dart';

/// Platform channel of the peripheral.
const String blePeripheralChannelName = 'openzclick/ble_peripheral';

/// Bluetooth peripheral backend served by the host application.
class MethodChannelBlePeripheral implements BlePeripheralBackend {
  /// Creates the backend on [channel], and starts listening for events.
  MethodChannelBlePeripheral({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(blePeripheralChannelName) {
    _channel.setMethodCallHandler(_onCall);
  }

  final MethodChannel _channel;
  final StreamController<BleCentralEvent> _events =
      StreamController<BleCentralEvent>.broadcast();

  /// True once [advertise] succeeded.
  bool get isAdvertising => _advertising;
  bool _advertising = false;

  @override
  Stream<BleCentralEvent> get events => _events.stream;

  @override
  Future<void> advertise({
    required String deviceName,
    required List<BleGattService> services,
  }) async {
    final bool? ok = await _channel.invokeMethod<bool>(
      'advertise',
      <String, Object?>{
        'deviceName': deviceName,
        'services': <Map<String, Object?>>[
          for (final BleGattService service in services)
            <String, Object?>{
              'uuid': service.uuid,
              'characteristics': <Map<String, Object?>>[
                for (final BleGattCharacteristic characteristic
                    in service.characteristics)
                  <String, Object?>{
                    'uuid': characteristic.uuid,
                    'properties': <String>[
                      for (final BleProperty property
                          in characteristic.properties)
                        property.name,
                    ],
                    'value': characteristic.read?.call() ?? const <int>[],
                  },
              ],
            },
        ],
      },
    );
    if (ok != true) {
      throw StateError(
        'the platform refused the Bluetooth peripheral: check that Bluetooth '
        'is on and that the advertising permission was granted',
      );
    }
    _advertising = true;
  }

  @override
  Future<void> notify(String characteristicUuid, List<int> value) async {
    await _channel.invokeMethod<void>('notify', <String, Object?>{
      'uuid': characteristicUuid,
      'value': value,
    });
  }

  @override
  Future<void> stop() async {
    _advertising = false;
    await _channel.invokeMethod<void>('stop');
  }

  /// Releases the event stream.
  Future<void> dispose() async {
    await _events.close();
  }

  Future<Object?> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'connected':
        _events.add(BleCentralConnected(centralId: '${call.arguments}'));
      case 'disconnected':
        _events.add(
          BleCentralDisconnected(
            centralId: '${call.arguments}',
            reason: 'the central closed the link',
          ),
        );
      case 'write':
        final Map<Object?, Object?> arguments =
            (call.arguments as Map<Object?, Object?>?) ?? <Object?, Object?>{};
        final List<Object?> raw =
            (arguments['value'] as List<Object?>?) ?? const <Object?>[];
        _events.add(
          BleCentralWrite(
            centralId: '${arguments['centralId']}',
            characteristicUuid: '${arguments['uuid']}',
            value: <int>[for (final Object? byte in raw) (byte as num).toInt()],
          ),
        );
    }
    return null;
  }
}

/// Backend of the current host, `null` where the peripheral is not wired.
///
/// Android only: `BluetoothGattServer` is the one peripheral API a normal
/// application can drive without an entitlement, and it is where an application
/// connecting over Bluetooth would look for the specification's service.
BlePeripheralBackend? createBlePeripheralBackend() {
  if (Platform.isAndroid) return MethodChannelBlePeripheral();
  return null;
}
