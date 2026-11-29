import 'package:flutter_test/flutter_test.dart';
import 'package:openzclick/platform/update_check.dart';
import 'package:openzclick_core/openzclick_core.dart';

import 'fake_update.dart';

/// The update check, with the network, the disk and the clock replaced.
///
/// The rules that matter: read the page once a day, say nothing when anything
/// fails, never offer a downgrade to a rider on a test build, and never touch
/// the stored result on a failure.
void main() {
  final ReleaseVersion installed = ReleaseVersion.parse('0.3.4+7')!;
  final DateTime now = DateTime.utc(2026, 11, 29, 21);

  UpdateChecker checker({
    required FakeSource source,
    FakeCache? cache,
    DateTime? clock,
    UpdateCheckPolicy policy = const UpdateCheckPolicy(),
  }) => UpdateChecker(
    installed: installed,
    source: source,
    cache: cache ?? FakeCache(),
    clock: () => clock ?? now,
    feedUrl: Uri.parse('https://example.test/version.txt'),
    policy: policy,
  );

  test('the published version is fetched from the static file', () async {
    final FakeSource source = FakeSource('version: openzclick 0.3.5\n');
    final UpdateChecker check = checker(source: source);

    final UpdateDecision decision = await check.check();

    expect(decision.status, UpdateStatus.available);
    expect(decision.latest, ReleaseVersion.parse('0.3.5'));
    expect(check.isAvailable, isTrue);
    expect(source.lastUrl, Uri.parse('https://example.test/version.txt'));
  });

  test('the same version offers nothing and is not an error', () async {
    final FakeSource source = FakeSource('version: openzclick 0.3.4\n');
    final UpdateChecker check = checker(source: source);

    final UpdateDecision decision = await check.check();

    expect(decision.status, UpdateStatus.upToDate);
    expect(check.isAvailable, isFalse);
  });

  test('an older published release never offers a downgrade', () async {
    final FakeSource source = FakeSource('version: openzclick 0.3.3\n');
    final UpdateChecker check = UpdateChecker(
      installed: ReleaseVersion.parse('0.3.5+9')!,
      source: source,
      cache: FakeCache(),
      clock: () => now,
    );

    final UpdateDecision decision = await check.check();

    expect(decision.status, UpdateStatus.upToDate);
    expect(check.isAvailable, isFalse);
  });

  test('0.3.10 is read as newer than 0.3.9', () async {
    final FakeSource source = FakeSource('version: openzclick 0.3.10\n');
    final UpdateChecker check = UpdateChecker(
      installed: ReleaseVersion.parse('0.3.9+1')!,
      source: source,
      cache: FakeCache(),
      clock: () => now,
    );

    expect((await check.check()).status, UpdateStatus.available);
  });

  test(
    'a malformed file leaves the check unknown and stores nothing',
    () async {
      final FakeCache cache = FakeCache();
      final FakeSource source = FakeSource('<html>Not found</html>');
      final UpdateChecker check = checker(source: source, cache: cache);

      final UpdateDecision decision = await check.check();

      expect(decision.status, UpdateStatus.unknown);
      expect(check.isAvailable, isFalse);
      expect(check.lastCheck, isNull);
      expect(cache.writes, 0, reason: 'a failure must be retried next launch');
    },
  );

  test(
    'a network failure is silence, and the next launch tries again',
    () async {
      final FakeCache cache = FakeCache();
      final FakeSource source = FakeSource(null);
      final UpdateChecker check = checker(source: source, cache: cache);

      final UpdateDecision decision = await check.check();

      expect(decision.status, UpdateStatus.unknown);
      expect(cache.writes, 0);
      expect(cache.entry.isEmpty, isTrue);
    },
  );

  test('a successful result is stored with its date', () async {
    final FakeCache cache = FakeCache();
    final FakeSource source = FakeSource('version: openzclick 0.3.5\n');
    final UpdateChecker check = checker(source: source, cache: cache);

    await check.check();

    expect(cache.writes, 1);
    expect(cache.entry.checkedAt, now);
    expect(cache.entry.published, ReleaseVersion.parse('0.3.5'));
  });

  test('inside 24 hours the page is not read again', () async {
    final FakeCache cache = FakeCache();
    final FakeSource source = FakeSource('version: openzclick 0.3.5\n');
    final UpdateChecker first = checker(source: source, cache: cache);
    await first.check();
    expect(source.calls, 1);

    final UpdateChecker second = checker(
      source: source,
      cache: cache,
      clock: now.add(const Duration(hours: 23)),
    );
    final UpdateDecision decision = await second.check();

    expect(source.calls, 1, reason: 'the cached result is still fresh');
    expect(decision.status, UpdateStatus.available);
    expect(second.lastCheck, now);
  });

  test('after 24 hours the page is read again', () async {
    final FakeCache cache = FakeCache();
    final FakeSource source = FakeSource('version: openzclick 0.3.5\n');
    await checker(source: source, cache: cache).check();

    final UpdateChecker later = checker(
      source: source,
      cache: cache,
      clock: now.add(const Duration(hours: 25)),
    );
    await later.check();

    expect(source.calls, 2);
  });

  test('check now ignores the stored date', () async {
    final FakeCache cache = FakeCache();
    final FakeSource source = FakeSource('version: openzclick 0.3.5\n');
    await checker(source: source, cache: cache).check();
    expect(source.calls, 1);

    await checker(source: source, cache: cache).check(force: true);

    expect(source.calls, 2);
  });

  test('two checks at once share one request', () async {
    final FakeSource source = FakeSource('version: openzclick 0.3.5\n');
    final UpdateChecker check = checker(source: source);

    await Future.wait(<Future<UpdateDecision>>[check.check(), check.check()]);

    expect(source.calls, 1);
  });

  test(
    'a failed check after a good one keeps the conclusion on screen',
    () async {
      final FakeCache cache = FakeCache();
      final FakeSource source = FakeSource('version: openzclick 0.3.5\n');
      final UpdateChecker check = checker(source: source, cache: cache);
      await check.check();

      source.body = null;
      await check.check(force: true);

      expect(
        check.isAvailable,
        isTrue,
        reason: 'a network blip must not take the message away',
      );
    },
  );
}
