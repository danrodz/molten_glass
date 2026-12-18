import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../glass_style.dart';
import 'glass_channel_protocol.dart';
import 'operating_system_version_stub.dart'
    if (dart.library.io) 'operating_system_version_io.dart';

/// The first iOS release that ships `UIGlassEffect`.
const int minimumMoltenGlassIosMajorVersion = 26;

const String _versionNumberExpression = r'(\d+)(?:\.\d+)*';
final RegExp _firstVersionNumberPattern = RegExp(_versionNumberExpression);

/// Reads the major version out of an operating system version string such as
/// `Version 26.1 (Build 23B74)` or `26.0`. Returns null when there is none.
int? parseMajorOperatingSystemVersion(final String? operatingSystemVersion) {
  if (operatingSystemVersion == null) return null;
  final RegExpMatch? match = _firstVersionNumberPattern.firstMatch(
    operatingSystemVersion,
  );
  if (match == null) return null;
  return int.tryParse(match.group(1)!);
}

/// Whether the app runs on iOS (not in a browser on an iPhone).
bool get runsOnIos => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

/// Decides whether Apple's glass can be hosted on the running platform.
abstract final class MoltenGlassSupport {
  /// Forces [isAvailable] in tests. Read only in debug builds, like
  /// Flutter's own `debugDefaultTargetPlatformOverride`.
  @visibleForTesting
  static bool? debugIsAvailableOverride;

  static bool? get _activeOverride {
    if (!kDebugMode) return null;
    return debugIsAvailableOverride;
  }

  /// Whether this is iOS 26 or later, where `UIGlassEffect` exists.
  ///
  /// This is decided synchronously from the OS version so the first frame
  /// already uses the right renderer. An app built with an Xcode older than
  /// 26 cannot compile `UIGlassEffect`; the native view then shows a system
  /// material blur instead (see [isGlassEffectCompiledIn]).
  static bool get isAvailable {
    final bool? override = _activeOverride;
    if (override != null) return override;
    if (!runsOnIos) return false;
    final int? majorVersion = parseMajorOperatingSystemVersion(
      readOperatingSystemVersion(),
    );
    if (majorVersion == null) return false;
    return majorVersion >= minimumMoltenGlassIosMajorVersion;
  }

  /// Asks the iOS plugin whether it was compiled with `UIGlassEffect` and runs
  /// on an OS that has it. False on every other platform.
  static Future<bool> isGlassEffectCompiledIn() async {
    if (!isAvailable) return false;
    const MethodChannel channel = MethodChannel(moltenGlassPluginChannelName);
    final bool? compiledIn = await channel.invokeMethod<bool>(
      GlassChannelMethod.isGlassEffectAvailable,
    );
    return compiledIn ?? false;
  }

  /// The renderer [requestedMode] resolves to on this platform.
  static GlassRenderPath resolveRenderPath(
    final GlassRenderMode requestedMode,
  ) {
    if (requestedMode == GlassRenderMode.flutter) {
      return GlassRenderPath.flutter;
    }
    if (requestedMode == GlassRenderMode.native) {
      return _canHostPlatformView
          ? GlassRenderPath.native
          : GlassRenderPath.flutter;
    }
    return isAvailable ? GlassRenderPath.native : GlassRenderPath.flutter;
  }

  static bool get _canHostPlatformView {
    final bool? override = _activeOverride;
    if (override != null) return override;
    return runsOnIos;
  }
}
