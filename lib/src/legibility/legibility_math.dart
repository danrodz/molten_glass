import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../color_math.dart';

/// WCAG AA contrast for body text.
const double textContrastTarget = 4.5;

/// WCAG AA contrast for large text and for icons (non-text contrast).
const double largeContrastTarget = 3.0;

/// What a disabled label must still reach here (WCAG exempts inactive
/// controls; this package keeps them readable, as Apple does).
const double disabledContrastTarget = largeContrastTarget;

/// The contrast used when the system asks for more (Increase Contrast,
/// high-contrast mode): WCAG AAA.
const double highContrastTarget = 7.0;

/// How far above a target the planner aims, so the label still reaches it
/// on the screen as measured independently (sampling differs a little).
const double contrastTargetMargin = 0.35;

/// The light foreground used over dark glass: white, slightly translucent,
/// so it takes a little of the glass's color the way Apple's vibrant labels
/// do instead of sitting on it as flat paint. One step off pure white on
/// purpose: [isLayerForeground] tells the layer's labels from the
/// developer's by exact color, and pure white is a common developer choice.
const Color lightForeground = Color(0xF0FEFEFE);

/// The dark foreground used over light glass: iOS's label color at about
/// three quarters opacity. Flat near-black on glass read as harsh; the
/// legibility layer still guarantees the contrast floor with it.
const Color darkForeground = Color(0xC21C1C1E);

/// The overlay that dims the glass under a light label.
const Color darkeningOverlay = opaqueBlack;

/// The overlay that lightens the glass under a dark label.
const Color lighteningOverlay = opaqueWhite;

/// The most the legibility overlay may cover the glass (beyond this the glass
/// stops reading as glass; the frosted fallback goes further on purpose).
const double maximumOverlayOpacity = 0.72;

/// How opaque the frosted fallback is when the system asks for less
/// transparency or more contrast.
const double frostedOverlayOpacity = 0.86;

/// The most the frosted fallback may cover the glass, when even
/// [frostedOverlayOpacity] doesn't reach the target.
const double frostedMaximumOverlayOpacity = 0.97;

// Halvings of the overlay range when searching for the least overlay: 14
// gives a step under a ten-thousandth of the range.
const int _overlaySearchSteps = 14;

// The opacity step when several label colors share one overlay, where the
// contrast of the worst label isn't monotonic in the overlay and is scanned.
const double _sharedOverlayScanStep = 0.02;

/// A foreground keeps its side unless switching saves at least this much
/// overlay, so a label doesn't flicker between light and dark.
const double foregroundSwitchHysteresis = 0.15;

/// Fraction of the darkest/brightest samples ignored as outliers (antialiased
/// glyph edges, the rim).
const double sampleOutlierFraction = 0.05;

/// The overlay that pushes the glass away from [foreground]: lightening for
/// a label that contrasts more with white, darkening otherwise. Decided by
/// the color itself, so a developer's own label color gets the right one.
Color overlayFor(Color foreground) {
  final double luminance = relativeLuminance(foreground.withValues(alpha: 1));
  final double againstWhite = contrastRatio(luminance, 1);
  final double againstBlack = contrastRatio(luminance, 0);
  if (againstWhite >= againstBlack) return lighteningOverlay;
  return darkeningOverlay;
}

/// Whether [color] is one of the two foregrounds the legibility layer
/// applies. Text gets them exactly; an icon can get them fainter, because
/// an icon theme multiplies its opacity on the way to the glyph
/// ([mayBeFaded]). Any other label color, including the same color at
/// another opacity on text, or more opaque on an icon, was set by the
/// developer.
bool isLayerForeground(Color color, {bool mayBeFaded = false}) {
  if (color == lightForeground || color == darkForeground) return true;
  if (!mayBeFaded) return false;
  return _isDrawnFrom(color, lightForeground) ||
      _isDrawnFrom(color, darkForeground);
}

