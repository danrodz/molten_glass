import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'glass_shape.dart';
import 'platform/glass_channel_protocol.dart';
import 'glass_style.dart';

/// How much larger an interactive element grows at the bottom of a press,
/// as a fraction of its size.
// Measured on Apple's own interactive glass on the iOS 26.5 simulator: a
// held capsule grew from 114.7 x 43.3 pt to 130.7 x 49.7 pt (about 14%).
const double glassPressedScaleIncrease = 0.14;

/// How much held glass (and its content) is scaled at [pressProgress]: the
/// glass and the transform its labels are measured through must agree.
double glassPressedScale(double pressProgress) {
  return 1 + glassPressedScaleIncrease * pressProgress;
}

/// Everything a renderer needs to draw one glass element: where it is inside
/// its layer, its outline and Apple's parameters.
@immutable
class GlassMemberGeometry {
  /// Creates the drawing description of one glass element.
  const GlassMemberGeometry({
    required this.identifier,
    required this.bounds,
    required this.shape,
    required this.style,
    required this.tint,
    required this.interactive,
    required this.tappable,
    this.pressProgress = 0,
    this.visibleClip,
  });

  /// Stable identifier of the element inside its layer. Native touch events
  /// come back with it.
  final int identifier;

  /// The element's box in the layer's coordinate space.
  final Rect bounds;

  /// The element's outline.
  final GlassShape shape;

  /// Regular or clear glass.
  final GlassStyle style;

  /// The glass tint, or null for untinted glass.
  final Color? tint;

  /// Whether the glass reacts to touch (Apple's `isInteractive`).
  final bool interactive;

  /// Whether touches on this element should reach the native view so it can
  /// report taps (true for enabled buttons).
  final bool tappable;

  /// How far into the press animation the element is, from 0 to 1. Only the
  /// imitation reads it; Apple's glass animates presses on its own.
  final double pressProgress;

  /// The part of the layer the element shows through, in layer coordinates,
  /// when something between the element and its layer (a scroll view, a
  /// clip) cuts part of it off. Null when the element is fully visible.
  final Rect? visibleClip;

  /// Whether a clip cuts part of this element off.
  bool get isPartlyClipped => visibleClip != null;

  /// Whether [position] (layer coordinates) is on the visible part of the
  /// element's outline at rest.
  bool containsVisiblePoint(Offset position) {
    final Rect? clip = visibleClip;
    if (clip != null && !clip.contains(position)) return false;
    return roundedRectangle.contains(position);
  }

  /// The outline at rest: [shape] resolved inside [bounds].
  RRect get roundedRectangle => shape.toRoundedRectangle(bounds);

  /// The element's box as the imitation draws it, grown while pressed.
  Rect get displayedBounds {
    if (pressProgress == 0) return bounds;
    final double scale = glassPressedScale(pressProgress);
    return Rect.fromCenter(
      center: bounds.center,
      width: bounds.width * scale,
      height: bounds.height * scale,
    );
  }

  /// The outline as the imitation draws it, grown while pressed.
  RRect get displayedRoundedRectangle =>
      shape.toRoundedRectangle(displayedBounds);

  /// A copy with a different [pressProgress].
  GlassMemberGeometry withPressProgress(double newPressProgress) {
    return GlassMemberGeometry(
      identifier: identifier,
      bounds: bounds,
      shape: shape,
      style: style,
      tint: tint,
      interactive: interactive,
      tappable: tappable,
      pressProgress: newPressProgress,
      visibleClip: visibleClip,
    );
  }

  /// The map the iOS view reads. Keys are a contract with the Swift side.
  Map<String, Object?> toChannelMap() {
    final Rect frame = shape.resolveFrame(bounds);
    final Rect? clip = visibleClip;
    return <String, Object?>{
      GlassChannelKey.identifier: identifier,
      ...encodeChannelRect(frame),
      GlassChannelKey.shape: shape.kind.name,
      GlassChannelKey.cornerRadius: shape.resolveCornerRadius(frame),
      GlassChannelKey.style: style.name,
      GlassChannelKey.tint: tint?.toARGB32(),
      GlassChannelKey.interactive: interactive,
      GlassChannelKey.tappable: tappable,
      GlassChannelKey.clip: clip == null ? null : encodeChannelRect(clip),
    };
  }

  @override
  bool operator ==(Object other) {
    return other is GlassMemberGeometry &&
        other.identifier == identifier &&
        other.bounds == bounds &&
        other.shape == shape &&
        other.style == style &&
        other.tint == tint &&
        other.interactive == interactive &&
        other.tappable == tappable &&
        other.pressProgress == pressProgress &&
        other.visibleClip == visibleClip;
  }

  @override
  int get hashCode => Object.hash(
    identifier,
    bounds,
    shape,
    style,
    tint,
    interactive,
    tappable,
    pressProgress,
    visibleClip,
  );
}

/// The message sent to the iOS view on creation and on every change.
///
/// [containerSpacing] null means the elements are independent glass views;
/// a number means they sit in a `UIGlassContainerEffect` with that spacing.
Map<String, Object?> encodeGlassLayerPayload({
  required double? containerSpacing,
  required List<GlassMemberGeometry> members,
}) {
  return <String, Object?>{
    GlassChannelKey.containerSpacing: containerSpacing,
    GlassChannelKey.shapes: <Map<String, Object?>>[
      for (final GlassMemberGeometry member in members) member.toChannelMap(),
    ],
  };
}
