import 'dart:ui' show Brightness, lerpDouble;
import 'package:flutter/widgets.dart';
import 'glass_style.dart';

const _defaultBlur = 9.0;
const _defaultSaturation = 0.90;
const _defaultBrightness = 10.0;
const _defaultFill = Color(0x40ffffff);
const _defaultTintStrength = 0.62;
const _defaultRimLight = 0.36;
const _defaultRimShade = 0.18;
const _defaultPressGlow = 0.16;
const _defaultGrowth = 0.14;
const _defaultGlowRadius = 0.60;
const _defaultGlowEdge = 0.35;
const _defaultRimMiddle = 0.45;
const _defaultRimFade = 0.35;
const _defaultShadow = BoxShadow(color: Color(0x00000000));
const _defaultBendWidth = 14.0;

/// Material settings for a piece or a group of glass.
///
/// Start with [regular] or [clear], then [copyWith] just the changes.
/// Numeric inputs are clamped for painting. Nonfinite inputs use defaults.
/// On iOS 26 custom layers over or under Apple's effect are experimental.
/// Use [GlassRenderMode.flutter] to draw the complete look on every phone.
@immutable
class GlassLook {
  /// Starts with the regular material.
  const GlassLook({
    this.style = GlassStyle.regular,
    this.blur = _defaultBlur,
    this.saturation = _defaultSaturation,
    this.brightness = _defaultBrightness,
    this.gain = 1,
    this.lift = 0,
    this.backdropRim = false,
    this.rimBrightness,
    this.followHeight = false,
    this.softBend = false,
    this.fill = _defaultFill,
    this.tintStrength = _defaultTintStrength,
    this.rimLight = _defaultRimLight,
    this.rimShade = _defaultRimShade,
    this.rimWidth = 1,
    this.pressGlow = _defaultPressGlow,
    this.pressGrowth = _defaultGrowth,
    this.glowRadius = _defaultGlowRadius,
    this.glowEdge = _defaultGlowEdge,
    this.rimMiddle = _defaultRimMiddle,
    this.rimFade = _defaultRimFade,
    this.shadow = _defaultShadow,
    this.bend = 0,
    this.bendWidth = _defaultBendWidth,
    this.nightVeil = false,
  });

  /// Base effect sent to Apple. Change a complete material with [clear].
  final GlassStyle style;

  /// Backdrop blur in logical pixels. The 24 limit bounds the sampling area on older phones. Apple adds its own blur.
  final double blur;

  /// Color intensity, from grayscale at 0 through unchanged at 1 to 2. Higher gains clip most vivid colors. Applied before Apple glass.
  final double saturation;

  /// Channel offset in byte units, from −100 to 100 to retain midtones. Applied before Apple glass.
  final double brightness;

  /// Multiplier on backdrop brightness before [lift]. Range 0 to 2
  /// limits clipping. On Apple glass it adjusts the incoming image.
  final double gain;

  /// Additive light level from -1 to 1 after [gain]. One spans the
  /// entire channel. [brightness] adds its byte offset separately.
  final double lift;

  /// Reflect the colors behind the edge instead of drawing white.
  /// Native glass keeps its own reflections. A piece on its own then takes
  /// its rim from what's behind, and [rimLight], [rimShade], [rimMiddle] and
  /// [rimFade] don't apply to it; joined pieces draw them.
  final bool backdropRim;

  /// In dark, a translucent gray veil, the way frosted glass looks at night,
  /// in place of [fill], [gain] and [brightness] ([frost] has it). Kept by
  /// [copyWith], so an edited Frost still turns at night.
  final bool nightVeil;

  /// Palette of the reflected light. Null follows the current appearance.
  final Brightness? rimBrightness;

  /// Scale the rim displacement and reach with the smaller dimension,
  /// using [bend] and [bendWidth] as ceilings. Otherwise both are fixed.
  final bool followHeight;

  /// The soft interior bulge of [thickLens], limited to a fifth of
  /// the reach. Otherwise the strongest bend is at the outline.
  final bool softBend;

  /// A veil over the glass. Alpha from 0 to 1 controls coverage. Apple can add the veil but cannot remove its own.
  final Color fill;

  /// Share of the supplied tint opacity, 0 to 1. Apple colors the effect itself and the preview tries the change in tint alpha.
  final double tintStrength;