/// How strongly [color] draws the layer foreground it comes from: 1 when it
/// is that foreground (or isn't one), less when a theme faded it on the way
/// to the glyph (`IconTheme.merge(opacity: 0.5)` gives 0.5).
double layerForegroundStrength(Color color) {
  for (final Color foreground in const <Color>[
    lightForeground,
    darkForeground,
  ]) {
    if (_isDrawnFrom(color, foreground)) return color.a / foreground.a;
  }
  return 1;
}

bool _isDrawnFrom(Color color, Color foreground) {
  const int rgbMask = 0x00FFFFFF;
  final bool sameColor =
      (color.toARGB32() & rgbMask) == (foreground.toARGB32() & rgbMask);
  return sameColor && color.a <= foreground.a;
}

/// What a label of color [foreground] (which may be translucent) looks
/// like over [background].
Color labelOver(Color background, Color foreground) {
  return compositeOver(
    background,
    foreground.withValues(alpha: 1),
    foreground.a,
  );
}

/// The color that was under [observed] before [overlay] was painted over it
/// at [opacity]. Used to undo the legibility layer itself when sampling.
Color removeOverlay(Color observed, Color overlay, double opacity) {
  if (opacity <= 0) return observed;
  final double keep = 1 - opacity;
  double channel(double seen, double painted) {
    return ((seen - painted * opacity) / keep).clamp(0.0, 1.0);
  }

  return Color.from(
    alpha: 1,
    red: channel(observed.r, overlay.r),
    green: channel(observed.g, overlay.g),
    blue: channel(observed.b, overlay.b),
  );
}

/// The contrast [foreground] gets against the worst of [backgrounds] after
/// [overlay] at [opacity], ignoring the [sampleOutlierFraction] worst samples.
double worstCaseContrast({
  required Color foreground,
  required List<Color> backgrounds,
  required Color overlay,
  required double opacity,
}) {
  return _worstRatio(<double>[
    for (final Color background in backgrounds)
      _labelContrast(foreground, compositeOver(background, overlay, opacity)),
  ]);
}

/// The worst of [labels] (several colors on one element) under one overlay.
double _worstContrastOfLabels({
  required List<Color> labels,
  required List<Color> backgrounds,
  required Color overlay,
  required double opacity,
}) {
  double worst = double.infinity;
  for (final Color label in labels) {
    worst = math.min(
      worst,
      worstCaseContrast(
        foreground: label,
        backgrounds: backgrounds,
        overlay: overlay,
        opacity: opacity,
      ),
    );
  }
  return worst;
}

// The contrast at the [sampleOutlierFraction] percentile from the bottom:
// the worst case, ignoring antialiased edges and the rim.
double _worstRatio(List<double> ratios) {
  ratios.sort();
  final int outliers = (ratios.length * sampleOutlierFraction).floor();
  return ratios[math.min(outliers, ratios.length - 1)];
}

double _labelContrast(Color foreground, Color seenBackground) {
  return contrastRatio(
    relativeLuminance(labelOver(seenBackground, foreground)),
    relativeLuminance(seenBackground),
  );
}

/// How a glass element keeps its label readable: which foreground, and how
/// much of a dimming (dark) or lifting (light) overlay goes under the label.
@immutable
class LegibilityPlan {
  /// Creates a plan.
  const LegibilityPlan({
    required this.foreground,
    required this.overlayColor,
    required this.overlayOpacity,
    required this.expectedContrast,
  });

  /// No overlay and the light foreground: what glass looks like before it has
  /// been sampled, or with legibility turned off.
  static const LegibilityPlan none = LegibilityPlan(
    foreground: lightForeground,
    overlayColor: darkeningOverlay,
    overlayOpacity: 0,
    expectedContrast: 0,
  );

  /// The label color.
  final Color foreground;

  /// Black (dim) or white (lift).
  final Color overlayColor;

  /// 0 to 1.
  final double overlayOpacity;

