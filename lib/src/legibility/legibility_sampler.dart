import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/foundation.dart';

import 'legibility_math.dart';

// Captures are 8-bit RGBA rows; the glass behind a label is read as opaque.
const int _bytesPerPixel = 4;
const int _redByte = 0;
const int _greenByte = 1;
const int _blueByte = 2;
const int _alphaByte = 3;
const int _opaqueAlpha = 255;

/// How far around each glyph's box the glass is sampled, in logical pixels.
const double glyphNeighborhoodInflation = 4;

/// The band right around each glyph box that is skipped: anti-aliased ink
/// reaches a little past the laid-out box, and a sample that sees the
/// label's own color plans from it and can flip with it. The ring starts
/// this far out.
const double glyphInkMargin = 2;

/// The outermost band of the glass that is never sampled, in logical pixels:
/// the overlay is anti-aliased there, so it covers those pixels only partly
/// while what lies outside the glass shows through, and taking the full
/// overlay back out of them over-corrects (by side, toward the other side:
/// a label that flips forever).
const double overlayEdgeWidth = 1;

/// The most background samples one element contributes to its plan.
const int maximumSamplesPerElement = 600;

/// Pixels captured from the screen over one glass layer.
@immutable
class GlassPixelSample {
  /// Creates a sample of [region] (layer coordinates) as tightly packed RGBA
  /// bytes. [scaleY] defaults to the horizontal density [scale].
  const GlassPixelSample({
    required this.region,
    required this.scale,
    double? scaleY,
    required this.width,
    required this.height,
    required this.rgba,
  }) : scaleY = scaleY ?? scale;

  /// The captured area, in the layer's logical coordinates.
  final Rect region;

  /// Captured pixels per logical pixel horizontally.
  final double scale;

  /// Captured pixels per logical pixel vertically.
  final double scaleY;

  /// Pixel width of [rgba].
  final int width;

  /// Pixel height of [rgba].
  final int height;

  /// RGBA, 4 bytes per pixel, row by row.
  final Uint8List rgba;

  /// The color at [point] (layer coordinates), or null outside the capture.
  Color? colorAt(Offset point) {
    final int x = ((point.dx - region.left) * scale).floor();
    final int y = ((point.dy - region.top) * scaleY).floor();
    if (x < 0 || y < 0 || x >= width || y >= height) return null;
    final int index = (y * width + x) * _bytesPerPixel;
    if (index + _alphaByte >= rgba.length) return null;
    return Color.fromARGB(
      _opaqueAlpha,
      rgba[index + _redByte],
      rgba[index + _greenByte],
      rgba[index + _blueByte],
    );
  }
}

/// The glass behind one element's labels, as colors without the legibility
/// overlay: samples inside [outline], in a ring around each of [glyphRects]
/// (the glyph boxes themselves are skipped). Empty when the element has no
/// labels or the capture misses it.
///
/// The glyph boxes are skipped whole, whatever color the label is, so the
/// same pixels are sampled whichever label color is showing. Excluding glyph
/// pixels by color made the light label drop light pixels and the dark label
/// drop dark ones, so each state measured a different background and the
/// label flipped between light and dark forever (seen on the iOS simulator).
List<Color> backgroundSamplesBehindGlyphs({
  required GlassPixelSample sample,
  required RRect outline,
  required List<Rect> glyphRects,
  required Color overlayColor,
  required double overlayOpacity,
}) {
  if (glyphRects.isEmpty) return const <Color>[];
  final List<Color> colors = <Color>[];
  final List<Rect> inkAreas = _inkAreasOf(glyphRects);

  final RRect fullyCovered = outline.deflate(overlayEdgeWidth);
  for (final Rect inkArea in inkAreas) {
    final Rect neighborhood = inkArea
        .inflate(glyphNeighborhoodInflation)
        .intersect(fullyCovered.outerRect);
    for (final Offset point in _gridPoints(neighborhood, sample)) {
      if (!fullyCovered.contains(point) || _isInAny(inkAreas, point)) continue;
      final Color? observed = sample.colorAt(point);
      if (observed == null) continue;
      colors.add(removeOverlay(observed, overlayColor, overlayOpacity));
    }
  }
  return _thinned(colors);
}

/// How far outside the glass [backgroundSamplesAroundGlass] reads: past the
/// overlay's anti-aliased edge, one ring wide. A capture meant for it must
/// reach this far around the layer.
const double sampleReachOutsideGlass =
    overlayEdgeWidth + glyphNeighborhoodInflation;

/// What lies just outside [outline], for glass too tight to leave a ring
/// inside it around its labels (3 pt or less of padding). The glass's
/// overlay doesn't reach there, and points near the labels are skipped (a
/// label touching the edge can spill ink past it), so the sample can't argue
/// with the plan it produces. Empty when [sample] doesn't reach that far.
List<Color> backgroundSamplesAroundGlass({
  required GlassPixelSample sample,
  required RRect outline,
  required List<Rect> glyphRects,
}) {
  final RRect clearOfEdge = outline.inflate(overlayEdgeWidth);
  final RRect ringOuter = outline.inflate(sampleReachOutsideGlass);
  final List<Rect> inkAreas = _inkAreasOf(glyphRects);
  final List<Color> colors = <Color>[
    for (final Offset point in _gridPoints(ringOuter.outerRect, sample))
      if (ringOuter.contains(point) &&
          !clearOfEdge.contains(point) &&
          !_isInAny(inkAreas, point))
        ?sample.colorAt(point),
  ];
  return _thinned(colors);
}

// Each glyph box grown by the band its anti-aliased ink can reach.
List<Rect> _inkAreasOf(List<Rect> glyphRects) {
  return <Rect>[
    for (final Rect glyphRect in glyphRects) glyphRect.inflate(glyphInkMargin),
  ];
}

bool _isInAny(List<Rect> areas, Offset point) {
  for (final Rect area in areas) {
    if (area.contains(point)) return true;
  }
  return false;
}

// At most [maximumSamplesPerElement], evenly spread.
List<Color> _thinned(List<Color> colors) {
  if (colors.length <= maximumSamplesPerElement) return colors;
  final int stride = (colors.length / maximumSamplesPerElement).ceil();
  return <Color>[
    for (int index = 0; index < colors.length; index += stride) colors[index],
  ];
}

// Cover [area] row by row, without oversampling either capture axis.
Iterable<Offset> _gridPoints(Rect area, GlassPixelSample sample) sync* {
  final double stepX = math.max(1 / sample.scale, 1);
  final double stepY = math.max(1 / sample.scaleY, 1);
  for (double y = area.top; y < area.bottom; y += stepY) {
    for (double x = area.left; x < area.right; x += stepX) {
      yield Offset(x, y);
    }
  }
}
