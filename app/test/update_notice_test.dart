import 'package:flutter/material.dart' hide Action;
import 'package:flutter_test/flutter_test.dart';
import 'package:openzclick/platform/update_check.dart';
import 'package:openzclick/state/app_state.dart';
import 'package:openzclick/ui/screens/advanced_screen.dart';
import 'package:openzclick/ui/shell.dart';

import 'fake_publisher.dart';
import 'fake_update.dart';

/// What the interface shows when a newer release is published, and what it shows
/// when the check learned nothing.
///
/// The rule is the same in both directions: one discreet line and one word of
/// action when there is something to do, total silence when there is not.
void main() {
  final DateTime now = DateTime.utc(2026, 11, 29, 21);

  AppState stateWith(FakeSource source, {FakeCache? cache}) => AppState(
    publisher: FakePublisher(),
    updates: UpdateChecker(
      installed: installedVersion(),
      source: source,
      cache: cache ?? FakeCache(),
      clock: () => now,
    ),
  );

  Future<AppState> pumpSimple(WidgetTester tester, AppState state) async {
    state.completeOnboarding();
    addTearDown(state.dispose);
    await tester.pumpWidget(MaterialApp(home: HomeShell(state: state)));
    await tester.pumpAndSettle();
    return state;
  }

  testWidgets('a newer release is one line and one word on the simple screen', (
    WidgetTester tester,
  ) async {
    final AppState state = stateWith(FakeSource('version: openzclick 0.3.5\n'));
    await state.checkForUpdates();
    await pumpSimple(tester, state);

    expect(find.text('openzclick 0.3.5 is out'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Update'), findsOneWidget);
  });

  testWidgets('the same version shows nothing at all', (
    WidgetTester tester,
  ) async {
    final AppState state = stateWith(FakeSource('version: openzclick 0.3.4\n'));
    await state.checkForUpdates();
    await pumpSimple(tester, state);

    expect(find.textContaining('is out'), findsNothing);
    expect(find.widgetWithText(TextButton, 'Update'), findsNothing);
  });

  testWidgets('a failed check shows no error, only the usual screen', (
    WidgetTester tester,
  ) async {
    final AppState state = stateWith(FakeSource(null));
    await state.checkForUpdates();
    await pumpSimple(tester, state);

    expect(find.textContaining('is out'), findsNothing);
    expect(find.textContaining('update'), findsNothing);
  });

  testWidgets('a rider on a test build is not told about an older release', (
    WidgetTester tester,
  ) async {
    final FakeSource source = FakeSource('version: openzclick 0.3.3\n');
    final AppState state = stateWith(source);
    await state.checkForUpdates();
    await pumpSimple(tester, state);

    expect(find.textContaining('is out'), findsNothing);
  });

  testWidgets('the advanced card forces a check with one press', (
    WidgetTester tester,
  ) async {
    // A tall window: the card lives at the bottom of the advanced list, and the
    // test is about the press, not about scrolling.
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final FakeSource source = FakeSource('version: openzclick 0.3.5\n');
    final AppState state = stateWith(source);
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AdvancedScreen(state: state)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Check now'), findsOneWidget);
    await tester.tap(find.text('Check now'));
    await tester.pumpAndSettle();

    expect(source.calls, 1);
    expect(
      find.textContaining('openzclick 0.3.5 is published'),
      findsOneWidget,
    );
    expect(find.text('Open the download page'), findsOneWidget);
  });

  testWidgets('the advanced card keeps quiet about a failed check', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final AppState state = stateWith(FakeSource(null));
    addTearDown(state.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: AdvancedScreen(state: state)),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Check now'));
    await tester.pumpAndSettle();

    expect(
      find.text('Not checked yet, and nothing is shown when the check fails'),
      findsOneWidget,
    );
  });
}
