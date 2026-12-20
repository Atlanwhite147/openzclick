/// Pure Dart mDNS/DNS-SD responder used to publish the bridge on a local
/// network, with no platform-specific code.
///
/// It listens on `224.0.0.251:5353`, answers PTR/SRV/TXT/A queries for the
/// announced service and re-announces itself periodically. The DNS encoder is
/// deliberately simple (no name compression on output, compression tolerated on
/// input) so that the same code runs on Android, iOS, Windows, macOS and Linux.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'mdns_advertiser.dart';

/// mDNS multicast address.
const String mdnsMulticastAddress = '224.0.0.251';

/// mDNS port.
const int mdnsPort = 5353;

/// DNS record types used by the responder.
abstract final class DnsType {
  /// IPv4 address.
  static const int a = 1;

  /// Pointer to a service instance.
  static const int ptr = 12;

  /// Service location.
  static const int srv = 33;

  /// Free-form key/value pairs.
  static const int txt = 16;
}

/// Encodes and decodes the subset of DNS used by DNS-SD.
abstract final class DnsWire {
  /// Encodes a dotted name into DNS label format.
  static List<int> encodeName(String name) {
    final List<int> out = <int>[];
    for (final String label in name.split('.')) {
      if (label.isEmpty) continue;
      final List<int> bytes = utf8.encode(label);
      if (bytes.length > 63) {
        throw ArgumentError.value(label, 'label', 'longer than 63 bytes');
      }
      out.add(bytes.length);
      out.addAll(bytes);
    }
    out.add(0);
    return out;
  }

  /// Decodes a possibly compressed name starting at [offset].
  ///
  /// Returns the name and the offset just after it in the original buffer.
  static ({String name, int next}) decodeName(List<int> data, int offset) {
    final StringBuffer result = StringBuffer();
    int index = offset;
    int? jumpTarget;
    int guard = 0;

    while (true) {
      if (index >= data.length) break;
      final int length = data[index];
      if (length == 0) {
        index++;
        break;
      }
      if ((length & 0xC0) == 0xC0) {
        if (index + 1 >= data.length) break;
        final int pointer = ((length & 0x3F) << 8) | data[index + 1];
        jumpTarget ??= index + 2;
        index = pointer;
        if (++guard > 16) break;
        continue;
      }
      final int end = index + 1 + length;
      if (end > data.length) break;
      if (result.isNotEmpty) result.write('.');
      result.write(
          utf8.decode(data.sublist(index + 1, end), allowMalformed: true));
      index = end;
      if (++guard > 128) break;
    }

    return (name: result.toString(), next: jumpTarget ?? index);
  }

  /// Builds a DNS query, used by the tests and the diagnostics screen.
  static List<int> buildQuery(String name, {int type = DnsType.ptr}) {
    final List<int> out = <int>[
      0, 0, // id
      0, 0, // flags: standard query
      0, 1, // questions
      0, 0, 0, 0, 0, 0, // no answers, authority or additional
    ];
    out.addAll(encodeName(name));
    out
      ..add((type >> 8) & 0xFF)
      ..add(type & 0xFF)
      ..add(0)
      ..add(1); // class IN
    return out;
  }

  /// Extracts the questions of a DNS query.
  static List<({String name, int type})> parseQuestions(List<int> data) {
    if (data.length < 12) return const <({String name, int type})>[];
    final int count = (data[4] << 8) | data[5];
    int offset = 12;
    final List<({String name, int type})> questions =
        <({String name, int type})>[];
    for (int i = 0; i < count && offset < data.length; i++) {
      final ({String name, int next}) decoded = decodeName(data, offset);
      offset = decoded.next;
      if (offset + 4 > data.length) break;
      final int type = (data[offset] << 8) | data[offset + 1];
      offset += 4;
      questions.add((name: decoded.name, type: type));
    }
    return questions;
  }
}

/// Writes DNS records into a response packet.
class _DnsWriter {
  final List<int> bytes = <int>[];
  int _answerCount = 0;

  void header({required int questionCount}) {
    bytes.addAll(<int>[
      0, 0, // id 0: mDNS responses carry no identifier
      0x84, 0x00, // response, authoritative
      0, questionCount,
      0, 0, // answers patched later
      0, 0, 0, 0,
    ]);
  }

