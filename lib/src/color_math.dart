import 'dart:math' as math;
import 'dart:ui';

/// Opaque white, the light end every overlay and highlight mixes from.
const Color opaqueWhite = Color(0xFFFFFFFF);

/// Opaque black, the dark end every overlay and shadow mixes from.
const Color opaqueBlack = Color(0xFF000000);

// The sRGB transfer function, as WCAG 2.2 defines relative luminance.
const double _linearSegmentEnd = 0.04045;
const double _linearSegmentSlope = 12.92;
const double _gammaOffset = 0.055;
const double _gamma = 2.4;

// The flare term of the WCAG contrast ratio.
const double _contrastFlare = 0.05;

/// The red weight of relative luminance (Rec. 709, as WCAG uses it); also
/// the basis of the imitation's luminance-preserving saturation matrix.
const double luminanceRedWeight = 0.2126;

/// The green weight of relative luminance.
const double luminanceGreenWeight = 0.7152;

/// The blue weight of relative luminance.
const double luminanceBlueWeight = 0.0722;

/// The relative luminance of an sRGB channel value in 0..1, linearized.
double _linearize(final double channel) {
  if (channel <= _linearSegmentEnd) return channel / _linearSegmentSlope;
  return math
      .pow((channel + _gammaOffset) / (1 + _gammaOffset), _gamma)
      .toDouble();
}

/// WCAG relative luminance of [color] (alpha ignored).
double relativeLuminance(final Color color) {
  return luminanceRedWeight * _linearize(color.r) +
      luminanceGreenWeight * _linearize(color.g) +
      luminanceBlueWeight * _linearize(color.b);
}

/// WCAG contrast ratio between two relative luminances, 1 to 21.
double contrastRatio(
  final double firstLuminance,
  final double secondLuminance,
) {
  final double lighter = math.max(firstLuminance, secondLuminance);
  final double darker = math.min(firstLuminance, secondLuminance);
  return (lighter + _contrastFlare) / (darker + _contrastFlare);
}

/// [base] with [overlay] composited over it at [opacity], in sRGB, the way
/// an overlay is painted.
Color compositeOver(
  final Color base,
  final Color overlay,
  final double opacity,
) {
  return Color.from(
    alpha: 1,
    red: base.r + (overlay.r - base.r) * opacity,
    green: base.g + (overlay.g - base.g) * opacity,
    blue: base.b + (overlay.b - base.b) * opacity,
  );
}
