/// Did the training application look for the bridge before it was published?
///
/// MyWhoosh browses for `_openbikecontrol._tcp` once, at startup: measured by
/// BikeControl on 6.2.3, whose probe shows that a Bonjour service started after
/// the game puts no browse on the wire, and the game's button stays dead until
/// the game restarts. The bridge cannot read the game's mind, but it can read
/// the wire: a browse seen before the announcement began, and none since, is
/// the state that leaves the rider with a dead button while everything on our
/// side looks right.
///
/// This file is the decision, with no socket and no clock of its own: the caller
/// passes the timestamps, so every case is testable without a network.
///
/// The honest limit: the wire says a browse happened, not who sent it. Another
/// bridge or a diagnostic tool on the same network can browse too. What is
/// measured is the order of two events; what is inferred is that the game is
/// the browser.
library;

import 'dart:typed_data';

import 'dns_sd.dart';

/// What the bridge knows about the moment the application looked.
enum LateDiscovery {
  /// Nothing to say: no browse seen, or nothing published yet.
  noEvidence,

  /// A browse arrived after the announcement: the application can see us.
  sawBridge,

  /// Every browse seen arrived before the announcement began, and it has been
  /// quiet since: the game probably looked once, too early.
  askedTooEarly,
}

/// True when [packet] is a query for the OpenBikeControl service type.
///
/// Accepts the PTR question a browser sends (`_openbikecontrol._tcp.local`), the
/// meta-query for the list of service types (`_services._dns-sd._udp.local`),
/// and the SRV/TXT questions a client sends once it knows the instance name.
/// Case is folded: DNS names are case-insensitive.
bool isOpenBikeControlQuery(
  Uint8List packet, {
  String serviceType = '_openbikecontrol._tcp.local',
}) {
  final String type = serviceType.toLowerCase();
  for (final ({String name, int type}) question
      in DnsReader.questions(packet)) {
    final String name = question.name.toLowerCase();
    if (name == type) return true;
    if (name.endsWith('.$type')) return true;
    if (name == '_services._dns-sd._udp.local') return true;
  }
  return false;
}

/// Tracks the order of two events: the announcement, and the browse.
///
/// [horizon] bounds how long "asked too early" stays true: after that the rider
/// has probably restarted the game, and repeating the advice would train them to
/// ignore it.
class LateDiscoveryDetector {
  /// Creates a detector with an empty history.
  LateDiscoveryDetector({this.horizon = const Duration(minutes: 10)});

  /// How long an early browse still counts as the reason the button is dead.
  final Duration horizon;

  DateTime? _publishedAt;
  DateTime? _lastBrowseAt;

  /// When the current announcement began, `null` while stopped.
  DateTime? get publishedAt => _publishedAt;

  /// When a browse was last seen on the wire, `null` when none ever was.
  DateTime? get lastBrowseAt => _lastBrowseAt;

  /// Records that the announcement began at [at].
  void published(DateTime at) {
    _publishedAt = at;
  }

  /// Records that the announcement stopped.
  ///
  /// The browse history is kept: a rider who stops and starts the bridge still
  /// has a game that looked before the first start.
  void stopped() {
    _publishedAt = null;
  }

  /// Records a browse seen at [at].
  void browse(DateTime at) {
    final DateTime? previous = _lastBrowseAt;
    if (previous == null || at.isAfter(previous)) {
      _lastBrowseAt = at;
    }
  }

  /// What the bridge can tell the rider at [now].
  LateDiscovery verdictAt(DateTime now) {
    final DateTime? published = _publishedAt;
    if (published == null) return LateDiscovery.noEvidence;
    final DateTime? browse = _lastBrowseAt;
    if (browse == null) return LateDiscovery.noEvidence;
    if (!browse.isBefore(published)) return LateDiscovery.sawBridge;
    if (now.difference(published) > horizon) return LateDiscovery.noEvidence;
    return LateDiscovery.askedTooEarly;
  }
}
