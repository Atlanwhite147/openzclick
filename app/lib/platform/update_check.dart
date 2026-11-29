/// The automatic update check.
///
/// The download page publishes one static file,
/// [`version.txt`](https://openzclick.147.ovh/downloads/version.txt), kept in step
/// by an hourly timer on the site. The application reads it once a day, in the
/// background, with a three second timeout, and compares it with the version it
/// runs. Nothing is sent: one anonymous GET of a file the site cannot tell apart
/// from any other request, no identifier, no version in a header, no ping.
///
/// Three rules hold the whole feature:
///
///  * **Never at the front of the start-up.** The check is fired after the first
///    frame; an application that cannot reach the network starts exactly as fast.
///  * **A failure is silence.** No error state, no message, and the stored result
///    is left untouched so the next launch tries again instead of waiting a day
///    for a network that was down.
///  * **Nothing is downloaded or installed.** The check produces one sentence and
///    a link; the rider decides.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:openzclick_core/openzclick_core.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'links.dart';

/// Reads one address, `null` on any failure.
abstract interface class UpdateSource {
  /// Fetches [url], `null` when it could not be read.
  Future<String?> read(Uri url);
}

/// Reads the published file over HTTPS, with a short timeout.
class HttpUpdateSource implements UpdateSource {
  /// Creates the source.
  HttpUpdateSource({this.timeout = const Duration(seconds: 3)});

  /// Maximum time for the connection, the response and the body.
  final Duration timeout;

  @override
  Future<String?> read(Uri url) async {
    final HttpClient client = HttpClient()..connectionTimeout = timeout;
    try {
      final HttpClientRequest request = await client
          .getUrl(url)
          .timeout(timeout);
      // Anonymous on purpose: a static file carries no user, and the site must
      // not learn anything from a check. No version, no identifier.
      request.headers.set(HttpHeaders.userAgentHeader, 'openzclick');
      final HttpClientResponse response = await request.close().timeout(
        timeout,
      );
      if (response.statusCode != HttpStatus.ok) return null;
      return await response.transform(utf8.decoder).join().timeout(timeout);
    } catch (_) {
      // Offline, DNS failure, TLS refused, body truncated: all the same here.
      return null;
    } finally {
      client.close(force: true);
    }
  }
}

/// What the last successful check left on disk.
class UpdateCacheEntry {
  /// Builds an entry.
  const UpdateCacheEntry({this.checkedAt, this.published});

  /// Moment the result was obtained.
  final DateTime? checkedAt;

  /// Version the page published then.
  final ReleaseVersion? published;

  /// True when there is nothing stored.
  bool get isEmpty => checkedAt == null || published == null;
}

/// Stores the last result between runs.
abstract interface class UpdateCache {
  /// Reads the stored entry, empty when there is none or it is unreadable.
  Future<UpdateCacheEntry> read();

  /// Replaces the stored entry.
  Future<void> write(UpdateCacheEntry entry);
}

/// Cache kept in the settings store, which the application already has.
class PreferencesUpdateCache implements UpdateCache {
  static const String _checkedAtKey = 'openzclick.update.checkedAt';
  static const String _publishedKey = 'openzclick.update.published';

  @override
  Future<UpdateCacheEntry> read() async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final String? at = prefs.getString(_checkedAtKey);
      final String? published = prefs.getString(_publishedKey);
      return UpdateCacheEntry(
        checkedAt: at == null ? null : DateTime.tryParse(at),
        published: published == null ? null : ReleaseVersion.parse(published),
      );
    } catch (_) {
      return const UpdateCacheEntry();
    }
  }

  @override
  Future<void> write(UpdateCacheEntry entry) async {
    try {
      final SharedPreferences prefs = await SharedPreferences.getInstance();
      final DateTime? at = entry.checkedAt;
      final ReleaseVersion? published = entry.published;
      if (at == null || published == null) return;
      await prefs.setString(_checkedAtKey, at.toUtc().toIso8601String());
      await prefs.setString(_publishedKey, published.toString());
    } catch (_) {
      // A cache that cannot be written costs one request, not a failure.
    }
  }
}

/// Compares the running build with the published one, at most once a day.
class UpdateChecker {
  /// Creates the checker.
  ///
  /// [installed] is the version of this build, [source] the network, [cache] the
  /// disk and [clock] the time: all three are injected so the whole feature is
  /// tested without a socket or a real date.
  UpdateChecker({
    required ReleaseVersion installed,
    UpdateSource? source,
    UpdateCache? cache,
    DateTime Function()? clock,
    Uri? feedUrl,
    this.policy = const UpdateCheckPolicy(),
  }) : _installed = installed,
       _source = source ?? HttpUpdateSource(),
       _cache = cache ?? PreferencesUpdateCache(),
       _clock = clock ?? DateTime.now,
       _feedUrl = feedUrl ?? Uri.parse(updateFeedUrl),
       _decision = UpdateDecision.unknown(installed: installed);

  final ReleaseVersion _installed;
  final UpdateSource _source;
  final UpdateCache _cache;
  final DateTime Function() _clock;
  final Uri _feedUrl;

  /// How long a stored result is trusted.
  final UpdateCheckPolicy policy;

  UpdateDecision _decision;
  DateTime? _lastCheck;
  Future<UpdateDecision>? _running;

  /// What the last check concluded, `unknown` until one succeeds.
  UpdateDecision get decision => _decision;

  /// The running build's version.
  ReleaseVersion get installed => _installed;

  /// When the current conclusion was obtained, `null` when none was.
  DateTime? get lastCheck => _lastCheck;

  /// True when a newer release is published.
  bool get isAvailable => _decision.isAvailable;

  /// Runs a check, unless one is already running.
  ///
  /// [force] ignores the stored result, which is what the Advanced screen's
  /// button does. A failed read changes nothing: the previous conclusion stays,
  /// and the cache keeps its date so the next launch retries.
  Future<UpdateDecision> check({bool force = false}) {
    final Future<UpdateDecision>? running = _running;
    if (running != null) return running;
    final Future<UpdateDecision> started = _check(force: force);
    _running = started;
    return started.whenComplete(() => _running = null);
  }

  Future<UpdateDecision> _check({required bool force}) async {
    final DateTime now = _clock();
    if (!force) {
      final UpdateCacheEntry cached = await _cache.read();
      final DateTime? checkedAt = cached.checkedAt;
      final ReleaseVersion? published = cached.published;
      if (checkedAt != null &&
          published != null &&
          policy.isFresh(checkedAt, now)) {
        _decision = decideUpdate(
          installed: _installed,
          feed: UpdateFeed(version: published),
        );
        _lastCheck = checkedAt;
        return _decision;
      }
    }

    final String? body = await _source.read(_feedUrl);
    final UpdateFeed? feed = body == null ? null : UpdateFeed.parse(body);
    if (feed == null) return _decision;

    _decision = decideUpdate(installed: _installed, feed: feed);
    _lastCheck = now;
    await _cache.write(
      UpdateCacheEntry(checkedAt: now, published: feed.version),
    );
    return _decision;
  }
}
