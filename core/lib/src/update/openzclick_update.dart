/// Update check: a published version file, compared with the running build.
///
/// Pure Dart: the network and the disk live in the application. Everything here
/// is decided from strings, numbers and timestamps, so the whole feature is
/// testable without a socket or a clock.
library;

export 'release_version.dart';
export 'update_feed.dart';
export 'update_status.dart';
