/// The Bluetooth peripheral as the application uses it.
///
/// A second way out for the bridge: the network announcement reaches MyWhoosh,
/// and the GATT service reaches the applications that only look for a Bluetooth
/// controller. Both are fed by the same actions, and neither is started
/// implicitly: the switch lives in the Advanced screen, because a rider whose
/// application speaks the network does not need a radio on.
///
/// Where the host has no backend the object stays silent and [supported] is
/// false, which the interface shows as a disabled switch rather than a promise.
library;

import 'dart:async';

import 'package:openzclick_core/openzclick_core.dart';
import 'package:openzclick_transports/openzclick_transports.dart';

import '../ble/ble_peripheral_backend.dart';

/// Publishes presses over a Bluetooth peripheral.
class PeripheralPublisher {
  /// Creates the publisher for the host.
  ///
  /// [backend] is supplied by the tests; on a real run the host decides.
  PeripheralPublisher({
    BlePeripheralBackend? backend,
    Keymap? keymap,
    this.deviceName = 'openzclick',
  }) : _backend = backend ?? createBlePeripheralBackend() {
    _transport = BlePeripheralTransport(
      backend: _backend,
      keymap: keymap,
      deviceName: deviceName,
    );
  }

  /// Name announced to a central.
  final String deviceName;

  final BlePeripheralBackend? _backend;
  late final BlePeripheralTransport _transport;
  StreamSubscription<TransportEvent>? _subscription;

  /// True when the host can serve the GATT service at all.
  bool get supported => _backend != null;

  /// True while the service is advertised.
  bool running = false;

  /// Last fault, `null` when the last operation succeeded.
  String? error;

  /// Number of applications connected over Bluetooth.
  int get peers => _transport.centralIds.length;

  /// Actions a central wrote back, for the diagnostics screen.
  Stream<Action> get actions => _actions.stream;
  final StreamController<Action> _actions =
      StreamController<Action>.broadcast();

  /// Called whenever [running] or [error] changes.
  void Function()? onChanged;

  /// Starts advertising the service.
  Future<void> start() async {
    error = null;
    _subscription = _transport.events.listen(_onEvent);
    try {
      await _transport.start();
      running = true;
    } catch (e) {
      running = false;
      error = e is UnimplementedError
          ? 'Bluetooth peripheral not wired on this device'
          : e.toString();
      await _subscription?.cancel();
      _subscription = null;
    }
    onChanged?.call();
  }

  /// Stops advertising, and disconnects the centrals.
  Future<void> stop() async {
    await _subscription?.cancel();
    _subscription = null;
    await _transport.stop();
    running = false;
    onChanged?.call();
  }

  /// Sends [action] to every connected application.
  Future<void> publish(Action action) async {
    if (!running) return;
    await _transport.emit(action);
  }

  /// Releases everything.
  Future<void> dispose() async {
    await stop();
    await _actions.close();
  }

  void _onEvent(TransportEvent event) {
    if (event is TransportActionReceived) {
      _actions.add(event.action);
    } else if (event is TransportError) {
      error = event.message;
    }
    onChanged?.call();
  }
}