  /// Opacity of the bright edge, 0 to 1. Apple retains its own reflections underneath.
  final double rimLight;

  /// Opacity at the opposite edge, 0 to 1. Apple retains its own reflections underneath.
  final double rimShade;

  /// Width of the inside stroke in logical pixels. 0 hides the added light, 6 keeps room for labels. Apple retains its own edge.
  final double rimWidth;

  /// Brightness of the white highlight under a finger, 0 to 1 opacity. Apple also reacts to the press.
  final double pressGlow;

  /// Extra size while held, from 0 to 0.25 of the resting size so a
  /// control stays close to its touch target. UIKit controls its own scale.
  final double pressGrowth;

  /// Press radius relative to the longer side. 0.1 to 2 avoids a point or a practically flat highlight on either path.
  final double glowRadius;

  /// Fraction of the press glow left at its radius, 0 to 1 on either path.
  final double glowEdge;

  /// Fraction of the edge light remaining toward the middle, 0 to 1 on either path.
  final double rimMiddle;

  /// Position of the inner light stops, 0 to 0.5 so they cannot cross. Applies to the added edge on Apple glass.
  final double rimFade;

  /// Exterior shadow. Use color alpha 0 to turn it off. Blur 0 to 24 and offsets within 24 logical pixels bound the painted area. Spread and non-normal blur styles are ignored. Apple keeps its own shadow.
  final BoxShadow shadow;

  /// Inward displacement at the rim, from 0 to 60 logical pixels.
  /// The cap bounds the live sample. Apple controls its own lens.
  final double bend;

  /// Depth of the bend in logical pixels, 0 to 24, capped by the piece size to leave a flat center. Apple controls its own lens.
  final double bendWidth;

  /// Strength and depth for an outline at its actual painted size.
  ({double strength, double reach}) lensFor(final double shortSide) {
    const regularRate = .8;
    const clearDepth = .36;
    const fullStrength = 1.0;
    const regularDepth = .25;
    final clearStyle = style == GlassStyle.clear;
    final size = shortSide.clamp(0, double.infinity).toDouble();
    if (!followHeight) return (strength: bend, reach: bendWidth);
    return (
      strength: (size * (clearStyle ? fullStrength : regularRate))
          .clamp(0, bend)
          .toDouble(),
      reach: (size * (clearStyle ? clearDepth : regularDepth)).clamp(
        0,
        bendWidth,
      ),
    );
  }

  /// Frosted glass over busy pages.
  static const regular = GlassLook();

  /// A soft Clear with flat edges and a light veil.
  static const classicClear = GlassLook(
    style: GlassStyle.clear,
    blur: 2,
    saturation: 0.95,
    brightness: 4,
    fill: Color(0x14ffffff),
    tintStrength: 0.38,

    pressGlow: 0.12,
  );

  /// Clear, with brighter color and a height-dependent curved edge.
  static const clear = GlassLook(
    style: GlassStyle.clear,
    blur: 1.6,
    brightness: 0,
    gain: 1.04275,
    lift: .07275,
    saturation: 1.0282,
    fill: Color(0x00000000),
    tintStrength: .38,
    pressGlow: .12,
    bend: 60,
    bendWidth: 20,
    followHeight: true,
    backdropRim: true,
  );

