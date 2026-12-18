import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../color_math.dart';
import '../glass_style.dart';

/// The smallest scale the refraction band may use, so tiny shapes don't pull
/// content from absurdly far away.
const double minimumRefractionScale = 0.55;

// Color-matrix offsets are in 0..255 channel units; colors here are 0..1.
const double _channelUnits = 255;

// A 5x4 color matrix: four entries per row for the channels, then the offset.
const int _matrixRowLength = 5;
const int _matrixOffsetColumn = 4;

// The soft edge light is dimmer on the shaded side than the rim is.
const double _edgeGlowShadeFactor = 0.55;

// A Gaussian blur reads this many sigmas out before its weight is negligible.
const double _blurExtentInSigmas = 3;

/// The numbers that make the Flutter imitation read as Apple's glass, one set
/// per [GlassStyle]. Tuned by eye on the example screen, then compared side
/// by side with Apple's glass on the iOS simulator.
@immutable
class GlassImitationAppearance {
  /// Creates a set of imitation parameters.
  const GlassImitationAppearance({
    required this.backdropBlurSigma,
    required this.backdropSaturation,
    required this.backdropBrightnessOffset,
    required this.baseFillColor,
    required this.topSheenOpacity,
    required this.tintStrength,
    required this.refractionBandWidth,
    required this.refractionStrength,
    required this.refractionBlurSigma,
    required this.edgeGlowOpacity,
    required this.edgeGlowWidth,
    required this.edgeGlowBlurSigma,
    required this.rimLightOpacity,
    required this.rimShadeOpacity,
    required this.rimWidth,
    required this.shadowOpacity,
    required this.shadowBlurSigma,
    required this.pressHighlightOpacity,
  });

  /// Blur applied to what is behind the glass.
  final double backdropBlurSigma;

  /// Saturation boost of what is behind (1 keeps it unchanged).
  final double backdropSaturation;

  /// Brightness added to what is behind, in 0..255 channel units.
  final double backdropBrightnessOffset;

  /// The milky layer the glass adds on top of the blurred backdrop.
  final Color baseFillColor;

  /// Opacity of the light falling on the top half of the glass.
  final double topSheenOpacity;

  /// How much of a tint's own opacity is applied as colored glass.
  final double tintStrength;

  /// Width of the band along the edge where the backdrop is bent inward.
  final double refractionBandWidth;

  /// How far, in multiples of [refractionBandWidth], the edge band reaches out
  /// for the content it shows.
  final double refractionStrength;

  /// Blur inside the refraction band.
  final double refractionBlurSigma;

  /// Opacity of the soft light along the inside of the edge (glass thickness).
  final double edgeGlowOpacity;

  /// Width of that soft edge light.
  final double edgeGlowWidth;

  /// Softness of that edge light.
  final double edgeGlowBlurSigma;

  /// Opacity of the specular rim where the light hits (top left).
  final double rimLightOpacity;

  /// Opacity of the rim on the far side (bottom right).
  final double rimShadeOpacity;

  /// Width of the specular rim.
  final double rimWidth;

  /// Opacity of the soft shadow around the glass.
  final double shadowOpacity;

  /// Softness of that shadow.
  final double shadowBlurSigma;

  /// Extra brightness while an interactive element is pressed.
  final double pressHighlightOpacity;

  /// Apple's regular glass: frosted, a little milky and a little calmer
  /// than what is behind it.
  static const GlassImitationAppearance regular = GlassImitationAppearance(
    backdropBlurSigma: 9,
    // Below 1: what's behind reads calmer inside the glass than outside, as
    // Apple's material does. Above 1, busy content turns neon.
    backdropSaturation: 0.9,
    backdropBrightnessOffset: 10,
    baseFillColor: Color(0x40FFFFFF),
    topSheenOpacity: 0.1,
    tintStrength: 0.62,
    refractionBandWidth: 9,
    refractionStrength: 1.2,
    refractionBlurSigma: 3,
    edgeGlowOpacity: 0.3,
    edgeGlowWidth: 5,
    edgeGlowBlurSigma: 3,
    rimLightOpacity: 0.7,
    rimShadeOpacity: 0.35,
    rimWidth: 1.2,
    shadowOpacity: 0.12,
    shadowBlurSigma: 9,
    pressHighlightOpacity: 0.16,
  );

  /// Apple's clear glass: barely blurred, the content behind stays readable.
  static const GlassImitationAppearance clear = GlassImitationAppearance(
    backdropBlurSigma: 2,
    backdropSaturation: 0.95,
    backdropBrightnessOffset: 4,
    baseFillColor: Color(0x14FFFFFF),
    topSheenOpacity: 0.07,
    tintStrength: 0.38,
    refractionBandWidth: 10,
    refractionStrength: 1.3,
    refractionBlurSigma: 0.8,
    edgeGlowOpacity: 0.28,
    edgeGlowWidth: 4,
    edgeGlowBlurSigma: 2.5,
    rimLightOpacity: 0.65,
    rimShadeOpacity: 0.3,
    rimWidth: 1.1,
    shadowOpacity: 0.08,
    shadowBlurSigma: 8,
    pressHighlightOpacity: 0.12,
  );

  /// The tint as painted above the milky fill, before sheen and edge light.
  Color tintColor(Color tint) {
    return tint.withValues(alpha: tint.a * tintStrength);
  }

