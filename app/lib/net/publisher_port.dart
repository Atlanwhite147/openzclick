/// What the application needs from a publication towards a training app.
///
/// One output, one transport: the implementation opens a TCP server and
/// announces it over mDNS. The console part lives here too, because the
/// interface shows it in the same card: a bridge *serves* consoles, a phone
/// drives it from the page the bridge itself serves.
library;

import 'package:openzclick_core/openzclick_core.dart';

/// Publication state read by the interface.
abstract interface class PublisherPort {
  /// Called whenever the state below changes.
  void Function()? onChanged;

  /// True when the publication runs.
  bool get running;

  /// True when the service is announced over mDNS.
  bool get advertise;

  /// Requested port, `0` for an ephemeral one.
  int get port;

  /// Port actually in use, `null` while stopped.
  int? get listeningPort;

  /// Address to type into an application that cannot discover the service.
  String? get address;

  /// Number of connected applications.
  int get peers;

  /// Last fault, `null` when the last operation succeeded.
  String? get error;

  /// Whether the application looked for the bridge before it was announced.
  ///
  /// See `LateDiscoveryDetector`: a game that browses once at startup and finds
  /// nothing keeps its button dead, and saying so is the only help the bridge
  /// can offer.
  LateDiscovery get discovery;

  /// Starts announcing and listening.
  Future<void> start();

  /// Stops both.
  Future<void> stop();

  /// Sends [action] to every connected application.
  Future<void> publish(Action action);

  /// Releases everything.
  Future<void> dispose();

  /// URL a browser console dials, `null` when this host serves no console.
  ///
  /// [host] is the address the rider can reach from the other device: the bridge
  /// cannot guess which of its interfaces the phone sees.
  String? consoleUrl(String host);

  /// Code a console must present, empty when there is no relay.
  String get consoleToken;

  /// Number of connected consoles.
  int get consoles;

  /// Port of the console relay, `null` when this host serves none.
  ///
  /// The address alone is not enough for a QR code: a phone also needs the port
  /// to dial, and it is not the one the training application uses.
  int? get consolePort;

  /// Actions typed in a console: applied exactly like a controller press.
  Stream<Action> get consoleActions;

  /// Publishes the state the consoles display.
  Future<void> publishConsoleState({
    required String profileId,
    required int gearIndex,
    required int gearCount,
    required String mode,
    required String lastAction,
  });
}
