/// The names the Dart side and the iOS side of molten_glass exchange over
/// their method channels. The iOS side declares the same names in
/// `ios/molten_glass/Sources/molten_glass/GlassChannelProtocol.swift`;
/// `test/channel_protocol_test.dart` fails when the two disagree.
library;

import 'dart:ui';

import '../glass_style.dart';

/// The plugin-wide channel (availability, accessibility settings).
const String moltenGlassPluginChannelName = 'molten_glass';

/// The host has finished displaying its launch cover.
const String glassDisplayMethod = 'waitForDisplay';

/// The platform view type registered by the iOS plugin.
const String moltenGlassViewType = 'molten_glass/glass_layer';

/// The prefix of each glass layer's own channel; the view id follows.
const String moltenGlassViewChannelPrefix = 'molten_glass/glass_layer_';

/// The channel of the glass layer shown by the platform view [viewId].
String moltenGlassViewChannelName(final int viewId) =>
    '$moltenGlassViewChannelPrefix$viewId';

/// UIKit's appearance names for the glass interior and its window.
enum GlassChannelInterfaceStyle {
  /// Light interface.
  light,

  /// Dark interface.
  dark,
}

/// A per-piece observation from the native effect's content view.
class GlassMaterialTraitEvent {
  const GlassMaterialTraitEvent._({
    required this.darkMaterial,
    required this.darkAppearance,
    required this.initial,
    required this.eventMicros,
  });

  /// The destination color family of the glass.
  final bool darkMaterial;

  /// The window's appearance, which determines how fast the glass turns.
  final bool darkAppearance;

  /// Whether this reports the starting appearance.
  final bool initial;

  /// The native observation time in Unix epoch microseconds.
  final int eventMicros;

  /// Accepts the Regular effect's complete event only.
  static GlassMaterialTraitEvent? decode(final Map<Object?, Object?> values) {
    if (values[GlassChannelKey.style] != GlassStyle.regular.name) return null;
    bool? dark(final Object? value) {
      if (value == GlassChannelInterfaceStyle.dark.name) return true;
      if (value == GlassChannelInterfaceStyle.light.name) return false;
      return null;
    }

    final darkMaterial = dark(values[GlassChannelKey.interfaceStyle]);
    final darkAppearance = dark(values[GlassChannelKey.appearance]);
    final initial = values[GlassChannelKey.initial];
    final eventMicros = values[GlassChannelKey.eventMicros];
    if (darkMaterial == null ||
        darkAppearance == null ||
        initial is! bool ||
        eventMicros is! int) {
      return null;
    }
    return GlassMaterialTraitEvent._(
      darkMaterial: darkMaterial,
      darkAppearance: darkAppearance,
      initial: initial,
      eventMicros: eventMicros,
    );
  }
}

/// Method names.
abstract final class GlassChannelMethod {
  /// Completes when the host window contains the glass.
  static const String waitForMaterial = 'waitForMaterial';

  /// Sends complete layer geometry to the view.
  static const String update = 'update';

  /// Requests a raster sample from the host window.
  static const String sample = 'sample';

  /// Reports a platform press transition to Flutter.
  static const String pressChanged = 'pressChanged';

  /// Reports the current appearance inside an individual native effect.
  static const String materialTraitChanged = 'materialTraitChanged';

  /// Reports a platform tap to Flutter.
  static const String tap = 'tap';

  /// Queries whether UIKit can make the glass effect.
  static const String isGlassEffectAvailable = 'isGlassEffectAvailable';

  /// Reads the initial accessibility settings.
  static const String accessibilitySettings = 'accessibilitySettings';

  /// Reports changed accessibility settings to Flutter.
  static const String accessibilityChanged = 'accessibilityChanged';
}

/// Argument and result keys.
abstract final class GlassChannelKey {
  /// Identifies a layer member.
  static const String identifier = 'id';

  /// The rectangle's horizontal origin.
  static const String x = 'x';

  /// The rectangle's vertical origin.
  static const String y = 'y';

  /// The rectangle width.
  static const String width = 'width';

  /// The rectangle height.
  static const String height = 'height';

  /// The outline kind.
  static const String shape = 'shape';

  /// The radius of a rounded rectangle.
  static const String cornerRadius = 'cornerRadius';

  /// The requested glass material style.
  static const String style = 'style';

  /// UIKit appearance inside the effect.
  static const String interfaceStyle = 'interfaceStyle';

  /// UIKit appearance of the containing window.
  static const String appearance = 'appearance';

  /// Time the native event happened, in microseconds since the Unix epoch.
  static const String eventMicros = 'eventMicros';

  /// True for the first report when the effect mounts.
  static const String initial = 'initial';

  /// The configured tint color.
  static const String tint = 'tint';

  /// Peak, edge fraction and relative radius for a custom press light.
  static const String pressLight = 'pressLight';

  /// Whether the surface reacts to presses.
  static const String interactive = 'interactive';

  /// Whether the member accepts taps.
  static const String tappable = 'tappable';

  /// The clipping bounds of a member.
  static const String clip = 'clip';

  /// The merge distance between members.
  static const String containerSpacing = 'containerSpacing';

  /// The geometry and configuration of each member.
  static const String shapes = 'shapes';

  /// The requested sample pixels per logical pixel.
  static const String scale = 'scale';

  /// The requested sampling rectangle.
  static const String area = 'area';

  /// The captured pixel bytes.
  static const String pixels = 'pixels';

  /// Whether the member is currently pressed.
  static const String pressed = 'pressed';

  /// Whether the host has enabled Reduce Transparency.
  static const String reduceTransparency = 'reduceTransparency';
}

/// A rectangle as the channel carries it: `{x, y, width, height}`.
Map<String, double> encodeChannelRect(final Rect rect) {
  return <String, double>{
    GlassChannelKey.x: rect.left,
    GlassChannelKey.y: rect.top,
    GlassChannelKey.width: rect.width,
    GlassChannelKey.height: rect.height,
  };
}
