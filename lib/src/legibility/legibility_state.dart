import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'legibility_math.dart';

/// What one glass element asks the legibility layer for.
@immutable
class GlassLegibilityRequest {
  /// Creates a request.
  const GlassLegibilityRequest({
    required this.fixedForeground,
    required this.highContrast,
    required this.reduceTransparency,
    required this.disabled,
    this.platformBrightness = Brightness.light,
  });

  /// The developer's label color, or null to let the layer choose.
  final Color? fixedForeground;

  /// The system asked for more contrast.
  final bool highContrast;

  /// The system asked for less transparency.
  final bool reduceTransparency;

  /// The element is a disabled button: its label is dimmed, but only as far
  /// as [disabledContrastTarget] allows.
  final bool disabled;

  /// The system's light or dark appearance. A frosted fallback follows it,
  /// as Apple's own material does with Reduce Transparency on: light frost
  /// with dark labels in light mode, dark frost with light labels in dark.
  final Brightness platformBrightness;

  /// The label color a frosted fallback uses, or null when not frosted.
  Color? get frostedForeground {
    if (!frosted) return null;
    if (platformBrightness == Brightness.dark) return lightForeground;
    return darkForeground;
  }

  /// The contrast the element's labels must reach, plus
  /// [contrastTargetMargin]: [textContrastTarget] when any label is body
  /// text, [largeContrastTarget] when all of them are icons or large text,
  /// [highContrastTarget] when the system asks for more contrast. Aiming no
  /// higher than that is the point: the layer does the least that keeps the
  /// labels readable.
  double targetFor({required bool allGlyphsLarge}) {
    if (highContrast) return highContrastTarget + contrastTargetMargin;
    if (allGlyphsLarge) return largeContrastTarget + contrastTargetMargin;
    return textContrastTarget + contrastTargetMargin;
  }

  /// The contrast a disabled label must keep, plus [contrastTargetMargin]
  /// like every other target: [disabledContrastTarget], or
  /// [textContrastTarget] when the system asks for more contrast (Apple
  /// raises disabled labels there too).
  double get disabledTarget {
    if (highContrast) return textContrastTarget + contrastTargetMargin;
    return disabledContrastTarget + contrastTargetMargin;
  }

  /// Whether the glass falls back to a frosted, near-opaque surface.
  bool get frosted => highContrast || reduceTransparency;

  @override
  bool operator ==(Object other) {
    return other is GlassLegibilityRequest &&
        other.fixedForeground == fixedForeground &&
        other.highContrast == highContrast &&
        other.reduceTransparency == reduceTransparency &&
        other.disabled == disabled &&
        other.platformBrightness == platformBrightness;
  }

  @override
  int get hashCode => Object.hash(
    fixedForeground,
    highContrast,
    reduceTransparency,
    disabled,
    platformBrightness,
  );
}

/// What the legibility layer decided for one element.
@immutable
class GlassLegibilityState {
  /// Creates a state.
  const GlassLegibilityState({required this.plan, required this.labelOpacity});

  /// Before the first sample: no overlay, light label, full opacity.
  static const GlassLegibilityState initial = GlassLegibilityState(
    plan: LegibilityPlan.none,
    labelOpacity: 1,
  );

  /// Foreground and overlay.
  final LegibilityPlan plan;

  /// Opacity the label is drawn with (below 1 only for disabled buttons).
  final double labelOpacity;

  @override
  bool operator ==(Object other) {
    return other is GlassLegibilityState &&
        other.plan == plan &&
        other.labelOpacity == labelOpacity;
  }

  @override
  int get hashCode => Object.hash(plan, labelOpacity);

  @override
  String toString() => 'GlassLegibilityState($plan, label: $labelOpacity)';
}
