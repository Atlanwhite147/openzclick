import 'package:openzclick_core/openzclick_core.dart';
import 'package:test/test.dart';

void main() {
  group('ReleaseVersion.parse', () {
    test('reads a plain release', () {
      final ReleaseVersion? version = ReleaseVersion.parse('0.3.4');
      expect(version, const ReleaseVersion(major: 0, minor: 3, patch: 4));
      expect(version!.build, isNull);
    });

    test('reads a build number', () {
      final ReleaseVersion version = ReleaseVersion.parse('0.3.4+7')!;
      expect(version.build, 7);
      expect(version.toString(), '0.3.4+7');
    });

    test('tolerates surrounding whitespace', () {
      expect(ReleaseVersion.parse('  0.3.4+7\n'), isNotNull);
    });

    test('refuses anything that is not a version', () {
      expect(ReleaseVersion.parse(''), isNull);
      expect(ReleaseVersion.parse('openzclick'), isNull);
      expect(ReleaseVersion.parse('0.3'), isNull);
      expect(ReleaseVersion.parse('0.3.4.1'), isNull);
      expect(ReleaseVersion.parse('v0.3.4'), isNull);
      expect(ReleaseVersion.parse('0.3.4-beta'), isNull);
    });
  });

  group('ReleaseVersion order', () {
    test('0.3.10 is newer than 0.3.9', () {
      expect(
        ReleaseVersion.parse('0.3.10')!
            .isNewerThan(ReleaseVersion.parse('0.3.9')!),
        isTrue,
      );
    });

    test('numbers compare by value, not by text', () {
      expect(
        ReleaseVersion.parse('0.10.0')!
            .isNewerThan(ReleaseVersion.parse('0.9.9')!),
        isTrue,
        reason: '"0.10.0" sorts before "0.9.9" as text',
      );
    });

    test('a build number breaks a tie between identical releases', () {
      expect(
        ReleaseVersion.parse('0.3.4+8')!
            .isNewerThan(ReleaseVersion.parse('0.3.4+7')!),
        isTrue,
      );
      expect(
        ReleaseVersion.parse('0.3.4+7')!
            .isNewerThan(ReleaseVersion.parse('0.3.4')!),
        isTrue,
        reason: 'a release without a build describes build 0',
      );
      expect(
        ReleaseVersion.parse('0.3.4')!
            .isNewerThan(ReleaseVersion.parse('0.3.4+7')!),
        isFalse,
      );
    });

    test('equal versions are equal', () {
      expect(
        ReleaseVersion.parse('0.3.4+7'),
        ReleaseVersion.parse('0.3.4+7'),
      );
      expect(
        ReleaseVersion.parse('0.3.4')!
            .compareTo(ReleaseVersion.parse('0.3.4')!),
        0,
      );
    });
  });

  group('UpdateFeed.parse', () {
    const String published = 'version: openzclick 0.3.4\n'
        'tag: latest\n'
        'synced: 2026-11-29 21:02 UTC\n'
        'sha256 openzclick-setup.exe: abcdef\n';

    test('reads the version line and ignores the rest', () {
      final UpdateFeed feed = UpdateFeed.parse(published)!;
      expect(feed.version, ReleaseVersion.parse('0.3.4'));
      expect(feed.tag, 'latest');
      expect(feed.synced, '2026-11-29 21:02 UTC');
    });

    test('accepts a bare number and a build number', () {
      expect(
        UpdateFeed.parse('version: 0.3.5')!.version,
        ReleaseVersion.parse('0.3.5'),
      );
      expect(
        UpdateFeed.parse('version: openzclick 0.3.5+2')!.version,
        ReleaseVersion.parse('0.3.5+2'),
      );
    });

    test('tolerates CRLF and extra spacing', () {
      expect(
        UpdateFeed.parse('version:   openzclick   0.3.5\r\n')!.version,
        ReleaseVersion.parse('0.3.5'),
      );
    });

    test('an unusable file carries no feed, never a guess', () {
      expect(UpdateFeed.parse(''), isNull);
      expect(UpdateFeed.parse('<html>404</html>'), isNull);
      expect(UpdateFeed.parse('tag: latest\n'), isNull);
      expect(UpdateFeed.parse('version: openzclick latest\n'), isNull);
      expect(UpdateFeed.parse('version:\n'), isNull);
    });
  });

  group('decideUpdate', () {
    final ReleaseVersion installed = ReleaseVersion.parse('0.3.4+7')!;

    UpdateDecision decide(String? published) => decideUpdate(
          installed: installed,
          feed: published == null ? null : UpdateFeed.parse(published),
        );

    test('the same version offers nothing', () {
      final UpdateDecision decision = decide('version: openzclick 0.3.4');
      expect(decision.status, UpdateStatus.upToDate);
      expect(decision.isAvailable, isFalse);
    });

    test('a newer version is offered', () {
      final UpdateDecision decision = decide('version: openzclick 0.3.5');
      expect(decision.status, UpdateStatus.available);
      expect(decision.latest, ReleaseVersion.parse('0.3.5'));
    });

    test('a newer build of the same version is offered', () {
      expect(
        decide('version: openzclick 0.3.4+9').status,
        UpdateStatus.available,
      );
    });

    test('an older published version is silent: a test build is not downgraded',
        () {
      final UpdateDecision decision = decideUpdate(
        installed: ReleaseVersion.parse('0.3.5+9')!,
        feed: UpdateFeed.parse('version: openzclick 0.3.4'),
      );
      expect(decision.status, UpdateStatus.upToDate);
      expect(decision.isAvailable, isFalse);
    });

    test('an unreadable file leaves the check unknown', () {
      expect(decide(null).status, UpdateStatus.unknown);
      expect(decide('<html>').status, UpdateStatus.unknown);
      expect(decide(null).isAvailable, isFalse);
    });
  });

  group('UpdateCheckPolicy', () {
    final DateTime checked = DateTime.utc(2026, 11, 29, 21);

    test('a result younger than a day is reused', () {
      const UpdateCheckPolicy policy = UpdateCheckPolicy();
      expect(policy.isFresh(checked, checked.add(const Duration(hours: 23))),
          isTrue);
    });

    test('a result older than a day is not', () {
      const UpdateCheckPolicy policy = UpdateCheckPolicy();
      expect(policy.isFresh(checked, checked.add(const Duration(hours: 25))),
          isFalse);
    });

    test('a clock that went backwards is stale, not fresh forever', () {
      const UpdateCheckPolicy policy = UpdateCheckPolicy();
      expect(
        policy.isFresh(checked, checked.subtract(const Duration(days: 2))),
        isFalse,
      );
    });

    test('the age is configurable, which is what tests need', () {
      const UpdateCheckPolicy policy = UpdateCheckPolicy(maxAge: Duration.zero);
      expect(policy.isFresh(checked, checked), isFalse);
    });
  });
}
