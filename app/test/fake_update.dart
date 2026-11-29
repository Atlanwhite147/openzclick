import 'package:openzclick/platform/update_check.dart';
import 'package:openzclick_core/openzclick_core.dart';

/// Network and disk doubles for the update check.
class FakeSource implements UpdateSource {
  FakeSource(this._body);

  String? _body;
  int calls = 0;
  Uri? lastUrl;

  set body(String? value) => _body = value;

  @override
  Future<String?> read(Uri url) async {
    calls++;
    lastUrl = url;
    return _body;
  }
}

/// A cache kept in memory, which counts its writes.
class FakeCache implements UpdateCache {
  FakeCache([this.entry = const UpdateCacheEntry()]);

  UpdateCacheEntry entry;
  int writes = 0;

  @override
  Future<UpdateCacheEntry> read() async => entry;

  @override
  Future<void> write(UpdateCacheEntry value) async {
    writes++;
    entry = value;
  }
}

/// The version every test build pretends to be.
ReleaseVersion installedVersion() => ReleaseVersion.parse('0.3.4+7')!;
