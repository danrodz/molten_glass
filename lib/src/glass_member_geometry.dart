import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'glass_shape.dart';
import 'platform/glass_channel_protocol.dart';
import 'glass_look.dart';
import 'glass_style.dart';
import 'imitation/glass_imitation_appearance.dart';

/// Tint opacity relative to the stock material's tint response.
Color? tintAtLookStrength(final Color? tint, final GlassLook look) {
  if (tint == null) return null;
  final stock = GlassLook.forStyle(look.style).tintStrength;
  if (look.tintStrength == stock) return tint;
  return tint.withValues(
    alpha: (tint.a * look.tintStrength / stock).clamp(0, 1),
  );
}

/// How much larger an interactive element grows at the bottom of a press,
/// as a fraction of its size. Close to Apple's, so the content on native
/// glass grows with it.
const double glassPressedScaleIncrease = 0.14;

/// How much held glass (and its content) is scaled at [pressProgress]: the
/// glass and the transform its labels are measured through must agree.
double glassPressedScale(
  final double pressProgress, [
  final double growth = glassPressedScaleIncrease,
]) {
  return 1 + growth * pressProgress;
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
    this.labelBounds = const <Rect>[],
    this.localBacking = false,
    this.evenOpeningBacking = false,
    this.apart = false,
    this.frost,
    this.imageBackdrop,
    this.look,
    this.nativeLook,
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

  /// Resolved material, when supplied by the widget.
  final GlassLook? look;

  /// Native settings when Flutter temporarily paints a different opening body.
  final GlassLook? nativeLook;

  /// The settings shared by drawing and measurement.
  GlassImitationAppearance get appearance =>
      imageBackdrop?.appearance ??
      GlassImitationAppearance.fromLook(look ?? GlassLook.forStyle(style));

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

  /// Painted text in layer coordinates, used only for local backing.
  final List<Rect> labelBounds;

  /// An exclusive label backing can be painted with its content, after
  /// anything an enclosing widget painted over the material.
  final bool localBacking;

  /// Opening protection applies across the whole piece.
  final bool evenOpeningBacking;

  /// Whether this piece keeps apart from its neighbors: solid, with
  /// Increase Contrast on, so no neck and no filled notch join it.
  final bool apart;

  /// The frost the system lays over this piece (Increase Contrast or Reduce
  /// Transparency), or null. Two frosted pieces that join, with Reduce
  /// Transparency alone, fill their neck and notches with it, as Apple's
  /// glass does.
  final Color? frost;

  /// The image and optical settings actually used at this paint.
  final GlassImageBackdrop? imageBackdrop;

  /// Whether a clip cuts part of this element off.
  bool get isPartlyClipped => visibleClip != null;

  /// Whether [position] (layer coordinates) is on the visible part of the
  /// element's outline at rest.
  bool containsVisiblePoint(final Offset position) {
    final Rect? clip = visibleClip;
    if (clip != null && !clip.contains(position)) return false;
    return roundedRectangle.contains(position);
  }

  /// The outline at rest: [shape] resolved inside [bounds].
  RRect get roundedRectangle => shape.toRoundedRectangle(bounds);

  /// The element's box as the imitation draws it, grown while pressed.
  Rect get displayedBounds {
    if (pressProgress == 0) return bounds;
    final double scale = glassPressedScale(
      pressProgress,
      look?.pressGrowth ?? glassPressedScaleIncrease,
    );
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
  GlassMemberGeometry withPressProgress(
    final double newPressProgress, {
    final bool? localBacking,
  }) {
    return GlassMemberGeometry(
      identifier: identifier,
      bounds: bounds,
      shape: shape,
      style: style,
      look: look,
      nativeLook: nativeLook,
      tint: tint,
      interactive: interactive,
      tappable: tappable,
      pressProgress: newPressProgress,
      visibleClip: visibleClip,
      labelBounds: labelBounds,
      localBacking: localBacking ?? this.localBacking,
      evenOpeningBacking: evenOpeningBacking,
      apart: apart,
      frost: frost,
      imageBackdrop: imageBackdrop,
    );
  }

  /// The map the iOS view reads. Keys are a contract with the Swift side.
  Map<String, Object?> toChannelMap() {
    final Rect frame = shape.resolveFrame(bounds);
    final Rect? clip = visibleClip;
    final base = GlassLook.forStyle(style);
    final current = nativeLook ?? look ?? base;
    final customLight =
        current.pressGlow != base.pressGlow ||
        current.glowEdge != base.glowEdge ||
        current.glowRadius != base.glowRadius;
    final nativeTint = tintAtLookStrength(tint, current);
    return <String, Object?>{
      GlassChannelKey.identifier: identifier,
      ...encodeChannelRect(frame),
      GlassChannelKey.shape: shape.kind.name,
      GlassChannelKey.cornerRadius: shape.resolveCornerRadius(frame),
      GlassChannelKey.style: style.name,
      GlassChannelKey.tint: nativeTint?.toARGB32(),
      if (customLight && interactive)
        GlassChannelKey.pressLight: [
          current.pressGlow,
          current.glowEdge,
          current.glowRadius,
        ],
      GlassChannelKey.interactive: interactive,
      GlassChannelKey.tappable: tappable,
      GlassChannelKey.clip: clip == null ? null : encodeChannelRect(clip),
    };
  }

  @override
  bool operator ==(final Object other) {
    return other is GlassMemberGeometry &&
        other.identifier == identifier &&
        other.bounds == bounds &&
        other.shape == shape &&
        other.style == style &&
        other.look == look &&
        other.nativeLook == nativeLook &&
        other.tint == tint &&
        other.interactive == interactive &&
        other.tappable == tappable &&
        other.pressProgress == pressProgress &&
        other.apart == apart &&
        other.frost == frost &&
        other.imageBackdrop == imageBackdrop &&
        other.visibleClip == visibleClip;
  }

  @override
  int get hashCode => Object.hash(
    identifier,
    bounds,
    shape,
    style,
    look,
    nativeLook,
    tint,
    interactive,
    tappable,
    pressProgress,
    apart,
    frost,
    imageBackdrop,
    visibleClip,
  );
}

/// The message sent to the iOS view on creation and on every change.
///
/// [containerSpacing] null means the elements are independent glass views;
/// a number means they sit in a `UIGlassContainerEffect` with that spacing.
Map<String, Object?> encodeGlassLayerPayload({
  required final double? containerSpacing,
  required final List<GlassMemberGeometry> members,
}) {
  return <String, Object?>{
    GlassChannelKey.containerSpacing: containerSpacing,
    GlassChannelKey.shapes: <Map<String, Object?>>[
      for (final GlassMemberGeometry member in members) member.toChannelMap(),
    ],
  };
}
