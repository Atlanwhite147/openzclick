/// The file the download page publishes, read as an update signal.
///
/// `https://openzclick.147.ovh/downloads/version.txt` is a static text file kept
/// in step by an hourly timer on the site:
///
/// ```
/// version: openzclick 0.3.4
/// tag: latest
/// synced: 2026-11-29 21:02 UTC
/// sha256 openzclick-setup.exe: ...
/// ```
///
/// Only the `version` line is read. Anything unreadable makes the whole file
/// unusable, and an unusable file means silence: a check that fails must never
/// become a message to the rider.
library;

import 'release_version.dart';

/// What the published file says about the current release.
class UpdateFeed {
  /// Builds a feed.
  const UpdateFeed({required this.version, this.tag, this.synced});

  /// Latest published version.
  final ReleaseVersion version;

  /// Release tag, `latest` on the openzclick page.
  final String? tag;

  /// Moment the file was written, as the site spells it.
  final String? synced;

  /// Parses the published file, `null` when it carries no usable version.
  ///
  /// The `version` line is `version: openzclick 0.3.4`: the product name is
  /// optional and ignored, only the number counts.
  static UpdateFeed? parse(String text) {
    ReleaseVersion? version;
    String? tag;
    String? synced;
    for (final String rawLine in text.split('\n')) {
      final int colon = rawLine.indexOf(':');
      if (colon <= 0) continue;
      final String key = rawLine.substring(0, colon).trim().toLowerCase();
      final String value = rawLine.substring(colon + 1).trim();
      switch (key) {
        case 'version':
          version = ReleaseVersion.parse(_lastToken(value));
        case 'tag':
          tag = value.isEmpty ? null : value;
        case 'synced':
          synced = value.isEmpty ? null : value;
      }
    }
    if (version == null) return null;
    return UpdateFeed(version: version, tag: tag, synced: synced);
  }

  /// `openzclick 0.3.4` gives `0.3.4`; a bare `0.3.4` is left as it is.
  static String _lastToken(String value) {
    final List<String> parts =
        value.split(RegExp(r'\s+')).where((String s) => s.isNotEmpty).toList();
    return parts.isEmpty ? '' : parts.last;
  }
}
