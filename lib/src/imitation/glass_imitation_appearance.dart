import 'dart:ui';

import 'package:flutter/foundation.dart';

import '../color_math.dart';
import '../glass_look.dart';
import '../glass_style.dart';

// Color-matrix offsets are in 0..255 channel units; colors here are 0..1.
const double _channelUnits = 255;

// A 5x4 color matrix: four entries per row for the channels, then the offset.
const int _matrixRowLength = 5;
const int _matrixOffsetColumn = 4;

// A Gaussian blur reads this many sigmas out before its weight is negligible.
const double _blurExtentInSigmas = 3;

/// A prefiltered image for a single piece. Coordinates stay relative to
/// the full outline, even when the viewport clips the piece.
abstract interface class GlassImageBackdrop {
  /// The same color transform used to prepare the image.
  GlassImitationAppearance get appearance;

  /// Maximum texture displacement in logical pixels.
  double get displacement;

  /// Draw the filtered image inside the caller's clip.
  void paint(final Canvas canvas, final RRect outline);
}

/// Filter, tint and lighting parameters shared with the contrast planner.
@immutable
class GlassImitationAppearance {
  /// The painter's view of a [GlassLook]: every number comes from the look,
  /// so two appearances are equal exactly when their looks are.
  const GlassImitationAppearance({this.look = GlassLook.regular});

  /// Stock values reuse the original shared instances.
  factory GlassImitationAppearance.fromLook(final GlassLook look) {
    if (look == GlassLook.regular) return regular;
    if (look == GlassLook.classicClear) return clear;
    return GlassImitationAppearance(look: look);
  }

  /// Optical settings of this frame.
  final GlassLook look;

  @override
  bool operator ==(final Object other) =>
      other is GlassImitationAppearance && look == other.look;
  @override
  int get hashCode => look.hashCode;

  /// Blur applied to what is behind the glass.
  double get backdropBlurSigma => look.blur;

  /// Saturation boost of what is behind (1 keeps it unchanged).
  double get backdropSaturation => look.saturation;

  /// Change only the saturation, retaining the material's other settings.
  GlassImitationAppearance withSaturation(final double saturation) =>
      GlassImitationAppearance(look: look.copyWith(saturation: saturation));

  /// Brightness added to what is behind, in 0..255 channel units.
  double get backdropBrightnessOffset =>
      look.brightness + look.lift * _channelUnits;

  /// The milky layer the glass adds on top of the blurred backdrop.
  Color get baseFillColor => look.fill;

  /// How much of a tint's own opacity is applied as colored glass.
  double get tintStrength => look.tintStrength;

  /// Opacity of the specular rim where the light hits (top left).
  double get rimLightOpacity => look.rimLight;

  /// Opacity of the rim on the far side (bottom right).
  double get rimShadeOpacity => look.rimShade;

  /// Width of the specular rim.
  double get rimWidth => look.rimWidth;

  /// Extra brightness while an interactive element is pressed.
  double get pressHighlightOpacity => look.pressGlow;

  /// Apple's regular glass: frosted, a little milky and a little calmer
  /// than what is behind it.
  static const GlassImitationAppearance regular = GlassImitationAppearance();

  /// The Classic Clear look, with a light veil over the blur.
  static const GlassImitationAppearance clear = GlassImitationAppearance(
    look: GlassLook.classicClear,
  );

  /// The tint as painted above the milky fill, before the rim.
  Color tintColor(final Color tint) {
    return tint.withValues(alpha: tint.a * tintStrength);
  }

  /// How this glass shows a flat [backdrop] after the color filter, fill
  /// and tint. An even backdrop needs no spatial blur or refraction.
  Color glassColorOver(final Color backdrop, {final Color? tint}) {
    const int blueColumn = 2;
    const int blueRow = 2;
    const double minimumChannel = 0;
    const double maximumChannel = 1;
    final List<double> matrix = saturationMatrix(
      backdropSaturation,
      backdropBrightnessOffset,
      gain: look.gain,
    );
    double channel(final int row) {
      final int start = row * _matrixRowLength;
      final double value =
          matrix[start] * backdrop.r +
          matrix[start + 1] * backdrop.g +
          matrix[start + blueColumn] * backdrop.b +
          matrix[start + _matrixOffsetColumn] / _channelUnits;
      return value.clamp(minimumChannel, maximumChannel);
    }

    final Color lifted = Color.from(
      alpha: 1,
      red: channel(0),
      green: channel(1),
      blue: channel(blueRow),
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

  /// Bound the body and the brightest rim at a tight label.
  List<Color> glassColorsNearEdgeOver(
    final Color backdrop, {
    final Color? tint,
  }) {
    final Color glass = glassColorOver(backdrop, tint: tint);
    return <Color>[glass, compositeOver(glass, opaqueWhite, rimLightOpacity)];
  }

  /// Blur support outside the clip, in logical pixels.
  double get backdropReachOutside => _blurExtentInSigmas * backdropBlurSigma;

  /// Largest sampling margin across both materials.
  static double get maximumBackdropReachOutside {
    double farthest = 0;
    for (final GlassStyle style in GlassStyle.values) {
      final double reach = forStyle(style).backdropReachOutside;
      if (reach > farthest) farthest = reach;
    }
    return farthest;
  }

  /// The appearance for [style].
  static GlassImitationAppearance forStyle(final GlassStyle style) {
    switch (style) {
      case GlassStyle.regular:
        return regular;
      case GlassStyle.clear:
        return GlassImitationAppearance.fromLook(GlassLook.clear);
    }
  }

  /// The saturation and brightness lift applied to everything seen through
  /// the glass, including the neck of a joined group.
  ColorFilter get backdropColorFilter {
    return ColorFilter.matrix(
      saturationMatrix(
        backdropSaturation,
        backdropBrightnessOffset,
        gain: look.gain,
      ),
    );
  }

  /// Blur last. With color outside the blur, Impeller enlarges the small
  /// blur with nearest sampling, leaving blocks (Flutter #196725).
  ImageFilter get backdropFilter {
    if (backdropBlurSigma == 0) return backdropColorFilter;
    return ImageFilter.compose(
      inner: backdropColorFilter,
      outer: ImageFilter.blur(
        sigmaX: backdropBlurSigma,
        sigmaY: backdropBlurSigma,
      ),
    );
  }
}

/// A 5x4 color matrix that scales saturation by [saturation] and adds
/// [brightnessOffset] to every color channel.
List<double> saturationMatrix(
  final double saturation,
  final double brightnessOffset, {
  final double gain = 1,
}) {
  // Scale brightness and the color remaining after removing brightness
  // independently. Both are in encoded RGB, before contrast conversion.
  final double inverse = gain - saturation;
  final primary = saturation;
  final double red = inverse * luminanceRedWeight;
  final double green = inverse * luminanceGreenWeight;
  final double blue = inverse * luminanceBlueWeight;
  // Rows are _matrixRowLength long; the offset sits at _matrixOffsetColumn.
  return <double>[
    red + primary, green, blue, 0, brightnessOffset, //
    red, green + primary, blue, 0, brightnessOffset, //
    red, green, blue + primary, 0, brightnessOffset, //
    0, 0, 0, 1, 0, //
  ];
}
