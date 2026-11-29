import 'package:flutter/material.dart' hide Action;
import 'package:flutter_test/flutter_test.dart';
import 'package:openzclick_core/openzclick_core.dart';

import 'package:openzclick/state/app_state.dart';
import 'package:openzclick/ui/shell.dart';

import 'fake_publisher.dart';

/// The one sentence a rider reads when the game looked before the bridge.
///
/// The rule: no jargon, one sentence and one way out. The card must be absent
/// when nothing was measured, so that a working setup is never told about it.
void main() {
  Future<FakePublisher> pumpSimple(
    WidgetTester tester, {
    required LateDiscovery discovery,
    required bool running,
  }) async {
    final FakePublisher publisher = FakePublisher()..discovery = discovery;
    final AppState state = AppState(publisher: publisher);
    state.completeOnboarding();
    addTearDown(state.dispose);
    await tester.pumpWidget(MaterialApp(home: HomeShell(state: state)));
    await tester.pumpAndSettle();
    if (running) {
      await publisher.start();
      await tester.pumpAndSettle();
    }
    return publisher;
  }

  testWidgets('an early browse is said in plain words', (
    WidgetTester tester,
  ) async {
    await pumpSimple(
      tester,
      discovery: LateDiscovery.askedTooEarly,
      running: false,
    );

    expect(
      find.text('MyWhoosh was started before the bridge.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'It looks for the bridge once, when it starts. Quit MyWhoosh, then '
        'open it again.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('nothing is said when no browse was measured', (
    WidgetTester tester,
  ) async {
    await pumpSimple(
      tester,
      discovery: LateDiscovery.noEvidence,
      running: false,
    );

    expect(find.text('MyWhoosh was started before the bridge.'), findsNothing);
  });

  testWidgets('nothing is said once the game can see the bridge', (
    WidgetTester tester,
  ) async {
    await pumpSimple(
      tester,
      discovery: LateDiscovery.sawBridge,
      running: false,
    );

    expect(find.text('MyWhoosh was started before the bridge.'), findsNothing);
  });
}