  /// The worst-case contrast the plan reaches on the samples it was made
  /// from. Can be below target when the overlay hit its maximum.
  final double expectedContrast;

  /// Whether the label is the dark one.
  bool get usesDarkForeground => foreground == darkForeground;

  /// Whether this is [none]: nothing sampled or planned yet.
  bool get isInitial => this == none;

  @override
  bool operator ==(Object other) {
    return other is LegibilityPlan &&
        other.foreground == foreground &&
        other.overlayColor == overlayColor &&
        other.overlayOpacity == overlayOpacity &&
        other.expectedContrast == expectedContrast;
  }

  @override
  int get hashCode =>
      Object.hash(foreground, overlayColor, overlayOpacity, expectedContrast);

  @override
  String toString() {
    return 'LegibilityPlan(foreground: $foreground, overlay: $overlayColor '
        '@ ${overlayOpacity.toStringAsFixed(2)}, contrast: '
        '${expectedContrast.toStringAsFixed(2)})';
  }
}

/// Finds the least overlay that gets [foreground] to [target] against
/// [backgrounds], up to [maximumOpacity]; overlay is black for a light
/// foreground and white for a dark one.
LegibilityPlan _planFor({
  required Color foreground,
  required List<Color> backgrounds,
  required double target,
  required double minimumOpacity,
  required double maximumOpacity,
}) {
  final Color overlay = overlayFor(foreground);
  double contrastAt(double opacity) => worstCaseContrast(
    foreground: foreground,
    backgrounds: backgrounds,
    overlay: overlay,
    opacity: opacity,
  );

  final double contrastAtMinimum = contrastAt(minimumOpacity);
  if (contrastAtMinimum >= target) {
    return LegibilityPlan(
      foreground: foreground,
      overlayColor: overlay,
      overlayOpacity: minimumOpacity,
      expectedContrast: contrastAtMinimum,
    );
  }
  final double contrastAtMaximum = contrastAt(maximumOpacity);
  if (contrastAtMaximum < target) {
    return LegibilityPlan(
      foreground: foreground,
      overlayColor: overlay,
      overlayOpacity: maximumOpacity,
      expectedContrast: contrastAtMaximum,
    );
  }
  double low = minimumOpacity;
  double high = maximumOpacity;
  for (int step = 0; step < _overlaySearchSteps; step++) {
    final double middle = (low + high) / 2;
    if (contrastAt(middle) >= target) {
      high = middle;
      continue;
    }
    low = middle;
  }
  return LegibilityPlan(
    foreground: foreground,
    overlayColor: overlay,
    overlayOpacity: high,
    expectedContrast: contrastAt(high),
  );
}

/// The legibility plan for a label over [backgrounds] (the glass as sampled,
/// without any legibility overlay).
///
/// With [fixedForeground] the label color is the developer's and only the
/// overlay is chosen. Otherwise the light and the dark foreground are both
/// tried and the one needing less overlay wins; [previous] keeps its side
/// unless switching saves at least [foregroundSwitchHysteresis].
/// [frosted] (Reduce Transparency, Increase Contrast) starts the overlay at
/// [frostedOverlayOpacity].
LegibilityPlan planLegibility({
  required List<Color> backgrounds,
  double target = textContrastTarget,
  Color? fixedForeground,
  LegibilityPlan? previous,
  bool frosted = false,
}) {
  if (backgrounds.isEmpty) return previous ?? LegibilityPlan.none;
  final _OpacityRange range = _OpacityRange.of(frosted: frosted);
  LegibilityPlan planWith(Color foreground) => _planFor(
    foreground: foreground,
    backgrounds: backgrounds,
    target: target,
    minimumOpacity: range.minimum,
    maximumOpacity: range.maximum,
  );

  if (fixedForeground != null) return planWith(fixedForeground);
  return _chooseSide(
    light: planWith(lightForeground),
    dark: planWith(darkForeground),
    target: target,
    previous: previous,
  );
}