  void patchAnswerCount() {
    bytes[6] = (_answerCount >> 8) & 0xFF;
    bytes[7] = _answerCount & 0xFF;
  }

  void answer({
    required String name,
    required int type,
    required int ttl,
    required List<int> rdata,
  }) {
    bytes.addAll(DnsWire.encodeName(name));
    bytes
      ..add((type >> 8) & 0xFF)
      ..add(type & 0xFF)
      ..add(0x80) // cache flush
      ..add(1) // class IN
      ..add((ttl >> 24) & 0xFF)
      ..add((ttl >> 16) & 0xFF)
      ..add((ttl >> 8) & 0xFF)
      ..add(ttl & 0xFF)
      ..add((rdata.length >> 8) & 0xFF)
      ..add(rdata.length & 0xFF)
      ..addAll(rdata);
    _answerCount++;
  }
}

/// Publishes one service on the local network with multicast DNS.
///
/// The responder answers PTR, SRV, TXT and A queries, announces twice on
/// registration and re-announces every [announceInterval]. Unregistering sends
/// a goodbye packet with a zero TTL.
class DartMdnsAdvertiser implements MdnsAdvertiser {
  /// Creates an advertiser.
  ///
  /// [hostName] defaults to the sanitised instance name; [addresses] is resolved
  /// at registration time when omitted.
  DartMdnsAdvertiser({
    this.hostName,
    this.addresses,
    this.announceInterval = const Duration(seconds: 20),
    this.ttl = 120,
  });

  /// Host name advertised in the A record, without the `.local` suffix.
  final String? hostName;

  /// IPv4 addresses advertised; resolved from the interfaces when null.
  final List<String>? addresses;

  /// Delay between two announcements.
  final Duration announceInterval;

  /// Record time to live, in seconds.
  final int ttl;

  RawDatagramSocket? _socket;
  MdnsService? _service;
  Timer? _timer;
  String _host = 'openzclick';
  String _serviceType = '_openbikecontrol._tcp.local';
  List<String> _resolved = const <String>[];

  /// Effective TCP port of the current announcement, null when idle.
  int? get announcedPort => _service?.port;

  @override
  Future<void> register(MdnsService service) async {
    // A second registration replaces the first one: releasing the previous
    // socket first keeps a single announcement alive.
    _timer?.cancel();
    _timer = null;
    _socket?.close();
    _socket = null;

    _service = service;
    _host = (hostName ?? _sanitise(service.instanceName)).toLowerCase();
    // DNS-SD names always end with the local domain.
    final String type = service.serviceType.toLowerCase();
    _serviceType = type.endsWith('.local') ? type : '$type.local';

    _resolved = addresses ?? await _resolveAddresses();

    RawDatagramSocket socket;
    try {
      // Windows has no SO_REUSEPORT: asking for it throws there, and not
      // always a SocketException, so it is never asked for on Windows.
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        mdnsPort,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
    } catch (_) {
      // Some platforms refuse port sharing; a plain bind still serves queries.
      socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        mdnsPort,
        reuseAddress: true,
      );
    }
    _socket = socket;
    await _join(socket);
    socket.broadcastEnabled = true;
    socket.listen(_onPacket);

    // Burst of three announcements: UDP loses packets, and Android filters
    // multicast queries unless the application holds a multicast lock.
    for (int i = 0; i < 3; i++) {
      _send(_buildResponse(questions: const <({String name, int type})>[]));
      if (i < 2) {
        await Future<void>.delayed(Duration(milliseconds: 250 * (i + 1)));
      }
    }

