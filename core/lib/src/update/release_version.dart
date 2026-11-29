/// Version numbers of a release, and the comparison a rider's build needs.
///
/// Two strings have to be ordered: the one this build carries
/// (`0.3.4+7` in `app/lib/platform/version.dart`) and the one the download page
/// publishes (`version: openzclick 0.3.4`). String ordering is wrong on the
/// numbers that matter first (`0.3.10` sorts before `0.3.9`), and a test build
/// carries a `+build` that a published line may omit, so both are parsed into
/// integers here and compared field by field.
library;

/// A release version: `major.minor.patch`, optionally with a build number.
class ReleaseVersion implements Comparable<ReleaseVersion> {
  /// Builds a version from its parts.
  const ReleaseVersion({
    required this.major,
    required this.minor,
    required this.patch,
    this.build,
  });

  /// Major number.
  final int major;

  /// Minor number.
  final int minor;

  /// Patch number.
  final int patch;

  /// Build number after the `+`, `null` when the source omits it.
  final int? build;

  static final RegExp _pattern = RegExp(
    r'^(\d{1,6})\.(\d{1,6})\.(\d{1,6})(?:\+(\d{1,6}))?$',
  );

  /// Parses `0.3.4` or `0.3.4+7`, `null` when the text is not a version.
  static ReleaseVersion? parse(String text) {
    final RegExpMatch? match = _pattern.firstMatch(text.trim());
    if (match == null) return null;
    return ReleaseVersion(
      major: int.parse(match.group(1)!),
      minor: int.parse(match.group(2)!),
      patch: int.parse(match.group(3)!),
      build: match.group(4) == null ? null : int.parse(match.group(4)!),
    );
  }

  /// Orders two versions by number, never by text.
  ///
  /// A source without a build number describes a release, not a build: it is
  /// compared as build `0`, so `0.3.4+7` is newer than `0.3.4` and a rider on a
  /// test build is never told to downgrade.
  @override
  int compareTo(ReleaseVersion other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    return (build ?? 0).compareTo(other.build ?? 0);
  }

  /// True when this version is strictly newer than [other].
  bool isNewerThan(ReleaseVersion other) => compareTo(other) > 0;

  /// True when both describe the same release, build included.
  bool sameAs(ReleaseVersion other) => compareTo(other) == 0;

  @override
  String toString() =>
      build == null ? '$major.$minor.$patch' : '$major.$minor.$patch+$build';

  @override
  bool operator ==(Object other) =>
      other is ReleaseVersion && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch, build ?? 0);
}