  /// Experimental small Regular for a known average backdrop. Supply the
  /// encoded RGB average before the glass is drawn. Larger pieces retain
  /// [regular]. Pass the previous result as [previous] while the same
  /// piece moves, so it holds its palette between switching thresholds.
  static GlassLook regularOver({
    required final Color background,
    required final double shortSide,
    required final Brightness brightness,
    final GlassLook? previous,
  }) {
    const maximum = 60.0;
    if (!shortSide.isFinite || shortSide <= 0 || shortSide > maximum) {
      return regular;
    }
    const weights = (.2126, .7152, .0722);
    final level =
        background.r * weights.$1 +
        background.g * weights.$2 +
        background.b * weights.$3;
    const lightPhone = (.19, .5);
    const darkPhone = (.58, .88);
    final limits = brightness == Brightness.dark ? darkPhone : lightPhone;
    final wasDark = (previous?.rimBrightness ?? brightness) == Brightness.dark;
    final dark = wasDark ? level < limits.$2 : level <= limits.$1;
    const slope = 1.0286;
    const endpoints = (.15, .1, .85, .45, .9, 1.03);
    const darkFill = (.25, .368, .5);
    const lightFill = (.751, .516, .25, .6);
    const transmission = .97;
    const low = 0.0;
    final black = (slope * level - endpoints.$1).clamp(
      endpoints.$2,
      endpoints.$3,
    );
    final white = (endpoints.$4 + slope * level).clamp(
      low,
      dark ? endpoints.$5 : endpoints.$6,
    );
    final film = dark
        ? (darkFill.$1 + darkFill.$2 * level).clamp(low, darkFill.$3)
        : (lightFill.$1 - lightFill.$2 * level).clamp(
            lightFill.$3,
            lightFill.$4,
          );
    final scale = transmission * (1 - film);
    const start = 48.0;
    const soft = 1.33;
    const wide = 1.62;
    const blurScale = 1.6;
    const paleShadow = BoxShadow(
      color: Color(0x14000000),
      offset: Offset(0, 8),
      blurRadius: 24,
    );
    const faintShadow = BoxShadow(
      color: Color(0x08000000),
      offset: Offset(0, 8),
      blurRadius: 24,
    );
    const reach = 20.0;
    const clearFill = Color(0x00000000);
    return GlassLook(
      blur:
          blurScale *
          (soft +
              (wide - soft) *
                  ((shortSide - start) / (maximum - start)).clamp(0, 1)),
      gain: scale * (white - black),
      lift: scale * black + (dark ? 0 : transmission * film),
      saturation: scale,
      brightness: 0,
      fill: clearFill,
      bend: maximum,
      bendWidth: reach,
      followHeight: true,
      backdropRim: true,
      rimBrightness: dark ? Brightness.dark : Brightness.light,
      shadow: dark ? faintShadow : paleShadow,
    );
  }

  /// Soft detail under a milky white surface.
  static const frost = GlassLook(
    nightVeil: true,
    blur: 20,
    fill: Color(0x96ffffff),
    saturation: .65,
    rimLight: .68,
    rimWidth: 1.5,
  );

  /// Dark glass for light text over moving pictures.
  static const smoke = GlassLook(
    blur: 12,
    brightness: -36,
    saturation: .8,
    fill: Color(0x88071324),
    rimShade: .06,
  );

  /// Resolve an adaptive preset before editing it. Night Frost keeps the
  /// broad blur and a translucent gray veil.
  GlassLook forBrightness(final Brightness brightness) {
    if (brightness != Brightness.dark || !nightVeil) return this;
    const night = Color(0x66484848);
    const level = .6;
    return copyWith(fill: night, gain: level, brightness: 0);
  }

  /// Bright color without a cast shadow.
  static const vivid = GlassLook(
    blur: 3,
    saturation: 1.32,
    brightness: 6,
    fill: Color(0x0cffffff),
    rimLight: .75,
  );

  /// A pronounced curve and broad highlight at the edge.
  static const thickLens = GlassLook(
    blur: 1.5,
    saturation: 1.06,
    brightness: 4,
    fill: Color(0x18ffffff),
    bend: 3.6,
    softBend: true,
    bendWidth: 20,
    rimLight: .86,
    rimWidth: 2.5,
  );

  /// Replace only the specified settings.
  GlassLook copyWith({
    final double? blur,
    final double? saturation,
    final double? brightness,
    final double? gain,
    final double? lift,
    final bool? backdropRim,
    final Brightness? rimBrightness,
    final bool? followHeight,
    final bool? softBend,
    final Color? fill,
    final double? tintStrength,
    final double? rimLight,
    final double? rimShade,
    final double? rimWidth,
    final double? pressGlow,
    final double? pressGrowth,
    final double? glowRadius,
    final double? glowEdge,
    final double? rimMiddle,
    final double? rimFade,
    final BoxShadow? shadow,
    final double? bend,
    final double? bendWidth,
    final bool? nightVeil,
  }) => GlassLook(
    style: style,
    blur: blur ?? this.blur,
    saturation: saturation ?? this.saturation,
    brightness: brightness ?? this.brightness,
    gain: gain ?? this.gain,
    lift: lift ?? this.lift,
    backdropRim: backdropRim ?? this.backdropRim,
    rimBrightness: rimBrightness ?? this.rimBrightness,
    followHeight: followHeight ?? this.followHeight,
    softBend: softBend ?? this.softBend,
    fill: fill ?? this.fill,
    tintStrength: tintStrength ?? this.tintStrength,
    rimLight: rimLight ?? this.rimLight,
    rimShade: rimShade ?? this.rimShade,
    rimWidth: rimWidth ?? this.rimWidth,
    pressGlow: pressGlow ?? this.pressGlow,
    pressGrowth: pressGrowth ?? this.pressGrowth,
    glowRadius: glowRadius ?? this.glowRadius,
    glowEdge: glowEdge ?? this.glowEdge,
    rimMiddle: rimMiddle ?? this.rimMiddle,
    rimFade: rimFade ?? this.rimFade,
    shadow: shadow ?? this.shadow,
    bend: bend ?? this.bend,
    bendWidth: bendWidth ?? this.bendWidth,
    nightVeil: nightVeil ?? this.nightVeil,
  );

