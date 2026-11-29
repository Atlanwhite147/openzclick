/// The menu bar item on macOS: the bridge without a window in front.
///
/// A rider mid-ride never looks at this application; the state has to be
/// readable from the bar, and starting or stopping the bridge has to take one
/// click. The item itself is built in the runner (`MacMenuBar`), because a
/// Flutter window cannot draw outside its own frame; this file is the wire: it
/// reports the state, and receives the one command.
///
/// On every other host every method is a no-op, so no caller needs a platform
/// test. [supported] can be forced, which is how the wire is tested on the host
/// that builds it.
library;

import 'dart:io' show Platform;

import 'package:flutter/services.dart';

/// State reported to the macOS menu bar.
class MacMenuBar {
  /// Creates the wire.
  ///
  /// [supported] defaults to the host; a test passes `true` to exercise the
  /// channel without a Mac.
  MacMenuBar({MethodChannel? channel, bool? supported})
    : _channel = channel ?? const MethodChannel(channelName),
      _supported = supported ?? Platform.isMacOS;

  /// Channel served by the runner.
  static const String channelName = 'openzclick/menubar';

  final MethodChannel _channel;
  final bool _supported;

  /// True where a menu bar item exists.
  bool get supported => _supported;

  /// Tells the bar what the bridge is doing.
  ///
  /// [detail] is shown in the menu, never in the bar itself.
  Future<void> report({
    required bool running,
    required bool connected,
    String detail = '',
  }) async {
    if (!_supported) return;
    try {
      await _channel.invokeMethod<bool>('state', <String, Object?>{
        'running': running,
        'connected': connected,
        'detail': detail,
      });
    } on PlatformException {
      // The runner is an older build: the bar keeps its previous state rather
      // than bringing the publication down.
    } on MissingPluginException {
      // Same.
    }
  }

  /// Receives the menu's one command.
  ///
  /// [onToggle] starts the bridge when it is stopped, and stops it otherwise.
  void listen(Future<void> Function() onToggle) {
    if (!_supported) return;
    _channel.setMethodCallHandler((MethodCall call) async {
      if (call.method == 'toggle') await onToggle();
      return null;
    });
  }
}
