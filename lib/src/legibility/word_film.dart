import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import '../color_math.dart';
import 'legibility_math.dart';
import 'legibility_sampler.dart';

const _feather = 32.0;
const _steps = 40;
// The cubic ease 3t² − 2t³, written t²(3 − 2t).
const _smoothSlope = 2;
const _cubicFactor = 3;
// A word's film reaches out on both of its sides.
const _bothSides = 2;
const _byte = 255.0;

/// Whether the outline leaves a visible gap beyond the ink.
bool needsWordFilm(final Rect bounds, final Iterable<Rect> words) {
  if (words.isEmpty) return false;
  // A local mask helps when at least one complete sampling plateau
  // still fits beyond the feather. Compact actions keep their join.
  const reach = _bothSides * labelBackingRadius + _feather;
  bool gap(
    final double start,
    final double end,
    final List<(double, double)> spans,
  ) {
    spans.sort((final a, final b) => a.$1.compareTo(b.$1));
    var covered = start;
    for (final (left, right) in spans) {
      if (left - reach > covered) return true;
      if (right + reach > covered) covered = right + reach;
    }
    return covered < end;
  }

  return gap(bounds.left, bounds.right, [
        for (final word in words) (word.left, word.right),
      ]) ||
      gap(bounds.top, bounds.bottom, [
        for (final word in words) (word.top, word.bottom),
      ]);
}

/// A film this strong behind a word still reads as the glass itself.
const invisibleWordFilm = .06;

/// From this strength a film around the word is a shape a person sees.
const visibleWordFilm = .12;

/// How much of a film of strength [film] the whole piece gives evenly when
/// the ink can't move (the app chose its color). A word that lacks a lot
/// would otherwise sit on a blot inside a pale pill. The share grows
/// smoothly with the strength, so a film that grows in a scroll never
/// jumps from around the word to the whole piece.
double evenShareOfFilm(final double film) {
  final t = ((film - invisibleWordFilm) / (visibleWordFilm - invisibleWordFilm))
      .clamp(0, 1)
      .toDouble();
  return t * t * (_cubicFactor - _smoothSlope * t);
}

/// The film left around the word over an even coat of [even], so that the
/// word still sits on [total] of it.
double filmAboveEvenCoat(final double total, final double even) {
  if (even >= total) return 0;
  return (1 - (1 - total) / (1 - even)).clamp(0, 1).toDouble();
}

/// Transient protection over the measured plate. A current-frame color
/// filter can react to a moving line before the next background sample.
/// Do not measure the protection as if it were the backdrop itself.
class _DuringMotion extends BackdropFilterLayer {
  _DuringMotion(final bool lighten, final Color? ink)
    : super(filter: _safety(lighten, ink));
  @override
  bool get alwaysNeedsAddToScene => true;
  @override
  void addToScene(final ui.SceneBuilder builder) {
    if (!reading) super.addToScene(builder);
  }

  static bool reading = false;
}

/// Read the material and its known static backing.
T sampleWithoutMotionGuard<T>(final T Function() capture) {
  final old = _DuringMotion.reading;
  _DuringMotion.reading = true;
  try {
    return capture();
  } finally {
    _DuringMotion.reading = old;
  }
}

const _limit = .74;

// How finely the gray where an app's ink stops reading is searched for.
const int _floorSearchSteps = 16;
const double _half = 0.5;

// How steeply the guard grows past that gray, lightening and darkening.
const double _lighteningSlope = -2.8;
const double _darkeningSlope = 2.2;

ui.ImageFilter _safety(final bool lighten, final Color? ink) {
  if (ink != null && ink != lightForeground && ink != darkForeground) {
    // The material can move again between the read and the paint. Start
    // the guard at the floor of the ink actually on this frame.
    double low = 0;
    double high = 1;
    for (var i = 0; i < _floorSearchSteps; i++) {
      final gray = (low + high) * _half;
      final background = Color.from(
        alpha: 1,
        red: gray,
        green: gray,
        blue: gray,
      );
      final reads =
          contrastRatio(
            relativeLuminance(labelOver(background, ink)),
            relativeLuminance(background),
          ) >=
          textContrastTarget;
      if (reads == lighten) {
        high = gray;
      } else {
        low = gray;
      }
    }
    final gray = lighten ? high : low;
    final threshold = relativeLuminance(
      Color.from(alpha: 1, red: gray, green: gray, blue: gray),
    );
    final slope = (lighten ? _lighteningSlope : _darkeningSlope) / _limit;
    final double output = lighten ? _byte : 0;
    return ui.ImageFilter.compose(
      inner: const ColorFilter.srgbToLinearGamma(),
      outer: ColorFilter.matrix([
        0,
        0,
        0,
        0,
        output,
        0,
        0,
        0,
        0,
        output,
        0,
        0,
        0,
        0,
        output,
        slope * luminanceRedWeight,
        slope * luminanceGreenWeight,
        slope * luminanceBlueWeight,
        0,
        -slope * threshold * _byte,
      ]),
    );
  }
  if (lighten) {
    const slope = -2.35 / _limit;
    const start = 1.69 / _limit;
    return const ColorFilter.matrix([
      0,
      0,
      0,
      0,
      _byte,
      0,
      0,
      0,
      0,
      _byte,
      0,
      0,
      0,
      0,
      _byte,
      slope * luminanceRedWeight,
      slope * luminanceGreenWeight,
      slope * luminanceBlueWeight,
      0,
      start * _byte,
    ]);
  }
  // Encoded gray cannot distinguish navy from equally bright saturated
  // red. Start from linear luminance. Encode three clamped ramps in RGB
  // before summing them into the minimum darkening envelope for soft ink.
  const levels = [.15, .24, .475, 1.0];
  const opacity = [.22, .21, .17];
  final ramps = <double>[];
  for (var i = 0; i < opacity.length; i++) {
    final span = levels[i + 1] - levels[i];
    ramps.addAll([
      luminanceRedWeight / span,
      luminanceGreenWeight / span,
      luminanceBlueWeight / span,
      0,
      -_byte * levels[i] / span,
    ]);
  }
  ramps.addAll(const [0, 0, 0, 1, 0]);
  return ui.ImageFilter.compose(
    inner: ui.ImageFilter.compose(
      inner: const ColorFilter.srgbToLinearGamma(),
      outer: ColorFilter.matrix(ramps),
    ),
    outer: ColorFilter.matrix([
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      0,
      for (final step in opacity) step / _limit,
      0,
      0,
    ]),
  );
}