// The overlay opacities a plan may use: from none (or the frost) up to the
// cap for its kind of glass.
class _OpacityRange {
  const _OpacityRange(this.minimum, this.maximum);

  factory _OpacityRange.of({required bool frosted}) {
    if (frosted) {
      return const _OpacityRange(
        frostedOverlayOpacity,
        frostedMaximumOverlayOpacity,
      );
    }
    return const _OpacityRange(0, maximumOverlayOpacity);
  }

  final double minimum;
  final double maximum;
}

// Between the plan with a light label and the one with a dark label: the
// one that reaches [target]; if both do, the cheaper (with hysteresis); if
// neither does, the one that gets further.
LegibilityPlan _chooseSide({
  required LegibilityPlan light,
  required LegibilityPlan dark,
  required double target,
  required LegibilityPlan? previous,
}) {
  final bool lightReaches = light.expectedContrast >= target;
  final bool darkReaches = dark.expectedContrast >= target;
  if (lightReaches != darkReaches) return lightReaches ? light : dark;
  if (!lightReaches) {
    return light.expectedContrast >= dark.expectedContrast ? light : dark;
  }
  return _cheaperWithHysteresis(light: light, dark: dark, previous: previous);
}

// The plan needing less overlay, unless the side [previous] used is within
// [foregroundSwitchHysteresis] of it: then that side, so a label doesn't
// flicker between light and dark on noise.
LegibilityPlan _cheaperWithHysteresis({
  required LegibilityPlan light,
  required LegibilityPlan dark,
  required LegibilityPlan? previous,
}) {
  final LegibilityPlan cheaper = light.overlayOpacity <= dark.overlayOpacity
      ? light
      : dark;
  if (previous == null || previous.isInitial) return cheaper;
  final LegibilityPlan sameSide = previous.usesDarkForeground ? dark : light;
  if (sameSide.overlayOpacity - cheaper.overlayOpacity <
      foregroundSwitchHysteresis) {
    return sameSide;
  }
  return cheaper;
}

/// The legibility plan for an element whose labels don't all share one
/// color: [developerColors] are labels the developer colored (they keep
/// their color), and when [hasFreeLabels] the other labels take the plan's
/// foreground. One overlay serves them all, so the plan picks the free
/// labels' color and the overlay side and amount that bring the worst of
/// every color present to [target]. Free labels a theme fades on the way to
/// the glyph are planned as drawn, at [freeLabelStrength] of the plan's
/// foreground. Without developer colors or fading this is [planLegibility].
LegibilityPlan planLabels({
  required List<Color> backgrounds,
  double target = textContrastTarget,
  Color? fixedForeground,
  List<Color> developerColors = const <Color>[],
  bool hasFreeLabels = true,
  double freeLabelStrength = 1,
  LegibilityPlan? previous,
  bool frosted = false,
}) {
  final bool freeLabelsFaded = hasFreeLabels && freeLabelStrength < 1;
  if (developerColors.isEmpty && !freeLabelsFaded) {
    return planLegibility(
      backgrounds: backgrounds,
      target: target,
      fixedForeground: fixedForeground,
      previous: previous,
      frosted: frosted,
    );
  }
  if (backgrounds.isEmpty) return previous ?? LegibilityPlan.none;
  final List<Color> freeColors = _freeLabelCandidates(
    fixedForeground: fixedForeground,
    hasFreeLabels: hasFreeLabels,
    previous: previous,
  );
  LegibilityPlan planWith(Color freeColor) => _planSharedOverlay(
    labels: <Color>[
      ...developerColors,
      if (hasFreeLabels)
        freeColor.withValues(alpha: freeColor.a * freeLabelStrength),
    ],
    freeColor: freeColor,
    backgrounds: backgrounds,
    target: target,
    frosted: frosted,
  );
  if (freeColors.length == 1) return planWith(freeColors.single);
  return _chooseSide(
    light: planWith(lightForeground),
    dark: planWith(darkForeground),
    target: target,
    previous: previous,
  );
}

