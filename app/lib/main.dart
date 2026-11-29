import 'dart:async';

import 'package:flutter/material.dart' hide Action;

import 'settings/settings_store.dart';
import 'ble/bluetooth_warm_up.dart';
import 'state/app_state.dart';
import 'ui/design.dart';
import 'ui/shell.dart';

/// Where every platform starts: the application root and nothing else.
///
/// This line is load-bearing and invisible to `flutter test`, which imports the
/// root class directly. Losing it compiles, analyzes and tests clean, then fails
/// every release build with a CMake "custom build exited with code 1" that names
/// no cause — so `test/entry_point_test.dart` keeps it honest.
void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Beside the start-up, not inside the press: see bluetooth_warm_up.dart.
  unawaited(warmUpBluetooth());
  runApp(const OpenZclickApp());
}

class OpenZclickApp extends StatefulWidget {
  /// Creates the application.
  ///
  /// [state] exists for tests, which start the application in a known state —
  /// past the first-start guide, or with a publisher that is not a socket.
  const OpenZclickApp({this.state, super.key});

  /// State to run with, `null` on a real launch.
  final AppState? state;

  @override
  State<OpenZclickApp> createState() => _OpenZclickAppState();
}

class _OpenZclickAppState extends State<OpenZclickApp> {
  late final AppState _state = widget.state ?? AppState();

  @override
  void initState() {
    super.initState();
    unawaited(_start());
    // The update check waits for the first frame: an application that cannot
    // reach the network must start exactly as fast, and the check is a courtesy,
    // not a dependency. Skipped when a state is supplied, which is how tests run.
    if (widget.state == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(_state.checkForUpdates());
      });
    }
  }

  /// Restores the settings saved by the last run.
  Future<void> _start() async {
    await _state.restore(PrefsSettingsStore());
  }

  @override
  void dispose() {
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'openzclick',
      debugShowCheckedModeBanner: false,
      // One visual language for every platform: the instrument described in
      // `ui/design.dart`, not Material's default card kit with a generic blue.
      theme: openzclickTheme(),
      home: HomeShell(state: _state),
    );
  }
}
