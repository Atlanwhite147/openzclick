import 'dart:typed_data';

import 'package:openzclick_core/openzclick_core.dart';
import 'package:openzclick_transports/src/mdns_query_watcher.dart';
import 'package:test/test.dart';

Uint8List _query(String name, {int type = DnsType.ptr}) =>
    Uint8List.fromList(DnsPacket.query(name, type: type));

void main() {
  group('MdnsQueryWatcher', () {
    late MdnsQueryWatcher watcher;
    late List<DateTime> seen;

    setUp(() {
      watcher = MdnsQueryWatcher();
      seen = <DateTime>[];
      watcher.browses.listen(seen.add);
    });

    tearDown(() => watcher.dispose());

    test('a browse for our service type is reported with its timestamp',
        () async {
      final DateTime at = DateTime.utc(2026, 11, 29, 10, 0, 2);
      watcher.handleDatagram(_query('_openbikecontrol._tcp.local'), at: at);
      await Future<void>.delayed(Duration.zero);
      expect(seen, <DateTime>[at]);
    });

    test('another service type is ignored', () async {
      watcher.handleDatagram(_query('_http._tcp.local'));
      await Future<void>.delayed(Duration.zero);
      expect(seen, isEmpty);
    });

    test('an announcement from another bridge is not a browse', () async {
      watcher.handleDatagram(
        DnsPacket.announcement(
          instance: 'other',
          serviceType: '_openbikecontrol._tcp.local',
          host: 'other',
          port: 47123,
          txt: <String, String>{'version': '1'},
          addresses: <String>['192.168.1.30'],
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(seen, isEmpty);
    });

    test('an empty or garbage packet is dropped without throwing', () async {
      watcher.handleDatagram(const <int>[]);
      watcher.handleDatagram(const <int>[0xFF, 0x00, 0x13]);
      await Future<void>.delayed(Duration.zero);
      expect(seen, isEmpty);
    });

    test('nothing is watching before start, and stop is safe twice', () async {
      expect(watcher.isWatching, isFalse);
      await watcher.stop();
      await watcher.stop();
      expect(watcher.isWatching, isFalse);
    });
  });
}
