import 'dart:typed_data';

import 'package:openzclick_core/openzclick_core.dart';
import 'package:test/test.dart';

Uint8List _query(String name, {int type = DnsType.ptr}) =>
    Uint8List.fromList(DnsPacket.query(name, type: type));

void main() {
  group('isOpenBikeControlQuery', () {
    test('a PTR question for the service type is a browse', () {
      expect(
        isOpenBikeControlQuery(_query('_openbikecontrol._tcp.local')),
        isTrue,
      );
    });

    test('the DNS-SD meta-query counts: a browser lists the types first', () {
      expect(
        isOpenBikeControlQuery(_query('_services._dns-sd._udp.local')),
        isTrue,
      );
    });

    test('an instance level question counts once the name is known', () {
      expect(
        isOpenBikeControlQuery(_query(
          'openzclick._openbikecontrol._tcp.local',
          type: DnsType.srv,
        )),
        isTrue,
      );
    });

    test('case is folded: DNS names are case-insensitive', () {
      expect(
        isOpenBikeControlQuery(_query('_OpenBikeControl._TCP.local')),
        isTrue,
      );
    });

    test('a browse for another service type is not ours', () {
      expect(isOpenBikeControlQuery(_query('_http._tcp.local')), isFalse);
      expect(isOpenBikeControlQuery(_query('_zwift._tcp.local')), isFalse);
    });

    test('a truncated packet answers false instead of throwing', () {
      expect(
          isOpenBikeControlQuery(Uint8List.fromList(<int>[0, 0, 0])), isFalse);
      expect(
        isOpenBikeControlQuery(Uint8List.fromList(<int>[
          0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, // header claiming one question
          5, 0x5f, // then nothing usable
        ])),
        isFalse,
      );
    });

    test('an announcement is not a question', () {
      final Uint8List announcement = Uint8List.fromList(
        DnsPacket.announcement(
          instance: 'openzclick',
          serviceType: '_openbikecontrol._tcp.local',
          host: 'bridge',
          port: 47123,
          txt: <String, String>{'version': '1'},
          addresses: <String>['192.168.1.24'],
        ),
      );
      expect(isOpenBikeControlQuery(announcement), isFalse);
    });
  });

  group('LateDiscoveryDetector', () {
    final DateTime t0 = DateTime.utc(2026, 11, 29, 10);

    test('nothing published, nothing said', () {
      final LateDiscoveryDetector detector = LateDiscoveryDetector();
      detector.browse(t0);
      expect(detector.verdictAt(t0), LateDiscovery.noEvidence);
    });

    test('published with no browse seen stays silent', () {
      final LateDiscoveryDetector detector = LateDiscoveryDetector()
        ..published(t0);
      expect(detector.verdictAt(t0.add(const Duration(seconds: 30))),
          LateDiscovery.noEvidence);
    });

    test('a browse before the announcement is the dead button case', () {
      final LateDiscoveryDetector detector = LateDiscoveryDetector()
        ..browse(t0)
        ..published(t0.add(const Duration(seconds: 20)));
      expect(
        detector.verdictAt(t0.add(const Duration(seconds: 40))),
        LateDiscovery.askedTooEarly,
      );
    });

    test('a browse after the announcement means the game can see us', () {
      final LateDiscoveryDetector detector = LateDiscoveryDetector()
        ..published(t0)
        ..browse(t0.add(const Duration(seconds: 5)));
      expect(
        detector.verdictAt(t0.add(const Duration(seconds: 6))),
        LateDiscovery.sawBridge,
      );
    });

    test('the early verdict expires, so the advice is not repeated forever',
        () {
      final LateDiscoveryDetector detector = LateDiscoveryDetector(
        horizon: const Duration(minutes: 10),
      )
        ..browse(t0)
        ..published(t0.add(const Duration(seconds: 20)));
      expect(
        detector.verdictAt(t0.add(const Duration(minutes: 11))),
        LateDiscovery.noEvidence,
      );
    });

    test('a restart keeps the early browse as the reason', () {
      final LateDiscoveryDetector detector = LateDiscoveryDetector()
        ..browse(t0)
        ..published(t0.add(const Duration(seconds: 20)))
        ..stopped()
        ..published(t0.add(const Duration(minutes: 1)));
      expect(
        detector.verdictAt(t0.add(const Duration(minutes: 2))),
        LateDiscovery.askedTooEarly,
      );
    });

    test('an older browse does not erase a newer one', () {
      final LateDiscoveryDetector detector = LateDiscoveryDetector()
        ..published(t0)
        ..browse(t0.add(const Duration(seconds: 5)))
        ..browse(t0.add(const Duration(seconds: 2)));
      expect(detector.lastBrowseAt, t0.add(const Duration(seconds: 5)));
      expect(
        detector.verdictAt(t0.add(const Duration(seconds: 6))),
        LateDiscovery.sawBridge,
      );
    });
  });
}