  /// Apply a look to a subtree. A closer scope, group or piece takes priority.
  static Widget scope({
    required final GlassLook look,
    required final Widget child,
  }) => _GlassDefaults(look: look, child: child);

  /// Closest enclosing default, if any.
  static GlassLook? maybeOf(final BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_GlassDefaults>()?.look;

  /// The stock material for a style.
  static GlassLook forStyle(final GlassStyle style) =>
      style == GlassStyle.clear ? clear : regular;

  /// Values used for drawing, including bounds on GPU work.
  GlassLook get bounded {
    final base = forStyle(style);
    if (identical(this, base)) return this;
    const extent = 24.0;
    const maxGrowth = .25;
    double limit(
      final double n,
      final double low,
      final double high,
      final double fallback,
    ) => n.isFinite ? n.clamp(low, high) : fallback;
    const blurRange = (0.0, 24.0);
    const saturationRange = (0.0, 2.0);
    const brightnessRange = (-100.0, 100.0);

    const tintStrengthRange = (0.0, 1.0);
    const rimLightRange = (0.0, 1.0);
    const rimShadeRange = (0.0, 1.0);
    const rimWidthRange = (0.0, 6.0);
    const pressGlowRange = (0.0, 1.0);
    const glowRadiusRange = (0.1, 2.0);
    const glowEdgeRange = (0.0, 1.0);
    const rimMiddleRange = (0.0, 1.0);
    const rimFadeRange = (0.0, 0.5);

    const bendRange = (0.0, 60.0);
    const maxGain = 2.0;
    const bendWidthRange = (0.0, 24.0);
    final safe = copyWith(
      gain: limit(gain, 0, maxGain, 1),
      lift: limit(lift, -1, 1, 0),
      blur: limit(blur, blurRange.$1, blurRange.$2, base.blur),
      pressGrowth: limit(pressGrowth, 0, maxGrowth, base.pressGrowth),
      saturation: limit(
        saturation,
        saturationRange.$1,
        saturationRange.$2,
        base.saturation,
      ),
      brightness: limit(
        brightness,
        brightnessRange.$1,
        brightnessRange.$2,
        base.brightness,
      ),

      tintStrength: limit(
        tintStrength,
        tintStrengthRange.$1,
        tintStrengthRange.$2,
        base.tintStrength,
      ),
      rimLight: limit(
        rimLight,
        rimLightRange.$1,
        rimLightRange.$2,
        base.rimLight,
      ),
      rimShade: limit(
        rimShade,
        rimShadeRange.$1,
        rimShadeRange.$2,
        base.rimShade,
      ),
      rimWidth: limit(
        rimWidth,
        rimWidthRange.$1,
        rimWidthRange.$2,
        base.rimWidth,
      ),
      pressGlow: limit(
        pressGlow,
        pressGlowRange.$1,
        pressGlowRange.$2,
        base.pressGlow,
      ),
      glowRadius: limit(
        glowRadius,
        glowRadiusRange.$1,
        glowRadiusRange.$2,
        base.glowRadius,
      ),
      glowEdge: limit(
        glowEdge,
        glowEdgeRange.$1,
        glowEdgeRange.$2,
        base.glowEdge,
      ),
      rimMiddle: limit(
        rimMiddle,
        rimMiddleRange.$1,
        rimMiddleRange.$2,
        base.rimMiddle,
      ),
      rimFade: limit(rimFade, rimFadeRange.$1, rimFadeRange.$2, base.rimFade),

      bend: limit(bend, bendRange.$1, bendRange.$2, base.bend),
      bendWidth: limit(
        bendWidth,
        bendWidthRange.$1,
        bendWidthRange.$2,
        base.bendWidth,
      ),
      shadow: BoxShadow(
        color: shadow.color,
        blurRadius: limit(shadow.blurRadius, 0, extent, 0),
        offset: Offset(
          limit(shadow.offset.dx, -extent, extent, 0),
          limit(shadow.offset.dy, -extent, extent, 0),
        ),
      ),
    );
    return safe == this ? this : safe;
  }

  /// Interpolates numeric settings and colors. Apple switches the base
  /// effect at the midpoint because UIKit exposes two discrete styles.
  static GlassLook lerp(final GlassLook a, final GlassLook b, final double t) {
    const halfway = .5;
    return GlassLook(
      style: t < halfway ? a.style : b.style,
      blur: lerpDouble(a.blur, b.blur, t)!,
      saturation: lerpDouble(a.saturation, b.saturation, t)!,
      brightness: lerpDouble(a.brightness, b.brightness, t)!,
      gain: lerpDouble(a.gain, b.gain, t)!,
      lift: lerpDouble(a.lift, b.lift, t)!,
      backdropRim: t < halfway ? a.backdropRim : b.backdropRim,
      rimBrightness: t < halfway ? a.rimBrightness : b.rimBrightness,
      followHeight: t < halfway ? a.followHeight : b.followHeight,
      softBend: t < halfway ? a.softBend : b.softBend,
      fill: Color.lerp(a.fill, b.fill, t)!,
      tintStrength: lerpDouble(a.tintStrength, b.tintStrength, t)!,
      rimLight: lerpDouble(a.rimLight, b.rimLight, t)!,
      rimShade: lerpDouble(a.rimShade, b.rimShade, t)!,
      rimWidth: lerpDouble(a.rimWidth, b.rimWidth, t)!,
      pressGlow: lerpDouble(a.pressGlow, b.pressGlow, t)!,
      pressGrowth: lerpDouble(a.pressGrowth, b.pressGrowth, t)!,
      glowRadius: lerpDouble(a.glowRadius, b.glowRadius, t)!,
      glowEdge: lerpDouble(a.glowEdge, b.glowEdge, t)!,
      rimMiddle: lerpDouble(a.rimMiddle, b.rimMiddle, t)!,
      rimFade: lerpDouble(a.rimFade, b.rimFade, t)!,
      shadow: BoxShadow.lerp(a.shadow, b.shadow, t)!,
      bend: lerpDouble(a.bend, b.bend, t)!,
      bendWidth: lerpDouble(a.bendWidth, b.bendWidth, t)!,
      nightVeil: t < halfway ? a.nightVeil : b.nightVeil,
    );
  }

  Object get _values => (
    style,
    blur,
    saturation,
    brightness,
    gain,
    lift,
    backdropRim,
    rimBrightness,
    followHeight,
    softBend,
    fill,
    tintStrength,
    rimLight,
    rimShade,
    rimWidth,
    pressGlow,
    pressGrowth,
    glowRadius,
    glowEdge,
    rimMiddle,
    rimFade,
    shadow,
    bend,
    bendWidth,
    nightVeil,
  );
  @override
  bool operator ==(final Object other) =>
      identical(this, other) || other is GlassLook && _values == other._values;
  @override
  int get hashCode => _values.hashCode;
}

/// Whether [look] sets rim lights a piece on its own won't draw: with
/// [GlassLook.backdropRim] its rim comes from what's behind it.
bool rimSettingsUnusedAlone(final GlassLook look) =>
    look.backdropRim &&
    (look.rimLight != _defaultRimLight ||
        look.rimShade != _defaultRimShade ||
        look.rimMiddle != _defaultRimMiddle ||
        look.rimFade != _defaultRimFade);

class _GlassDefaults extends InheritedWidget {
  const _GlassDefaults({required this.look, required super.child});
  final GlassLook look;
  @override
  bool updateShouldNotify(final _GlassDefaults oldWidget) =>
      look != oldWidget.look;
}

/// Interpolates between two complete looks without rebuilding the label.
class GlassLookTween extends Tween<GlassLook> {
  /// Start at the requested material on the first paint.
  GlassLookTween({required final GlassLook target})
    : super(begin: target, end: target);
  @override
  GlassLook lerp(final double t) => GlassLook.lerp(begin!, end!, t);
}
