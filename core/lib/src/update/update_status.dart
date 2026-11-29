/// What a check concluded, and when it is worth asking again.
///
/// Three answers, and one of them is silence: an update check has no error state
/// on screen. Unknown means the file could not be read or said nothing usable,
/// and the interface then shows nothing at all.
library;

import 'release_version.dart';
import 'update_feed.dart';

/// Conclusion of an update check.
enum UpdateStatus {
  /// Nothing usable was read: say nothing.
  unknown,

  /// The published release is the one running, or older.
  upToDate,

  /// A newer release is published.
  available,
}

/// What the interface may say about updates.
class UpdateDecision {
  /// Builds a decision.
  const UpdateDecision({
    required this.status,
    required this.installed,
    this.latest,
  });

  /// A check that learned nothing.
  const UpdateDecision.unknown({required this.installed})
      : status = UpdateStatus.unknown,
        latest = null;

  /// Conclusion.
  final UpdateStatus status;

  /// Version of the running build.
  final ReleaseVersion installed;

  /// Version the download page publishes, `null` when unknown.
  final ReleaseVersion? latest;

  /// True when the rider should be offered the download.
  bool get isAvailable => status == UpdateStatus.available;

  @override
  String toString() => 'UpdateDecision($status, installed: $installed, '
      'latest: $latest)';
}

/// Compares the running build against a published feed.
///
/// A rider on a build newer than the published one (a test build, a build from a
/// branch) is told nothing: there is no downgrade to offer, and a message about
/// an older release would only worry them.
UpdateDecision decideUpdate({
  required ReleaseVersion installed,
  required UpdateFeed? feed,
}) {
  if (feed == null) return UpdateDecision.unknown(installed: installed);
  return UpdateDecision(
    status: feed.version.isNewerThan(installed)
        ? UpdateStatus.available
        : UpdateStatus.upToDate,
    installed: installed,
    latest: feed.version,
  );
}

/// How often the download page is read.
class UpdateCheckPolicy {
  /// Builds a policy.
  const UpdateCheckPolicy({this.maxAge = const Duration(hours: 24)});

  /// Minimum delay between two checks, 24 hours by default.
  final Duration maxAge;

  /// True when a result stored at [checkedAt] is still worth using at [now].
  ///
  /// A clock that went backwards (a machine whose date was fixed, a timezone
  /// change) gives a negative difference: it is treated as stale, so the check
  /// runs again instead of trusting a date in the future.
  bool isFresh(DateTime checkedAt, DateTime now) {
    final Duration age = now.difference(checkedAt);
    return !age.isNegative && age < maxAge;
  }
}
