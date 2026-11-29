import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' hide Action;
import 'package:flutter_test/flutter_test.dart';
import 'package:openzclick/state/app_state.dart';
import 'package:openzclick/ui/screens/network_screen.dart';

import 'fake_publisher.dart';

/// What the bridge screen says on a platform whose chain nobody has measured.
///
/// iOS can listen and announce itself, and it is still not supported: the screen
/// keeps the switch and says the truth in the same breath, otherwise a rider
/// reads "bridge running" as a promise.
void main() {
  /// Runs [body] with the host pretending to be [platform].
  ///
  /// The override has to be cleared before the test ends: the framework checks
  /// its debug variables on the way out, and a tear-down runs too late for that.
  Future<void> onPlatform(
    TargetPlatform platform,
    Future<void> Function() body,
  ) async {
    debugDefaultTargetPlatformOverride = platform;
    try {
      await body();
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  }

  Future<void> pumpNetwork(WidgetTester tester) async {
    final AppState state = AppState(publisher: FakePublisher());
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: TargetScreen(state: state)),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('an iPhone is told the platform is not supported', (
    WidgetTester tester,
  ) async {
    await onPlatform(TargetPlatform.iOS, () async {
      await pumpNetwork(tester);

      expect(find.text('This platform is not supported yet'), findsOneWidget);
      expect(find.text('Publish on the network'), findsOneWidget);
    });
  });

  testWidgets('a supported platform reads nothing about it', (
    WidgetTester tester,
  ) async {
    await onPlatform(TargetPlatform.windows, () async {
      await pumpNetwork(tester);

      expect(find.text('This platform is not supported yet'), findsNothing);
      expect(find.text('Publish on the network'), findsOneWidget);
    });
  });
}
