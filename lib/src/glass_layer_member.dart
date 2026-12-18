import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import 'glass_member_geometry.dart';
import 'legibility/legibility_sampler.dart';
import 'legibility/legibility_state.dart';

/// A member whose provisional backing belongs to a retiring renderer.
abstract interface class GlassMaterialObserver {
  /// The next paint is the first frame of the native material.
  void nativeMounted();
}

/// What a glass element exposes to its layer: its geometry, the touches the
/// native view reports, and what legibility planning needs (its request,
/// its labels, its state, whether it is held).
abstract interface class GlassLayerMember {
  /// The element's drawing description in [layerBox]'s coordinates, or null
  /// when the element has not been laid out yet.
  GlassMemberGeometry? geometryIn(
    final RenderBox layerBox,
    final int identifier,
  );

  /// What the element asks the legibility layer for; null when it doesn't
  /// adapt.
  GlassLegibilityRequest? get legibilityRequest;

  /// The legibility decision currently applied (and painted).
  GlassLegibilityState get legibilityState;

  /// What to paint over the current material, including its waiting state.
  Color get backingColor;

  /// Exterior paint beyond the box when this piece casts a shadow.
  BoxShadow get exteriorShadow;

  /// Applies a new legibility decision.
  void applyLegibility(final GlassLegibilityState state);

  /// Whether the element's legibility decision is on hold (it is pressed and
  /// moving), so samples skip it for now.
  bool get isLegibilityHeld;

  /// A current-frame word guard can protect a settled member while it reads
  /// the next material color. A press still holds its ink.
  bool get canFollowBackdrop;

  /// Whether the last paint gave this word a current-frame contrast guard.
  bool get hasLiveWordGuard;

  /// The element's text and icons: boxes in [layerBox] coordinates, and the
  /// color each is drawn with.
  List<GlassGlyph> glyphsIn(final RenderBox layerBox);

  /// Whether a repaint boundary (a scroll view, a [RepaintBoundary]) sits
  /// between this element and [layerBox], so the element can move without
  /// the layer repainting.
  bool isBehindRepaintBoundary(final RenderBox layerBox);

  /// The native view saw a finger go down on (true) or leave (false) this
  /// element.
  void handleNativePressChanged(final bool pressed);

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
  Future<GlassPixelSample?> captureFlutterPixels(final double scale);
}

/// Reports changes to Flutter paint that precedes a glass layer.
abstract interface class GlassBackdropRevision {
  /// Null when the glass has not painted a layer yet.
  int? get backdropRevision;
}
