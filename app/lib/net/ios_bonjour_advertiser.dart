/// Service announcement on iOS, through the system Bonjour publisher.
///
/// iOS refuses a raw multicast socket without Apple's multicast entitlement, but
/// it does publish a Bonjour service on behalf of an application that asks for
/// it: the daemon emits the multicast, not the application. BikeControl measured
/// that on an iPhone with `dns_sd`, and Foundation's `NetService` is the same
/// path with a delegate in front of it.
///
/// **Why not `NWListener`**: a `NWListener` owns a TCP port. The bridge already
/// owns one, opened by Dart for the protocol, and a second listener on the same
/// port cannot bind (the first socket did not ask for `SO_REUSEPORT`). Publishing
/// a service on a port one does not own is what `NetService` does, and it needs
/// no entitlement either. The choice is recorded here rather than in the code of
/// the announcement, because it is the kind of thing that gets "fixed" back.
///
/// The advertisement carries the specification's TXT records unchanged; the A
/// record comes from the system, which knows the phone's address on each
/// interface and updates it when the rider changes network.
library;

import 'package:flutter/services.dart';
import 'package:openzclick_transports/openzclick_transports.dart';

/// Channel of the iOS Bonjour publisher.
const String iosBonjourChannelName = 'openzclick/bonjour';

/// [MdnsAdvertiser] served by `NetService` in the iOS runner.
class IosBonjourAdvertiser implements MdnsAdvertiser {
  /// Creates the advertiser on [channel].
  IosBonjourAdvertiser({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(iosBonjourChannelName);

  final MethodChannel _channel;

  /// Last service asked to be published, `null` when none.
  MdnsService? _current;

  /// True when a service is published.
  bool get isAdvertising => _current != null;

  @override
  Future<void> register(MdnsService service) async {
    MdnsTxt.validate(service.txt);
    final bool? published = await _channel.invokeMethod<bool>(
      'register',
      <String, Object?>{
        'name': service.instanceName,
        'type': service.serviceType,
        'port': service.port,
        'txt': service.txt,
      },
    );
    if (published != true) {
      throw StateError(
        'the system refused to publish ${service.instanceName}: local network '
        'permission may have been declined',
      );
    }
    _current = service;
  }

  @override
  Future<void> unregister() async {
    _current = null;
    await _channel.invokeMethod<void>('unregister');
  }
}
