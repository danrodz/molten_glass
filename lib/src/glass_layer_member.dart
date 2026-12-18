import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import 'glass_member_geometry.dart';
import 'legibility/legibility_sampler.dart';
import 'legibility/legibility_state.dart';

/// What a glass element exposes to its layer: its geometry, the touches the
/// native view reports, and what legibility planning needs (its request,
/// its labels, its state, whether it is held).
abstract interface class GlassLayerMember {
  /// The element's drawing description in [layerBox]'s coordinates, or null
  /// when the element has not been laid out yet.
  GlassMemberGeometry? geometryIn(RenderBox layerBox, int identifier);

  /// What the element asks the legibility layer for; null when it doesn't
  /// adapt.
  GlassLegibilityRequest? get legibilityRequest;

  /// The legibility decision currently applied (and painted).
  GlassLegibilityState get legibilityState;

  /// Applies a new legibility decision.
  void applyLegibility(GlassLegibilityState state);

  /// Whether the element's legibility decision is on hold (it is pressed and
  /// moving), so samples skip it for now.
  bool get isLegibilityHeld;

  /// The element's text and icons: boxes in [layerBox] coordinates, and the
  /// color each is drawn with.
  List<GlassGlyph> glyphsIn(RenderBox layerBox);

  /// Whether a repaint boundary (a scroll view, a [RepaintBoundary]) sits
  /// between this element and [layerBox], so the element can move without
  /// the layer repainting.
  bool isBehindRepaintBoundary(RenderBox layerBox);

  /// The native view saw a finger go down on (true) or leave (false) this
  /// element.
  void handleNativePressChanged(bool pressed);

  /// The native view saw a completed tap on this element.
  void handleNativeTap();
}

/// One text or icon on a glass element, for the legibility layer.
@immutable
class GlassGlyph {
  /// Creates a glyph description.
  const GlassGlyph({
    required this.rect,
    required this.color,
    this.hasDeveloperColor = false,
    this.isLarge = false,
  });

  /// The glyph box in layer coordinates.
  final Rect rect;

  /// The color it is drawn with, when known.
  final Color? color;

  /// Whether that color was set by the developer rather than applied by the
  /// legibility layer.
  final bool hasDeveloperColor;

  /// An icon or large text: WCAG asks 3:1 of these, not 4.5:1.
  final bool isLarge;
}

/// A layer's render object that can capture what Flutter drew over its area
/// (the imitation path: glass, backdrop and labels are all Flutter's).
abstract interface class GlassLayerCapture {
  /// The layer's area as currently on screen, or null when it can't be read.
  Future<GlassPixelSample?> captureFlutterPixels(double scale);
}
