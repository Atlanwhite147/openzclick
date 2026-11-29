/// Keyboard and pointer injection on macOS, through `CGEvent`.
///
/// The interface is the same [KeyInjector] every desktop host implements; the
/// work happens in `MacKeyInjection` in the runner, because `CGEvent` is an
/// Objective-C API.
///
/// One permission, and it is the whole story: macOS drops a posted event from an
/// application that is not trusted for Accessibility, without returning an error.
/// The runner asks the system once, opens the pane, and answers a channel error
/// when the permission is missing: the interface shows that sentence instead of a
/// gear change nobody saw. The application is not sandboxed, because a sandboxed
/// application cannot be granted Accessibility at all.
library;

import 'dart:io' show Platform;

import 'package:flutter/services.dart';
import 'package:openzclick_core/openzclick_core.dart';

/// Keyboard and pointer injection for macOS.
class MacosInjection implements KeyInjector {
  /// Creates the injector; no channel call until the first press.
  MacosInjection({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(channelName);

  /// Channel served by the runner's `MacKeyInjection`.
  static const String channelName = 'openzclick/injection';

  final MethodChannel _channel;

  /// True on macOS, where the runner always serves the channel.
  ///
  /// The readiness that matters is the Accessibility permission, which is asked
  /// on the first press rather than guessed here.
  static bool get supported => Platform.isMacOS;

  @override
  Future<void> pressKey(String key) async {
    try {
      final bool? pressed = await _channel.invokeMethod<bool>(
        'key',
        <String, Object?>{'name': key},
      );
      if (pressed != true) {
        throw StateError('macOS refused the key injection of $key');
      }
    } on PlatformException catch (e) {
      throw StateError(e.message ?? 'key injection failed: ${e.code}');
    }
  }

  @override
  Future<void> tapAt(double x, double y) async {
    try {
      final bool? tapped = await _channel.invokeMethod<bool>(
        'tap',
        <String, Object?>{'x': x, 'y': y},
      );
      if (tapped != true) {
        throw StateError('macOS refused the tap injection');
      }
    } on PlatformException catch (e) {
      throw StateError(e.message ?? 'tap injection failed: ${e.code}');
    }
  }
}
