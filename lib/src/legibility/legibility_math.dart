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
/// on the screen, where sampling differs a little.
const double contrastTargetMargin = 0.35;

/// The light foreground used over dark glass: white, slightly translucent,
/// so it takes a little of the glass's color the way Apple's vibrant labels
/// do instead of sitting on it as flat paint. One step off pure white on
/// purpose: [isLayerForeground] tells the layer's labels from the
/// developer's by exact color, and pure white is a common developer choice.
const Color lightForeground = Color(0xF0FEFEFE);

/// The dark foreground used over light glass: iOS's label color at about
/// three quarters opacity. Flat near-black on glass reads as harsh; the
/// legibility layer still aims for the contrast floor with it.
const Color darkForeground = Color(0xC21C1C1E);

/// At half opacity the supplied color carries at least as much weight as
/// what it covers. The renderer can still dilute it in the material.
const double paintOpacity = 0.5;

/// Choose one side for text and icons before the glass is sampled. The
/// backing still has to meet each label's target on the actual material.
Color? foregroundForTint(final Color? tint) {
  if (tint == null || tint.a < paintOpacity) return null;
  final contrast = _labelContrast(lightForeground, tint);
  return contrast >= largeContrastTarget ? lightForeground : darkForeground;
}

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
const double _half = 0.5;

// The opacity step when several label colors share one overlay, where the
// contrast of the worst label isn't monotonic in the overlay and is scanned.
const double _sharedOverlayScanStep = 0.02;

/// The appearance preference or moving side may cost this much extra
/// overlay, so a label doesn't flicker between light and dark.
const double foregroundSwitchHysteresis = 0.15;

/// Fraction of the darkest/brightest samples ignored as outliers (antialiased
/// glyph edges, the rim).
const double sampleOutlierFraction = 0.05;

