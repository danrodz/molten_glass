import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'glass_channel_protocol.dart';
import 'molten_glass_support.dart';

/// System accessibility settings Flutter itself doesn't expose.
///
/// Flutter reports Increase Contrast (`MediaQuery.highContrastOf`) but not
/// Reduce Transparency, so on iOS the plugin reports it. On other platforms
/// [reduceTransparency] stays false: Android and the web have no equivalent
/// setting that Flutter or this package can read.
abstract final class MoltenGlassAccessibility {
  static final ValueNotifier<bool> _reduceTransparency = ValueNotifier<bool>(
    false,
  );
  static bool _isListening = false;

  /// Whether the user asked the system to reduce transparency.
  static ValueListenable<bool> get reduceTransparency {
    _ensureListening();
    return _reduceTransparency;
  }

  /// Forces [reduceTransparency] in tests. Does nothing outside debug
  /// builds.
  @visibleForTesting
  static set debugReduceTransparency(final bool value) {
    if (!kDebugMode) return;
    _isListening = true;
    _reduceTransparency.value = value;
  }

  /// Back to the not-listening state, for tests. Does nothing outside debug
  /// builds.
  @visibleForTesting
  static void debugReset() {
    if (!kDebugMode) return;
    _isListening = false;
    _reduceTransparency.value = false;
  }

  static void _ensureListening() {
    if (_isListening) return;
    _isListening = true;
    if (!runsOnIos) return;
    const MethodChannel channel = MethodChannel(moltenGlassPluginChannelName);
    channel.setMethodCallHandler((final MethodCall call) async {
      if (call.method != GlassChannelMethod.accessibilityChanged) return;
      _apply(call.arguments);
    });
    unawaited(_readInitialSettings(channel));
  }

  static Future<void> _readInitialSettings(final MethodChannel channel) async {
    try {
      _apply(
        await channel.invokeMethod<Object?>(
          GlassChannelMethod.accessibilitySettings,
        ),
      );
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
  }

  static void _apply(final Object? arguments) {
    if (arguments is! Map) return;
    final Object? reduceTransparency =
        arguments[GlassChannelKey.reduceTransparency];
    _reduceTransparency.value =
        reduceTransparency is bool && reduceTransparency;
  }
}
