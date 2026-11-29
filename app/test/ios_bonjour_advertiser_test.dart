import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openzclick/net/ios_bonjour_advertiser.dart';
import 'package:openzclick_transports/openzclick_transports.dart';

/// The iOS announcement: what reaches the system publisher, and what does not.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const MethodChannel channel = MethodChannel(iosBonjourChannelName);
  final List<MethodCall> calls = <MethodCall>[];

  setUp(() {
    calls.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
          calls.add(call);
          return true;
        });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  MdnsService service() => MdnsService(
    instanceName: 'openzclick',
    serviceType: '_openbikecontrol._tcp',
    port: 47123,
    txt: MdnsTxt.build(name: 'openzclick'),
  );

  test(
    'publishing carries the name, the port and the specification TXT',
    () async {
      final IosBonjourAdvertiser advertiser = IosBonjourAdvertiser();
      await advertiser.register(service());

      expect(advertiser.isAdvertising, isTrue);
      final MethodCall call = calls.single;
      expect(call.method, 'register');
      final Map<Object?, Object?> arguments =
          call.arguments as Map<Object?, Object?>;
      expect(arguments['name'], 'openzclick');
      expect(arguments['type'], '_openbikecontrol._tcp');
      expect(arguments['port'], 47123);
      final Map<Object?, Object?> txt =
          arguments['txt']! as Map<Object?, Object?>;
      expect(txt['version'], '1');
      expect(txt['service-uuids'], 'd273f680-d548-419d-b9d1-fa0472345229');
    },
  );

  test('a refused publication is an error, not a silent success', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async => false);

    final IosBonjourAdvertiser advertiser = IosBonjourAdvertiser();
    await expectLater(
      advertiser.register(service()),
      throwsA(isA<StateError>()),
    );
    expect(advertiser.isAdvertising, isFalse);
  });

  test('unregistering removes the announcement', () async {
    final IosBonjourAdvertiser advertiser = IosBonjourAdvertiser();
    await advertiser.register(service());
    await advertiser.unregister();

    expect(advertiser.isAdvertising, isFalse);
    expect(calls.last.method, 'unregister');
  });

  test('an invalid TXT record never reaches the platform', () async {
    final IosBonjourAdvertiser advertiser = IosBonjourAdvertiser();
    await expectLater(
      advertiser.register(
        MdnsService(
          instanceName: 'openzclick',
          serviceType: '_openbikecontrol._tcp',
          port: 47123,
          txt: <String, String>{'name': 'électrique'},
        ),
      ),
      throwsA(isA<ArgumentError>()),
    );
    expect(calls, isEmpty);
  });
}