  /// How this glass shows a flat [backdrop] after the color filter, fill
  /// and tint. An even backdrop needs no spatial blur or refraction.
  Color glassColorOver(Color backdrop, {Color? tint}) {
    final List<double> matrix = saturationMatrix(
      backdropSaturation,
      backdropBrightnessOffset,
    );
    double channel(int row) {
      final int start = row * _matrixRowLength;
      final double value =
          matrix[start] * backdrop.r +
          matrix[start + 1] * backdrop.g +
          matrix[start + 2] * backdrop.b +
          matrix[start + _matrixOffsetColumn] / _channelUnits;
      return value.clamp(0.0, 1.0);
    }

    final Color lifted = Color.from(
      alpha: 1,
      red: channel(0),
      green: channel(1),
      blue: channel(2),
    );
    final Color filled = compositeOver(
      lifted,
      baseFillColor.withValues(alpha: 1),
      baseFillColor.a,
    );
    if (tint == null) return filled;
    final Color overlay = tintColor(tint);
    return compositeOver(filled, overlay.withValues(alpha: 1), overlay.a);
  }

  /// The soft edge light's opacity on the shaded side (bottom right).
  double get edgeGlowShadeOpacity => edgeGlowOpacity * _edgeGlowShadeFactor;

  /// How this glass shows a flat [backdrop] within its edge glow, the band
  /// a label close to the edge sits in. Estimate the dimmer background and
  /// the bright side with the top sheen.
  List<Color> glassColorsNearEdgeOver(Color backdrop, {Color? tint}) {
    final Color glass = glassColorOver(backdrop, tint: tint);
    // Allow for the glow to fade before it reaches the glyphs. A dark tint
    // can make the unlit body much darker than the shaded edge.
    final double lowerGlow = tint == null || tint.a == 0
        ? edgeGlowShadeOpacity
        : 0;
    return <Color>[
      compositeOver(glass, opaqueWhite, lowerGlow),
      compositeOver(glass, opaqueWhite, edgeGlowOpacity + topSheenOpacity),
    ];
  }

  /// How far the edge band reaches into the glass, in logical pixels.
  double get refractionReach => refractionBandWidth * refractionStrength;

  /// The scale the edge band shrinks the backdrop by, toward the center, on
  /// an element [halfSize] across from center to edge along one axis.
  double refractionScaleFor(double halfSize) {
    return (1 - refractionReach / halfSize).clamp(minimumRefractionScale, 1.0);
  }

  /// How far outside the glass its backdrop is read from, in logical
  /// pixels: the body's blur, or the edge band's farthest pull plus its blur,
  /// whichever is further. The band pulls farthest on the smallest element
  /// whose scale reaches [minimumRefractionScale].
  double get backdropReachOutside {
    // A band on half-size h shows the backdrop at h / scale, so it pulls
    // h * (1 / scale - 1) from outside; that grows as h shrinks until the
    // scale reaches its minimum.
    final double smallestUnclampedHalfSize =
        refractionReach / (1 - minimumRefractionScale);
    final double bandPull =
        smallestUnclampedHalfSize *
            (1 / refractionScaleFor(smallestUnclampedHalfSize) - 1) +
        _blurExtentInSigmas * refractionBlurSigma;
    final double bodyPull = _blurExtentInSigmas * backdropBlurSigma;
    return bandPull > bodyPull ? bandPull : bodyPull;
  }

  /// The farthest any style reads its backdrop from outside the glass.
  static double get maximumBackdropReachOutside {
    double farthest = 0;
    for (final GlassStyle style in GlassStyle.values) {
      final double reach = forStyle(style).backdropReachOutside;
      if (reach > farthest) farthest = reach;
    }
    return farthest;
  }

  /// The appearance for [style].
  static GlassImitationAppearance forStyle(GlassStyle style) {
    switch (style) {
      case GlassStyle.regular:
        return regular;
      case GlassStyle.clear:
        return clear;
    }
  }

  /// The saturation and brightness lift applied to everything seen through
  /// the glass, body and edge band alike, so the two can't drift apart.
  ColorFilter get backdropColorFilter {
    return ColorFilter.matrix(
      saturationMatrix(backdropSaturation, backdropBrightnessOffset),
    );
  }

  /// The filter applied to the backdrop of the glass body: blur first, then
  /// [backdropColorFilter].
  ImageFilter get backdropFilter {
    return ImageFilter.compose(
      outer: backdropColorFilter,
      inner: ImageFilter.blur(
        sigmaX: backdropBlurSigma,
        sigmaY: backdropBlurSigma,
      ),
    );
  }
}

/// A 5x4 color matrix that scales saturation by [saturation] and adds
/// [brightnessOffset] to every color channel.
List<double> saturationMatrix(double saturation, double brightnessOffset) {
  final double inverse = 1 - saturation;
  final double red = inverse * luminanceRedWeight;
  final double green = inverse * luminanceGreenWeight;
  final double blue = inverse * luminanceBlueWeight;
  // Rows are _matrixRowLength long; the offset sits at _matrixOffsetColumn.
  return <double>[
    red + saturation, green, blue, 0, brightnessOffset, //
    red, green + saturation, blue, 0, brightnessOffset, //
    red, green, blue + saturation, 0, brightnessOffset, //
    0, 0, 0, 1, 0, //
  ];
}
