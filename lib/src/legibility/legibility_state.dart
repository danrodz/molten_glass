import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../color_math.dart';
import '../imitation/glass_imitation_appearance.dart';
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

  /// Inherited ink fixed by the developer or the tint. Otherwise the
  /// layer can choose either side.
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
  double targetFor({required final bool allGlyphsLarge}) {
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

  /// The inherited ink available before paragraph layout.
  Color get openingForeground =>
      fixedForeground ??
      (platformBrightness == Brightness.dark
          ? lightForeground
          : darkForeground);

  /// The provisional inherited ink before any pixels are sampled.
  GlassLegibilityState get opening =>
      openingForInks(<Color>[openingForeground]);

  /// Use the laid-out ink for the backing without changing inherited ink.
  GlassLegibilityState openingForInks(
    final Iterable<Color> inks, {
    final Color? tint,
    final bool tintControlsInk = true,
    final bool allLarge = false,
    final GlassImitationAppearance? material,
  }) {
    const double disabledStrength = 0.9;
    if (tint != null && tintControlsInk && tint.a >= paintOpacity) {
      final double strength = disabled ? disabledStrength : 1;
      final target = disabled
          ? disabledTarget
          : targetFor(allGlyphsLarge: allLarge);
      return GlassLegibilityState(
        provisional: true,
        labelOpacity: strength,
        plan: _paintedOpening(
          tint,
          [for (final ink in inks) ink.withValues(alpha: ink.a * strength)],
          target - contrastTargetMargin,
          material,
        ),
      );
    }
    final Color firstOverlay = _openingOverlay(inks.first);
    final bool sharePolarity = inks.every(
      (final Color ink) => _openingOverlay(ink) == firstOverlay,
    );
    if (tint == null && material != null && sharePolarity && !frosted) {
      final double strength = disabled ? disabledStrength : 1;
      return GlassLegibilityState(
        provisional: true,
        plan: planLabels(
          backgrounds: [
            for (final backdrop in [opaqueBlack, opaqueWhite])
              material.glassColorOver(backdrop),
          ],
          target: disabled
              ? disabledTarget
              : targetFor(allGlyphsLarge: allLarge),
          fixedForeground: openingForeground,
          hasFreeLabels: false,
          developerColors: [
            for (final ink in inks) ink.withValues(alpha: ink.a * strength),
          ],
        ),
        labelOpacity: strength,
      );
    }
    return GlassLegibilityState(
      provisional: true,
      plan: LegibilityPlan(
        foreground: openingForeground,
        overlayColor: sharePolarity
            ? firstOverlay
            : overlayFor(openingForeground),
        // Conflicting inks call for a measured compromise. Do not wash one
        // out deliberately while waiting for the first valid sample.
        overlayOpacity: _openingOpacity(sharePolarity),
        expectedContrast: 0,
      ),
      labelOpacity: disabled ? disabledStrength : 1,
    );
  }

  LegibilityPlan _paintedOpening(
    final Color tint,
    final List<Color> inks,
    final double floor,
    final GlassImitationAppearance? material,
  ) {
    // Allow for channel rounding at both ends. The bounds already cover
    // the full backdrop range, unlike a sampled ring.
    const roundingMargin = 0.1;
    final needsPaint = material == null || frosted;
    final extremes = [
      for (final backdrop in [opaqueBlack, opaqueWhite])
        if (needsPaint)
          backdrop
        else
          material.glassColorOver(backdrop, tint: tint),
    ];
    return paintForContrast(
      foreground: openingForeground,
      tint: tint,
      waiting: needsPaint,
      backgrounds: extremes,
      inks: inks,
      frosted: frosted,
      target: floor + roundingMargin,
    );
  }

  Color _openingOverlay(final Color ink) {
    final Color preferred = overlayFor(ink);
    final double cap = _openingOpacity(true);
    final Color oppositeBackground = preferred == darkeningOverlay
        ? lighteningOverlay
        : darkeningOverlay;
    final Color worstBacking = Color.alphaBlend(
      preferred.withValues(alpha: cap),
      oppositeBackground,
    );
    final double guaranteedContrast = contrastRatio(
      relativeLuminance(Color.alphaBlend(ink, worstBacking)),
      relativeLuminance(worstBacking),
    );
    // Near the crossover the available opacity cannot guarantee the floor.
    // Use the appearance's backing for this unmeasured frame.
    if (guaranteedContrast >= textContrastTarget) return preferred;
    return platformBrightness == Brightness.dark
        ? darkeningOverlay
        : lighteningOverlay;
  }

  double _openingOpacity(final bool sharePolarity) {
    if (frosted) return frostedMaximumOverlayOpacity;
    return sharePolarity ? maximumOverlayOpacity : 0;
  }

  /// Whether the glass falls back to a frosted, near-opaque surface.
  bool get frosted => highContrast || reduceTransparency;

  @override
  bool operator ==(final Object other) {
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
  const GlassLegibilityState({
    required this.plan,
    required this.labelOpacity,
    this.provisional = false,
    this.confirming = false,
  });

  /// True until a reliable sample replaces the appearance backing.
  final bool provisional;

  /// The first measurement kept the opening polarity. It must not bias
  /// the normal cost comparison when the veil has cleared.
  final bool confirming;

  /// Unmeasured sentinel. Managed labels resolve this to their opening state.
  static const GlassLegibilityState initial = GlassLegibilityState(
    plan: LegibilityPlan.none,
    labelOpacity: 1,
  );

  /// Foreground and overlay.
  final LegibilityPlan plan;

  /// Opacity the label is drawn with (below 1 only for disabled buttons).
  final double labelOpacity;

  @override
  bool operator ==(final Object other) {
    return other is GlassLegibilityState &&
        other.provisional == provisional &&
        other.confirming == confirming &&
        other.plan == plan &&
        other.labelOpacity == labelOpacity;
  }

  @override
  int get hashCode => Object.hash(plan, labelOpacity, provisional, confirming);

  @override
  String toString() {
    const String statePrefix = 'GlassLegibilityState(';
    const String labelPrefix = ', label: ';
    const String close = ')';
    return '$statePrefix$plan$labelPrefix$labelOpacity$close';
  }
}
