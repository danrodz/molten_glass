/// The names the Dart side and the iOS side of molten_glass exchange over
/// their method channels. The iOS side declares the same names in
/// `ios/molten_glass/Sources/molten_glass/GlassChannelProtocol.swift`;
/// `test/channel_protocol_test.dart` fails when the two disagree.
library;

import 'dart:ui';

/// The plugin-wide channel (availability, accessibility settings).
const String moltenGlassPluginChannelName = 'molten_glass';

/// The platform view type registered by the iOS plugin.
const String moltenGlassViewType = 'molten_glass/glass_layer';

/// The prefix of each glass layer's own channel; the view id follows.
const String moltenGlassViewChannelPrefix = 'molten_glass/glass_layer_';

/// The channel of the glass layer shown by the platform view [viewId].
String moltenGlassViewChannelName(int viewId) =>
    '$moltenGlassViewChannelPrefix$viewId';

/// Method names.
abstract final class GlassChannelMethod {
  static const String update = 'update';
  static const String sample = 'sample';
  static const String pressChanged = 'pressChanged';
  static const String tap = 'tap';
  static const String isGlassEffectAvailable = 'isGlassEffectAvailable';
  static const String accessibilitySettings = 'accessibilitySettings';
  static const String accessibilityChanged = 'accessibilityChanged';
}

/// Argument and result keys.
abstract final class GlassChannelKey {
  static const String identifier = 'id';
  static const String x = 'x';
  static const String y = 'y';
  static const String width = 'width';
  static const String height = 'height';
  static const String shape = 'shape';
  static const String cornerRadius = 'cornerRadius';
  static const String style = 'style';
  static const String tint = 'tint';
  static const String interactive = 'interactive';
  static const String tappable = 'tappable';
  static const String clip = 'clip';
  static const String containerSpacing = 'containerSpacing';
  static const String shapes = 'shapes';
  static const String scale = 'scale';
  static const String area = 'area';
  static const String pixels = 'pixels';
  static const String pressed = 'pressed';
  static const String reduceTransparency = 'reduceTransparency';
}

/// A rectangle as the channel carries it: `{x, y, width, height}`.
Map<String, double> encodeChannelRect(Rect rect) {
  return <String, double>{
    GlassChannelKey.x: rect.left,
    GlassChannelKey.y: rect.top,
    GlassChannelKey.width: rect.width,
    GlassChannelKey.height: rect.height,
  };
}