void _mask(
  final Canvas canvas,
  final Rect bounds,
  final Iterable<Rect> words,
  final Color color,
  final BlendMode mode,
) {
  canvas.saveLayer(bounds, Paint()..blendMode = mode);
  final paint = Paint()..blendMode = BlendMode.src;
  // The sampling ring must remain on the flat part. Fit each side's
  // falloff to the available room before clipping to the owner.
  const core = glyphInkMargin + glyphNeighborhoodInflation;
  const gap = 1.0;
  for (var i = 0; i <= _steps; i++) {
    final t = i / _steps;
    final spread = 1 - t;
    paint.color = color.withValues(
      alpha: color.a * t * t * (_cubicFactor - _smoothSlope * t),
    );
    for (final rect in words) {
      double pad(final double room) =>
          core + spread * (room - core - gap).clamp(0, _feather);
      final halo = Rect.fromLTRB(
        rect.left - pad(rect.left - bounds.left),
        rect.top - pad(rect.top - bounds.top),
        rect.right + pad(bounds.right - rect.right),
        rect.bottom + pad(bounds.bottom - rect.bottom),
      );
      final radius = Radius.elliptical(
        core + spread * (halo.width / _bothSides - core),
        core + spread * (halo.height / _bothSides - core),
      );
      canvas.drawRRect(RRect.fromRectAndRadius(halo, radius), paint);
    }
  }
  canvas.restore();
}

/// Composite at most one coat at each point, even for adjacent words.
/// All contributions are clipped to the piece owning the ink.
void paintWordFilm(
  final PaintingContext context,
  final Offset offset,
  final RRect outline,
  final List<Rect> boxes,
  final Color color,
  final List<Color> inks, {
  required final bool live,
  final Color? inheritedInk,
  final bool inksAreFixed = false,
}) {
  final labels = [for (final box in boxes) box.shift(offset)];
  final shape = outline.shift(offset);
  final area = shape.outerRect;
  if (color.a > 0) {
    final canvas = context.canvas;
    canvas.save();
    canvas.clipRRect(shape);
    _mask(canvas, area, labels, color, BlendMode.srcOver);
    canvas.restore();
  }
  if (!live) return;
  // An explicit midtone can depend on either end of the scale. The
  // measured plan decides its side, never the emergency ink filter.
  const darkLimit = .04;
  const lightLimit = .65;
  for (final lighten in [true, false]) {
    final matchingIndices = [
      for (var i = 0; i < labels.length; i++)
        if (lighten
            ? relativeLuminance(inks[i]) <= darkLimit
            : relativeLuminance(inks[i]) >= lightLimit)
          i,
    ];
    if (matchingIndices.isEmpty) continue;
    final matching = [for (final i in matchingIndices) labels[i]];
    // A guard that doesn't know the app's ink darkens or lightens a page
    // under a word that already reads: a blot inside an even piece.
    final fixedInks = {for (final i in matchingIndices) inks[i]};
    final guardInk =
        inheritedInk ??
        (inksAreFixed && fixedInks.length == 1 ? fixedInks.single : null);
    context.pushClipRRect(true, offset, outline.outerRect, outline, (
      final parent,
      final origin,
    ) {
      parent.pushLayer(_DuringMotion(lighten, guardInk), (
        final ctx,
        final shift,
      ) {
        _mask(
          ctx.canvas,
          area,
          matching,
          opaqueWhite.withValues(alpha: _limit),
          BlendMode.dstIn,
        );
      }, origin);
    });
  }
}
