/// Listens for the browse a training application sends before it connects.
///
/// The bridge already answers queries: [DartMdnsAdvertiser] binds the mDNS port
/// and replies. This file reads the same traffic the other way round, because
/// the moment of a browse is information the bridge needs: MyWhoosh looks for
/// `_openbikecontrol._tcp` once, at startup, so a browse that arrives before the
/// announcement is the explanation for a button that stays dead.
///
/// It shares port 5353 with the advertiser through `reuseAddress` and
/// `reusePort`; a host that refuses the share makes [start] answer `false`, and
/// the detector then says nothing rather than guessing. Nothing is ever sent
/// from this socket.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:openzclick_core/openzclick_core.dart';

/// mDNS multicast address watched by [MdnsQueryWatcher].
const String mdnsWatchAddress = '224.0.0.251';

/// mDNS port watched by [MdnsQueryWatcher].
const int mdnsWatchPort = 5353;

/// Watches the mDNS traffic and reports the browses for one service type.
class MdnsQueryWatcher {
  /// Creates a watcher for [serviceType].
  MdnsQueryWatcher({this.serviceType = '_openbikecontrol._tcp.local'});

  /// Service type a packet has to ask for to be reported.
  final String serviceType;

  final StreamController<DateTime> _browses =
      StreamController<DateTime>.broadcast();
  RawDatagramSocket? _socket;
  bool _started = false;

  /// True when the socket is open and browses can arrive.
  bool get isWatching => _socket != null;

  /// Browsing events, one per qualifying packet, stamped when it was read.
  Stream<DateTime> get browses => _browses.stream;

  /// Opens the socket, `false` when the host refuses port 5353 to a second
  /// listener. A watcher that cannot listen stays silent: no browse is invented.
  Future<bool> start() async {
    if (_started) return _socket != null;
    _started = true;
    try {
      RawDatagramSocket socket;
      try {
        socket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          mdnsWatchPort,
          reuseAddress: true,
          reusePort: true,
        );
      } on SocketException {
        socket = await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          mdnsWatchPort,
          reuseAddress: true,
        );
      }
      socket.joinMulticast(InternetAddress(mdnsWatchAddress));
      socket.listen((RawSocketEvent event) {
        if (event != RawSocketEvent.read) return;
        final Datagram? datagram = socket.receive();
        if (datagram == null) return;
        handleDatagram(datagram.data, at: DateTime.now());
      });
      _socket = socket;
      return true;
    } catch (_) {
      // A host without multicast, or a port already taken without sharing.
      _socket = null;
      return false;
    }
  }

  /// Closes the socket, no effect when it was never opened.
  Future<void> stop() async {
    _started = false;
    _socket?.close();
    _socket = null;
  }

  /// Releases the event stream.
  Future<void> dispose() async {
    await stop();
    await _browses.close();
  }

  /// Handles one packet read from the network.
  ///
  /// Public so that the decision is testable with bytes built in a test, without
  /// a socket: [at] is the moment the packet was read.
  void handleDatagram(List<int> data, {DateTime? at}) {
    if (data.isEmpty) return;
    final Uint8List bytes = Uint8List.fromList(data);
    if (!isOpenBikeControlQuery(bytes, serviceType: serviceType)) return;
    if (!_browses.isClosed) _browses.add(at ?? DateTime.now());
  }
}