// The colors the labels without a developer color can take.
List<Color> _freeLabelCandidates({
  required Color? fixedForeground,
  required bool hasFreeLabels,
  required LegibilityPlan? previous,
}) {
  if (fixedForeground != null) return <Color>[fixedForeground];
  if (hasFreeLabels) return const <Color>[lightForeground, darkForeground];
  return <Color>[previous?.foreground ?? lightForeground];
}

// The least overlay (either side) that brings every color in [labels] to
// [target]; when none does, the overlay that gets the worst label furthest.
LegibilityPlan _planSharedOverlay({
  required List<Color> labels,
  required Color freeColor,
  required List<Color> backgrounds,
  required double target,
  required bool frosted,
}) {
  final _OpacityRange range = _OpacityRange.of(frosted: frosted);
  final List<Color> overlays = frosted
      ? <Color>[overlayFor(freeColor)]
      : const <Color>[darkeningOverlay, lighteningOverlay];
  LegibilityPlan? cheapestReaching;
  LegibilityPlan? furthest;
  for (final Color overlay in overlays) {
    for (
      double opacity = range.minimum;
      opacity <= range.maximum + _sharedOverlayScanStep / 2;
      opacity += _sharedOverlayScanStep
    ) {
      final double clampedOpacity = math.min(opacity, range.maximum);
      final LegibilityPlan plan = LegibilityPlan(
        foreground: freeColor,
        overlayColor: overlay,
        overlayOpacity: clampedOpacity,
        expectedContrast: _worstContrastOfLabels(
          labels: labels,
          backgrounds: backgrounds,
          overlay: overlay,
          opacity: clampedOpacity,
        ),
      );
      if (furthest == null ||
          plan.expectedContrast > furthest.expectedContrast) {
        furthest = plan;
      }
      if (plan.expectedContrast < target) continue;
      if (cheapestReaching == null ||
          plan.overlayOpacity < cheapestReaching.overlayOpacity) {
        cheapestReaching = plan;
      }
      break;
    }
  }
  return cheapestReaching ?? furthest!;
}

/// The dimmest a disabled label is ever drawn (also the dim used when
/// legibility is off).
const double minimumDisabledLabelOpacity = 0.45;

/// The step the disabled-label search takes from
/// [minimumDisabledLabelOpacity] up.
const double disabledLabelOpacityStep = 0.05;

/// How opaque a disabled label can be drawn while still reaching [target]
/// against [backgrounds] seen through [plan]'s overlay: the lowest opacity
/// from [minimumDisabledLabelOpacity] up that reaches it, or 1. [target]
/// defaults to the disabled floor plus the planning margin, as everywhere
/// else. The dim
/// applies to every label of the element, so [developerColors] (labels the
/// developer colored) must reach it too.
double disabledLabelOpacity({
  required LegibilityPlan plan,
  required List<Color> backgrounds,
  double target = disabledContrastTarget + contrastTargetMargin,
  List<Color> developerColors = const <Color>[],
}) {
  if (backgrounds.isEmpty) return 1;
  final List<Color> seen = <Color>[
    for (final Color background in backgrounds)
      compositeOver(background, plan.overlayColor, plan.overlayOpacity),
  ];
  for (
    double opacity = minimumDisabledLabelOpacity;
    opacity < 1;
    opacity += disabledLabelOpacityStep
  ) {
    double worst = double.infinity;
    for (final Color label in <Color>[plan.foreground, ...developerColors]) {
      final Color dimmed = label.withValues(alpha: label.a * opacity);
      worst = math.min(
        worst,
        _worstRatio(<double>[
          for (final Color background in seen)
            _labelContrast(dimmed, background),
        ]),
      );
    }
    if (worst >= target) return opacity;
  }
  return 1;
}