/// The overlay that pushes the glass away from [foreground]: lightening for
/// a label that contrasts more with white, darkening otherwise. Decided by
/// the color itself, so a developer's own label color gets the right one.
Color overlayFor(final Color foreground) {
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
bool isLayerForeground(final Color color, {final bool mayBeFaded = false}) {
  if (color == lightForeground || color == darkForeground) return true;
  if (!mayBeFaded) return false;
  return _isDrawnFrom(color, lightForeground) ||
      _isDrawnFrom(color, darkForeground);
}

/// How strongly [color] draws the layer foreground it comes from: 1 when it
/// is that foreground (or isn't one), less when a theme faded it on the way
/// to the glyph (`IconTheme.merge(opacity: 0.5)` gives 0.5).
double layerForegroundStrength(final Color color) {
  for (final Color foreground in const <Color>[
    lightForeground,
    darkForeground,
  ]) {
    if (_isDrawnFrom(color, foreground)) return color.a / foreground.a;
  }
  return 1;
}

bool _isDrawnFrom(final Color color, final Color foreground) {
  const int rgbMask = 0x00FFFFFF;
  final bool sameColor =
      (color.toARGB32() & rgbMask) == (foreground.toARGB32() & rgbMask);
  return sameColor && color.a <= foreground.a;
}

/// Strengthens inherited ink before introducing a new backing.
LegibilityPlan planFirmInk({
  required final bool dark,
  required final double target,
  required final double Function(Color) bareContrast,
  required final LegibilityPlan Function(Color) film,
}) {
  final soft = dark ? darkForeground : lightForeground;
  final extreme = dark ? darkeningOverlay : lighteningOverlay;
  final solid = soft.withValues(alpha: 1);
  Color ink = soft;
  if (bareContrast(soft) < target) {
    final solidContrast = bareContrast(solid);
    final from = solidContrast >= target ? soft : solid;
    final to = solidContrast >= target ? solid : extreme;
    if (bareContrast(to) < target) return film(extreme);
    double low = 0;
    double high = 1;
    for (var i = 0; i < _overlaySearchSteps; i++) {
      final middle = (low + high) * _half;
      if (bareContrast(Color.lerp(from, to, middle)!) >= target) {
        high = middle;
      } else {
        low = middle;
      }
    }
    ink = Color.lerp(from, to, high)!;
  }
  return LegibilityPlan(
    foreground: ink,
    overlayColor: dark ? lighteningOverlay : darkeningOverlay,
    overlayOpacity: 0,
    expectedContrast: bareContrast(ink),
  );
}

/// What a label of color [foreground] (which may be translucent) looks
/// like over [background].
Color labelOver(final Color background, final Color foreground) {
  return compositeOver(
    background,
    foreground.withValues(alpha: 1),
    foreground.a,
  );
}

/// The color that was under [observed] before [overlay] was painted over it
/// at [opacity]. Used to undo the legibility layer itself when sampling.
Color removeOverlay(
  final Color observed,
  final Color overlay,
  final double opacity,
) {
  if (opacity <= 0) return observed;
  final double keep = 1 - opacity;
  double channel(final double seen, final double painted) {
    const double minimumChannel = 0;
    const double maximumChannel = 1;
    return ((seen - painted * opacity) / keep).clamp(
      minimumChannel,
      maximumChannel,
    );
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
  required final Color foreground,
  required final List<Color> backgrounds,
  required final Color overlay,
  required final double opacity,
  final Iterable<List<Color>> additionalRings = const <List<Color>>[],
}) {
  // Pooling four labels would allow one of them to lose up to 20% of
  // its ring to the shared 5% outlier allowance.
  double percentile(final List<Color> ring) => _worstRatio(<double>[
    for (final Color background in ring)
      _labelContrast(foreground, compositeOver(background, overlay, opacity)),
  ]);
  double worst = percentile(backgrounds);
  for (final List<Color> ring in additionalRings) {
    worst = math.min(worst, percentile(ring));
  }
  return worst;
}

/// The worst of [labels] (several colors on one element) under one overlay.
double _worstContrastOfLabels({
  required final List<Color> labels,
  required final List<Color> backgrounds,
  final Iterable<List<Color>> additionalRings = const <List<Color>>[],
  required final Color overlay,
  required final double opacity,
}) {
  double worst = double.infinity;
  for (final Color label in labels) {
    worst = math.min(
      worst,
      worstCaseContrast(
        foreground: label,
        backgrounds: backgrounds,
        additionalRings: additionalRings,
        overlay: overlay,
        opacity: opacity,
      ),
    );
  }
  return worst;
}

// The contrast at the [sampleOutlierFraction] percentile from the bottom:
// the worst case, ignoring antialiased edges and the rim.
double _worstRatio(final List<double> ratios) {
  ratios.sort();
  final int outliers = (ratios.length * sampleOutlierFraction).floor();
  return ratios[math.min(outliers, ratios.length - 1)];
}

double _labelContrast(final Color foreground, final Color seenBackground) {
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

  /// Black (dim), white (lift), or the protected tint during entry.
  final Color overlayColor;

  /// 0 to 1.
  final double overlayOpacity;

  /// The worst-case contrast the plan reaches on the samples it was made
  /// from. Can be below target when the overlay hit its maximum.
  final double expectedContrast;

  /// Whether the label is on the dark side, including its firmer shades.
  bool get usesDarkForeground =>
      foreground.a >= darkForeground.a &&
      foreground.r <= darkForeground.r &&
      foreground.g <= darkForeground.g &&
      foreground.b <= darkForeground.b;

  /// Whether this is [none]: nothing sampled or planned yet.
  bool get isInitial => this == none;

  @override
  bool operator ==(final Object other) {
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
    const String foregroundPrefix = 'LegibilityPlan(foreground: ';
    const String overlayPrefix = ', overlay: ';
    const String opacityPrefix = ' @ ';
    const String contrastPrefix = ', contrast: ';
    const String close = ')';
    const int precision = 2;
    return '$foregroundPrefix$foreground$overlayPrefix$overlayColor'
        '$opacityPrefix${overlayOpacity.toStringAsFixed(precision)}'
        '$contrastPrefix${expectedContrast.toStringAsFixed(precision)}$close';
  }
}

/// Finds the least overlay that gets [foreground] to [target] against
/// [backgrounds], up to [maximumOpacity]; overlay is black for a light
/// foreground and white for a dark one.
LegibilityPlan _planFor({
  required final Color foreground,
  required final List<Color> backgrounds,
  final Iterable<List<Color>> additionalRings = const <List<Color>>[],
  required final double target,
  required final double minimumOpacity,
  required final double maximumOpacity,
  final Color? paint,
  final List<Color>? inks,
}) {
  final Color overlay = paint ?? overlayFor(foreground);
  double contrastAt(final double opacity) => _worstContrastOfLabels(
    labels: inks ?? [foreground],
    backgrounds: backgrounds,
    additionalRings: additionalRings,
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
    const int endpoints = 2;
    final double middle = (low + high) / endpoints;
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
/// tried. When both pass within [foregroundSwitchHysteresis] of each
/// other, [preferredForeground] takes priority over [previous].
/// [frosted] (Reduce Transparency, Increase Contrast) starts the overlay at
/// [frostedOverlayOpacity].
LegibilityPlan planLegibility({
  required final List<Color> backgrounds,
  final Iterable<List<Color>> additionalRings = const <List<Color>>[],
  final double target = textContrastTarget,
  final Color? fixedForeground,
  final LegibilityPlan? previous,
  final Color? preferredForeground,
  final bool frosted = false,
}) {
  if (backgrounds.isEmpty) return previous ?? LegibilityPlan.none;
  final _OpacityRange range = _OpacityRange.of(frosted: frosted);
  LegibilityPlan planWith(final Color foreground) => _planFor(
    foreground: foreground,
    backgrounds: backgrounds,
    additionalRings: additionalRings,
    target: target,
    minimumOpacity: range.minimum,
    maximumOpacity: range.maximum,
  );

  if (fixedForeground != null) {
    if (_beyondRescue(
      fixedForeground,
      backgrounds: backgrounds,
      additionalRings: additionalRings,
      floor: target - contrastTargetMargin,
      range: range,
    )) {
      return _calm(fixedForeground, backgrounds, additionalRings, range);
    }
    return planWith(fixedForeground);
  }
  return _chooseSide(
    light: planWith(lightForeground),
    dark: planWith(darkForeground),
    preferredForeground: preferredForeground,
    target: target,
    previous: previous,
  );
}

// The overlay opacities a plan may use: from none (or the frost) up to the
// cap for its kind of glass.
class _OpacityRange {
  const _OpacityRange(this.minimum, this.maximum);

  factory _OpacityRange.of({required final bool frosted}) {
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
// Prefer the side reaching the target. Resolve close costs by appearance
// at rest or by prior ink in motion. If neither passes, maximize contrast.
LegibilityPlan _chooseSide({
  required final LegibilityPlan light,
  required final LegibilityPlan dark,
  required final double target,
  required final LegibilityPlan? previous,
  required final Color? preferredForeground,
}) {
  final bool lightReaches = light.expectedContrast >= target;
  final bool darkReaches = dark.expectedContrast >= target;
  if (lightReaches != darkReaches) return lightReaches ? light : dark;
  if (!lightReaches) {
    return light.expectedContrast >= dark.expectedContrast ? light : dark;
  }
  if ((light.overlayOpacity - dark.overlayOpacity).abs() <
      foregroundSwitchHysteresis) {
    if (preferredForeground != null) {
      return preferredForeground == lightForeground ? light : dark;
    }
    if (previous != null && !previous.isInitial) {
      return previous.usesDarkForeground ? dark : light;
    }
  }
  return light.overlayOpacity <= dark.overlayOpacity ? light : dark;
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
  required final List<Color> backgrounds,
  final Iterable<List<Color>> additionalRings = const <List<Color>>[],
  final double target = textContrastTarget,
  final Color? fixedForeground,
  final List<Color> developerColors = const <Color>[],
  final bool hasFreeLabels = true,
  final double freeLabelStrength = 1,
  final LegibilityPlan? previous,
  final Color? preferredForeground,
  final bool frosted = false,
}) {
  final bool freeLabelsFaded = hasFreeLabels && freeLabelStrength < 1;
  if (developerColors.isEmpty && !freeLabelsFaded) {
    return planLegibility(
      backgrounds: backgrounds,
      additionalRings: additionalRings,
      target: target,
      fixedForeground: fixedForeground,
      preferredForeground: preferredForeground,
      previous: previous,
      frosted: frosted,
    );
  }
  if (backgrounds.isEmpty) return previous ?? LegibilityPlan.none;
  final range = _OpacityRange.of(frosted: frosted);
  // An app's color no backing can bring to its floor keeps its color and
  // asks for nothing; the piece's other labels are planned without it.
  final rescuable = <Color>[
    for (final color in developerColors)
      if (!_beyondRescue(
        color,
        backgrounds: backgrounds,
        additionalRings: additionalRings,
        floor: target - contrastTargetMargin,
        range: range,
      ))
        color,
  ];
  if (rescuable.length != developerColors.length) {
    if (rescuable.isEmpty && !freeLabelsFaded) {
      if (!hasFreeLabels) {
        return _calm(
          fixedForeground ?? previous?.foreground ?? lightForeground,
          backgrounds,
          additionalRings,
          range,
          drawn: developerColors,
        );
      }
      return planLegibility(
        backgrounds: backgrounds,
        additionalRings: additionalRings,
        target: target,
        fixedForeground: fixedForeground,
        preferredForeground: preferredForeground,
        previous: previous,
        frosted: frosted,
      );
    }
    return planLabels(
      backgrounds: backgrounds,
      additionalRings: additionalRings,
      target: target,
      fixedForeground: fixedForeground,
      developerColors: rescuable,
      hasFreeLabels: hasFreeLabels,
      freeLabelStrength: freeLabelStrength,
      previous: previous,
      preferredForeground: preferredForeground,
      frosted: frosted,
    );
  }
  final List<Color> freeColors = _freeLabelCandidates(
    fixedForeground: fixedForeground,
    hasFreeLabels: hasFreeLabels,
    previous: previous,
  );
  LegibilityPlan planWith(final Color freeColor) => _planSharedOverlay(
    labels: <Color>[
      ...developerColors,
      if (hasFreeLabels)
        freeColor.withValues(alpha: freeColor.a * freeLabelStrength),
    ],
    freeColor: freeColor,
    backgrounds: backgrounds,
    additionalRings: additionalRings,
    target: target,
    range: _OpacityRange.of(frosted: frosted),
    constrainFrostedSide: frosted && hasFreeLabels,
  );
  if (freeColors.length == 1) return planWith(freeColors.single);
  return _chooseSide(
    light: planWith(lightForeground),
    dark: planWith(darkForeground),
    preferredForeground: preferredForeground,
    target: target,
    previous: previous,
  );
}

// Whether [ink], an app's own color, misses [floor] over [backgrounds] even
// with the most backing either side allows. Covering a photo to go from 3.0
// to 3.1 helps nobody.
bool _beyondRescue(
  final Color ink, {
  required final List<Color> backgrounds,
  required final Iterable<List<Color>> additionalRings,
  required final double floor,
  required final _OpacityRange range,
}) {
  double best = 0;
  for (final overlay in const <Color>[darkeningOverlay, lighteningOverlay]) {
    best = math.max(
      best,
      _worstContrastOfLabels(
        labels: [ink],
        backgrounds: backgrounds,
        additionalRings: additionalRings,
        overlay: overlay,
        opacity: range.maximum,
      ),
    );
    if (best >= floor) return false;
  }
  return true;
}

// The glass as it is: no more backing than its calm look has.
LegibilityPlan _calm(
  final Color ink,
  final List<Color> backgrounds,
  final Iterable<List<Color>> additionalRings,
  final _OpacityRange range, {
  final List<Color>? drawn,
}) {
  final overlay = overlayFor(ink);
  return LegibilityPlan(
    foreground: ink,
    overlayColor: overlay,
    overlayOpacity: range.minimum,
    // What the labels give as drawn, the app's colors when they're all
    // there is.
    expectedContrast: _worstContrastOfLabels(
      labels: drawn ?? [ink],
      backgrounds: backgrounds,
      additionalRings: additionalRings,
      overlay: overlay,
      opacity: range.minimum,
    ),
  );
}

const int _shadeSteps = 20;

const String _beyondRescueMessage =
    'molten_glass: the label color {ink} over glass around {glass} reaches '
    '{best}:1 with the most backing, under the {floor}:1 it needs, so the '
    'glass leaves it as it is.';
const String _shadeMessage = ' {ink} would read with no backing.';
const String _inkSlot = '{ink}';
const String _glassSlot = '{glass}';
const String _bestSlot = '{best}';
const String _floorSlot = '{floor}';
const int _ratioDecimals = 2;
const String _hexPrefix = '#';
const String _hexPad = '0';
const int _hexRadix = 16;
const int _argbDigits = 8;
const int _alphaDigits = 2;

/// For a debug build: when [ink], an app's own color, can't reach [floor]
/// over [backgrounds] with any backing, which color, over what, how far it
/// gets and the nearest shade that reads without backing. Null otherwise.
String? describeBeyondRescue({
  required final Color ink,
  required final List<Color> backgrounds,
  final Iterable<List<Color>> additionalRings = const <List<Color>>[],
  required final double floor,
  final bool frosted = false,
}) {
  final range = _OpacityRange.of(frosted: frosted);
  if (backgrounds.isEmpty ||
      !_beyondRescue(
        ink,
        backgrounds: backgrounds,
        additionalRings: additionalRings,
        floor: floor,
        range: range,
      )) {
    return null;
  }
  String hex(final Color color) =>
      _hexPrefix +
      color
          .toARGB32()
          .toRadixString(_hexRadix)
          .padLeft(_argbDigits, _hexPad)
          .substring(_alphaDigits);
  double best = 0;
  for (final overlay in const <Color>[darkeningOverlay, lighteningOverlay]) {
    best = math.max(
      best,
      _worstContrastOfLabels(
        labels: [ink],
        backgrounds: backgrounds,
        additionalRings: additionalRings,
        overlay: overlay,
        opacity: range.maximum,
      ),
    );
  }
  final mean = backgrounds.reduce(
    (final a, final b) => Color.lerp(a, b, _half)!,
  );
  Color? works;
  for (int step = 1; step <= _shadeSteps && works == null; step++) {
    for (final toward in const <Color>[opaqueBlack, opaqueWhite]) {
      final shade = Color.lerp(ink, toward, step / _shadeSteps)!;
      final reaches = _worstContrastOfLabels(
        labels: [shade],
        backgrounds: backgrounds,
        additionalRings: additionalRings,
        overlay: overlayFor(shade),
        opacity: range.minimum,
      );
      if (reaches >= floor) {
        works = shade;
        break;
      }
    }
  }
  final said = _beyondRescueMessage
      .replaceAll(_inkSlot, hex(ink))
      .replaceAll(_glassSlot, hex(mean))
      .replaceAll(_bestSlot, best.toStringAsFixed(_ratioDecimals))
      .replaceAll(_floorSlot, floor.toStringAsFixed(1));
  if (works == null) return said;
  return said + _shadeMessage.replaceAll(_inkSlot, hex(works));
}

// The colors the labels without a developer color can take.
List<Color> _freeLabelCandidates({
  required final Color? fixedForeground,
  required final bool hasFreeLabels,
  required final LegibilityPlan? previous,
}) {
  if (fixedForeground != null) return <Color>[fixedForeground];
  if (hasFreeLabels) return const <Color>[lightForeground, darkForeground];
  return <Color>[previous?.foreground ?? lightForeground];
}

/// Spend the remaining paint before adding shade. Keep a measurable
/// fraction of the material for the next inverse composite.
LegibilityPlan paintForContrast({
  required final Color tint,
  required final Color foreground,
  required final List<Color> inks,
  required final List<Color> backgrounds,
  final Iterable<List<Color>> additionalRings = const [],
  required final double target,
  required final bool frosted,
  required final bool waiting,
  final bool measured = false,
}) {
  const coverage = 0.9;
  final paint = tint.withValues(alpha: 1);
  // Gray paint would remove color borrowed from the map. Keep the
  // less opaque neutral correction where there is no hue to restore.
  const neutralSpread = 0.02;
  final spread =
      math.max(paint.r, math.max(paint.g, paint.b)) -
      math.min(paint.r, math.min(paint.g, paint.b));
  final shield = waiting || frosted;
  final double limit = !shield && spread < neutralSpread ? 0 : coverage;
  // Do not spend black or white just to gain the sampling margin when
  // the solid paint itself clears the floor (e.g. a light icon on red).
  const rounding = 0.1;
  final floor = target - contrastTargetMargin;
  final paintTarget =
      measured &&
          !shield &&
          limit > 0 &&
          inks.every(
            (final ink) => _labelContrast(ink, paint) >= floor + rounding,
          )
      ? floor + rounding
      : target;
  final initial = _planFor(
    foreground: foreground,
    inks: inks,
    backgrounds: backgrounds,
    additionalRings: additionalRings,
    target: paintTarget,
    minimumOpacity: shield ? coverage : 0,
    maximumOpacity: limit,
    paint: paint,
  );
  if (initial.expectedContrast >= paintTarget) return initial;
  final coat = paint.withValues(alpha: initial.overlayOpacity);
  List<Color> painted(final List<Color> ring) => [
    for (final color in ring) Color.alphaBlend(coat, color),
  ];
  final correction = tintCorrection(
    inks: inks,
    backgrounds: painted(backgrounds),
    additionalRings: additionalRings.map(painted).toList(),
    target: target,
    frosted: frosted,
  );
  final combined = Color.alphaBlend(
    correction.overlayColor.withValues(alpha: correction.overlayOpacity),
    coat,
  );
  return LegibilityPlan(
    foreground: foreground,
    overlayColor: combined.withValues(alpha: 1),
    overlayOpacity: combined.a,
    expectedContrast: correction.expectedContrast,
  );
}

/// The tint supplies the frost itself. Only the ceiling applies to the
/// correction, otherwise an already readable tint would open black or white.
LegibilityPlan tintCorrection({
  required final List<Color> inks,
  final Iterable<List<Color>> additionalRings = const [],
  required final List<Color> backgrounds,
  required final double target,
  required final bool frosted,
}) {
  final limit = frosted ? frostedMaximumOverlayOpacity : maximumOverlayOpacity;
  if (inks.length == 1) {
    return _planFor(
      foreground: inks.single,
      additionalRings: additionalRings,
      backgrounds: backgrounds,
      target: target,
      minimumOpacity: 0,
      maximumOpacity: limit,
    );
  }
  return _planSharedOverlay(
    labels: inks,
    freeColor: inks.first,
    additionalRings: additionalRings,
    backgrounds: backgrounds,
    target: target,
    range: _OpacityRange(0, limit),
    constrainFrostedSide: false,
  );
}

// The least overlay (either side) that brings every color in [labels] to
// [target]; when none does, the overlay that gets the worst label furthest.
LegibilityPlan _planSharedOverlay({
  required final List<Color> labels,
  required final Color freeColor,
  required final List<Color> backgrounds,
  final Iterable<List<Color>> additionalRings = const <List<Color>>[],
  required final double target,
  required final _OpacityRange range,
  required final bool constrainFrostedSide,
}) {
  final List<Color> overlays = constrainFrostedSide
      ? <Color>[overlayFor(freeColor)]
      : const <Color>[darkeningOverlay, lighteningOverlay];
  LegibilityPlan? cheapestReaching;
  LegibilityPlan? furthest;
  const double halfStepFraction = 0.5;
  for (final Color overlay in overlays) {
    for (
      double opacity = range.minimum;
      opacity <= range.maximum + _sharedOverlayScanStep * halfStepFraction;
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
          additionalRings: additionalRings,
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
  required final LegibilityPlan plan,
  required final List<Color> backgrounds,
  final double target = disabledContrastTarget + contrastTargetMargin,
  final List<Color> developerColors = const <Color>[],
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
