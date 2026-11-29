import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:openzclick/net/macos_injection.dart';
import 'package:openzclick/platform/menu_bar.dart';

/// The two macOS wires: `CGEvent` injection, and the menu bar item.
///
/// Neither can be exercised on the machine that builds them, so what is checked
/// here is the contract with the runner: the payload, the error path, and the one
/// command coming back.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('MacosInjection', () {
    const MethodChannel channel = MethodChannel(MacosInjection.channelName);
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

    test('a key press carries the key name', () async {
      final MacosInjection injector = MacosInjection();
      await injector.pressKey('k');

      expect(calls.single.method, 'key');
      expect((calls.single.arguments as Map<Object?, Object?>)['name'], 'k');
    });

    test('a tap carries the fraction of the screen', () async {
      final MacosInjection injector = MacosInjection();
      await injector.tapAt(0.25, 0.75);

      expect(calls.single.method, 'tap');
      final Map<Object?, Object?> arguments =
          calls.single.arguments as Map<Object?, Object?>;
      expect(arguments['x'], 0.25);
      expect(arguments['y'], 0.75);
    });

    test(
      'a missing Accessibility permission is an error, not a silent press',
      () async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              channel,
              (MethodCall call) async => throw PlatformException(
                code: 'not-trusted',
                message: 'openzclick needs the Accessibility permission',
              ),
            );

        final MacosInjection injector = MacosInjection();
        await expectLater(
          injector.pressKey('k'),
          throwsA(
            isA<StateError>().having(
              (StateError e) => e.message,
              'message',
              contains('Accessibility'),
            ),
          ),
        );
      },
    );
  });

  group('MacMenuBar', () {
    test('the state reaches the runner with the connection count', () async {
      final List<MethodCall> calls = <MethodCall>[];
      const MethodChannel channel = MethodChannel('test/menubar');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            calls.add(call);
            return true;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final MacMenuBar bar = MacMenuBar(channel: channel, supported: true);
      await bar.report(running: true, connected: false);
      await bar.report(
        running: true,
        connected: true,
        detail: '2 applications',
      );

      expect(calls.first.method, 'state');
      final Map<Object?, Object?> first =
          calls.first.arguments as Map<Object?, Object?>;
      expect(first['running'], isTrue);
      expect(first['connected'], isFalse);
      final Map<Object?, Object?> second =
          calls.last.arguments as Map<Object?, Object?>;
      expect(second['connected'], isTrue);
      expect(second['detail'], '2 applications');
    });

    test('the menu command toggles the bridge', () async {
      const MethodChannel channel = MethodChannel('test/menubar-toggle');
      final MacMenuBar bar = MacMenuBar(channel: channel, supported: true);
      int toggles = 0;
      bar.listen(() async => toggles++);

      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            'test/menubar-toggle',
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall('toggle'),
            ),
            (ByteData? _) {},
          );
      await Future<void>.delayed(Duration.zero);

      expect(toggles, 1);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    test('nothing is sent on a host without a menu bar', () async {
      const MethodChannel channel = MethodChannel('test/menubar-off');
      final List<MethodCall> calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (MethodCall call) async {
            calls.add(call);
            return true;
          });

      final MacMenuBar bar = MacMenuBar(channel: channel, supported: false);
      await bar.report(running: true, connected: true);
      expect(calls, isEmpty);

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });
  });
}