    _timer?.cancel();
    _timer = Timer.periodic(announceInterval, (_) {
      _send(_buildResponse(questions: const <({String name, int type})>[]));
    });
  }

  @override
  Future<void> unregister() async {
    _timer?.cancel();
    _timer = null;
    final MdnsService? service = _service;
    if (service != null) {
      // Goodbye packet: same records, TTL 0.
      _send(_buildResponse(
          questions: const <({String name, int type})>[], goodbye: true));
    }
    _service = null;
    _socket?.close();
    _socket = null;
  }

  void _onPacket(RawSocketEvent event) {
    if (event != RawSocketEvent.read) return;
    final Datagram? datagram = _socket?.receive();
    if (datagram == null) return;
    final List<({String name, int type})> questions =
        DnsWire.parseQuestions(datagram.data);
    if (questions.isEmpty) return;

    final List<({String name, int type})> matching =
        questions.where(_matches).toList();
    if (matching.isEmpty) return;

    final List<int> response = _buildResponse(questions: matching);
    // Answer both ways: to the source port (client asked for a unicast reply)
    // and on the multicast group, as classic DNS-SD responders do.
    _socket?.send(response, datagram.address, datagram.port);
    if (datagram.port != mdnsPort) {
      _multicast(response);
    }
  }

  bool _matches(({String name, int type}) question) {
    final MdnsService? service = _service;
    if (service == null) return false;
    final String q = question.name.toLowerCase();
    final String type = _serviceType;
    final String instance = '${service.instanceName}.$type'.toLowerCase();
    final String host = '$_host.local';
    return (question.type == DnsType.ptr &&
            (q == type || q == '_services._dns-sd._udp')) ||
        (question.type == DnsType.srv && q == instance) ||
        (question.type == DnsType.txt && q == instance) ||
        (question.type == DnsType.a && q == host);
  }

  List<int> _buildResponse({
    required List<({String name, int type})> questions,
    bool goodbye = false,
  }) {
    final MdnsService? service = _service;
    final _DnsWriter writer = _DnsWriter()
      ..header(questionCount: questions.length);

    // Echo the questions so that caches match them.
    for (final ({String name, int type}) question in questions) {
      writer.bytes.addAll(DnsWire.encodeName(question.name));
      writer.bytes
        ..add((question.type >> 8) & 0xFF)
        ..add(question.type & 0xFF)
        ..add(0)
        ..add(1);
    }

    if (service == null) {
      writer.patchAnswerCount();
      return writer.bytes;
    }

    final int effectiveTtl = goodbye ? 0 : ttl;
    final String type = _serviceType;
    final String instance = '${service.instanceName}.$type';
    final String host = '$_host.local';

    // PTR: service type -> instance.
    writer.answer(
      name: type,
      type: DnsType.ptr,
      ttl: effectiveTtl,
      rdata: DnsWire.encodeName(instance),
    );

    // SRV: instance -> host + port.
    final List<int> srv = <int>[
      0, 0, // priority
      0, 0, // weight
      (service.port >> 8) & 0xFF,
      service.port & 0xFF,
      ...DnsWire.encodeName(host),
    ];
    writer.answer(
        name: instance, type: DnsType.srv, ttl: effectiveTtl, rdata: srv);

    // TXT: key=value pairs.
    final List<int> txt = <int>[];
    service.txt.forEach((String key, String value) {
      final List<int> entry = utf8.encode('$key=$value');
      txt.add(entry.length);
      txt.addAll(entry);
    });
    if (txt.isEmpty) txt.add(0);
    writer.answer(
        name: instance, type: DnsType.txt, ttl: effectiveTtl, rdata: txt);

    // A: host -> IPv4 addresses.
    for (final String address in _resolved) {
      final List<int> parts = address.split('.').map(int.parse).toList();
      if (parts.length != 4) continue;
      writer.answer(
        name: host,
        type: DnsType.a,
        ttl: effectiveTtl,
        rdata: <int>[...parts],
      );
    }

    writer.patchAnswerCount();
    return writer.bytes;
  }

  void _send(List<int> packet) {
    try {
      _multicast(packet);
    } catch (_) {
      // A closed socket during unregister is expected.
    }
  }

  static String _sanitise(String name) {
    final String cleaned = name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9-]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return cleaned.isEmpty ? 'openzclick' : cleaned;
  }

  /// Why the responder may not hear queries: the last join error, or null.
  ///
  /// The join is best effort, so a failure is kept here for diagnostics
  /// rather than thrown.
  Object? lastJoinError;

  /// Joins the mDNS group on every interface that carries an announced
  /// address.
  ///
  /// With no interface named, the system picks one. On Windows with a VPN
  /// adapter (Tailscale takes metric 5, Wi-Fi 50) it picked the tunnel, and
  /// a tablet on the same Wi-Fi never saw the announcement.
  Future<void> _join(RawDatagramSocket socket) async {
    final InternetAddress group = InternetAddress(mdnsMulticastAddress);
    bool joined = false;
    lastJoinError = null;
    try {
      final List<NetworkInterface> interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
      );
      for (final NetworkInterface interface in interfaces) {
        if (!interface.addresses.any(
          (InternetAddress a) => _resolved.contains(a.address),
        )) {
          continue;
        }
        try {
          socket.joinMulticast(group, interface);
          joined = true;
        } catch (e) {
          // One interface refusing the group must not stop the others.
          lastJoinError = e;
        }
      }
    } catch (e) {
      // Listing interfaces is not allowed everywhere; the default join follows.
      lastJoinError = e;
    }
    if (!joined) {
      try {
        socket.joinMulticast(group);
      } catch (e) {
        lastJoinError = e;
      }
    }
  }

  /// Sends [packet] to the mDNS group once from each announced address.
  ///
  /// The outgoing interface is set per packet (`IP_MULTICAST_IF`), so a
  /// machine with Wi-Fi and a virtual adapter (Hyper-V, WSL, Docker) reaches
  /// both networks instead of whichever one the system picks.
  void _multicast(List<int> packet) {
    final RawDatagramSocket? socket = _socket;
    if (socket == null) return;
    final InternetAddress group = InternetAddress(mdnsMulticastAddress);
    final List<String> from =
        _resolved.where((String a) => a != '127.0.0.1').toList();
    if (from.isEmpty) {
      socket.send(packet, group, mdnsPort);
      return;
    }
    for (final String address in from) {
      try {
        socket.setRawOption(
          RawSocketOption(
            RawSocketOption.levelIPv4,
            RawSocketOption.IPv4MulticastInterface,
            Uint8List.fromList(InternetAddress(address).rawAddress),
          ),
        );
      } catch (_) {
        // Without it the system default interface sends, as before.
      }
      socket.send(packet, group, mdnsPort);
    }
  }

  /// The addresses worth announcing, home-network ones first.
  ///
  /// A Tailscale address (100.64.0.0/10) or a link-local one (169.254/16) is
  /// never announced, whatever its interface is called. On Android the
  /// tunnel's interface name does not match the excluded prefixes, so its
  /// 100.x address went out first and the training app on another device
  /// tried it and never connected. The ranges are the ones the app already
  /// hides from the address it shows (`app/lib/net/local_address.dart`).
  static List<String> advertisableAddresses(List<String> addresses) {
    final List<String> private = <String>[];
    final List<String> other = <String>[];
    for (final String address in addresses) {
      final List<int>? o = _octets(address);
      if (o == null) continue;
      if (o[0] == 127) continue;
      if (o[0] == 169 && o[1] == 254) continue;
      if (o[0] == 100 && o[1] >= 64 && o[1] <= 127) continue;
      final bool isPrivate = o[0] == 10 ||
          (o[0] == 172 && o[1] >= 16 && o[1] <= 31) ||
          (o[0] == 192 && o[1] == 168);
      (isPrivate ? private : other).add(address);
    }
    return <String>[...private, ...other];
  }

  static List<int>? _octets(String address) {
    final List<String> parts = address.split('.');
    if (parts.length != 4) return null;
    final List<int> out = <int>[];
    for (final String part in parts) {
      final int? value = int.tryParse(part);
      if (value == null || value < 0 || value > 255) return null;
      out.add(value);
    }
    return out;
  }

  /// Every non-loopback IPv4 address of the machine.
  static Future<List<String>> _resolveAddresses() async {
    try {
      final List<NetworkInterface> interfaces =
          await NetworkInterface.list(type: InternetAddressType.IPv4);
      // Container bridges and tunnel interfaces are skipped: announcing them
      // only slows down the client's connection attempts.
      const List<String> excluded = <String>[
        'docker',
        'br-',
        'veth',
        'virbr',
        'lxc',
        'waydroid',
        'tun',
        'tap',
        'tailscale',
      ];
      final List<String> found = advertisableAddresses(<String>[
        for (final NetworkInterface interface in interfaces)
          if (!excluded.any(interface.name.toLowerCase().startsWith))
            for (final InternetAddress address in interface.addresses)
              if (!address.isLoopback) address.address,
      ]);
      return found.isEmpty ? <String>['127.0.0.1'] : found;
    } catch (_) {
      return <String>['127.0.0.1'];
    }
  }
}
