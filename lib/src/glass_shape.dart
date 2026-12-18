import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

/// The kinds of outline a glass element can have.
enum GlassShapeKind {
  /// Fully rounded ends; the radius follows the shorter side of the box.
  capsule,

  /// The largest circle that fits the box, centered in it.
  circle,

  /// A rectangle with continuous rounded corners of a fixed radius.
  roundedRectangle,
}

/// The outline of a glass element.
///
/// On iOS 26 these map to the view's corner configuration (`.capsule()` or
/// `.corners(radius: .fixed(r))`); the imitation draws the same outline.
@immutable
class GlassShape {
  /// Fully rounded ends, like Apple's glass buttons.
  const GlassShape.capsule() : kind = GlassShapeKind.capsule, cornerRadius = 0;

  /// A circle, for icon buttons.
  const GlassShape.circle() : kind = GlassShapeKind.circle, cornerRadius = 0;

  /// A rounded rectangle with a fixed [cornerRadius].
  const GlassShape.roundedRectangle({required this.cornerRadius})
    : assert(cornerRadius >= 0),
      kind = GlassShapeKind.roundedRectangle;

  /// Which outline this is.
  final GlassShapeKind kind;

  /// The corner radius for [GlassShapeKind.roundedRectangle]. Zero otherwise.
  final double cornerRadius;

  /// The rectangle the outline occupies inside [bounds]. A circle is the
  /// centered square that fits; every other kind fills [bounds].
  Rect resolveFrame(final Rect bounds) {
    if (kind != GlassShapeKind.circle) return bounds;
    final double diameter = math.min(bounds.width, bounds.height);
    return Rect.fromCenter(
      center: bounds.center,
      width: diameter,
      height: diameter,
    );
  }

  /// The corner radius this outline has when drawn in [frame].
  double resolveCornerRadius(final Rect frame) {
    const int sidesPerDiameter = 2;
    final double halfShortestSide = frame.shortestSide / sidesPerDiameter;
    if (kind == GlassShapeKind.roundedRectangle) {
      return math.min(cornerRadius, halfShortestSide);
    }
    return halfShortestSide;
  }

  /// The rounded rectangle this outline is, inside [bounds].
  RRect toRoundedRectangle(final Rect bounds) {
    final Rect frame = resolveFrame(bounds);
    return RRect.fromRectAndRadius(
      frame,
      Radius.circular(resolveCornerRadius(frame)),
    );
  }

  @override
  bool operator ==(final Object other) {
    return other is GlassShape &&
        other.kind == kind &&
        other.cornerRadius == cornerRadius;
  }

  @override
  int get hashCode => Object.hash(kind, cornerRadius);

  @override
  String toString() {
    const String roundedPrefix = 'GlassShape.roundedRectangle(cornerRadius: ';
    const String shapePrefix = 'GlassShape.';
    const String close = ')';
    const String emptyArguments = '()';
    if (kind == GlassShapeKind.roundedRectangle) {
      return '$roundedPrefix$cornerRadius$close';
    }
    return '$shapePrefix${kind.name}$emptyArguments';
  }
}
