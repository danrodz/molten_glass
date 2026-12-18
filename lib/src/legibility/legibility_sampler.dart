import 'dart:async';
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

const double _outerRingRadius = glyphInkMargin + glyphNeighborhoodInflation;

/// The ring plus a margin for interpolation across a mesh cell.
const double labelBackingRadius = _outerRingRadius + 5;

/// The outermost band of the glass that is never sampled, in logical pixels:
/// the overlay is anti-aliased there, so it covers those pixels only partly
/// while what lies outside the glass shows through, and taking the full
/// overlay back out of them over-corrects (by side, toward the other side:
/// a label that flips forever).
const double overlayEdgeWidth = 1;

/// The most background samples in a single ring.
const int maximumSamplesPerElement = 600;

/// Pixels captured from the screen over one glass layer.
@immutable
class GlassPixelSample {
  /// Creates a sample of [region] (layer coordinates) as tightly packed RGBA
  /// bytes. [scaleY] defaults to the horizontal density [scale].
  const GlassPixelSample({
    required this.region,
    required this.scale,
    final double? scaleY,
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

  /// Interprets the same pixels in another layer's coordinates.
  GlassPixelSample inRegion(final Rect bounds) => GlassPixelSample(
    region: bounds,
    scale: width / bounds.width,
    scaleY: height / bounds.height,
    width: width,
    height: height,
    rgba: rgba,
  );

  /// The color at [point] (layer coordinates), or null outside the capture.
  Color? colorAt(final Offset point) {
    final int x = ((point.dx - region.left) * scale).floor();
    final int y = ((point.dy - region.top) * scaleY).floor();
    if (x < 0 || y < 0 || x >= width || y >= height) return null;
    final int index = (y * width + x) * _bytesPerPixel;
    if (index + _alphaByte >= rgba.length) return null;
    if (rgba[index + _alphaByte] == 0) return null;
    return Color.fromARGB(
      _opaqueAlpha,
      rgba[index + _redByte],
      rgba[index + _greenByte],
      rgba[index + _blueByte],
    );
  }
}

/// Collects reads already due on the same event-loop turn. Each requester
/// projects the resulting screen pixels into its own layer afterwards.
class GlassCaptureBatch {
  static final _pending = <(Object, double), List<_CaptureRequest>>{};

  /// Observes actual captures instead of individual requests.
  @visibleForTesting
  static void Function()? debugCaptureStarted;

  /// Requests pixels over [area] on the given render surface.
  static Future<GlassPixelSample?> request({
    required final Object surface,
    required final double scale,
    required final Rect area,
    required final bool Function() isCurrent,
    required final Future<GlassPixelSample?> Function(Rect) capture,
  }) {
    final key = (surface, scale);
    final request = _CaptureRequest(area, isCurrent, capture);
    final existing = _pending[key];
    if (existing != null) {
      existing.add(request);
    } else {
      _pending[key] = [request];
      scheduleMicrotask(() => _flush(key));
    }
    return request.result.future;
  }

  static Future<void> _flush(final (Object, double) key) async {
    final requests = _pending.remove(key)!;
    final due = <_CaptureRequest>[];
    for (final request in requests) {
      if (request.isCurrent()) {
        due.add(request);
      } else {
        request.result.complete(null);
      }
    }
    if (due.isEmpty) return;
    final area = due
        .map((final request) => request.area)
        .reduce((final first, final second) => first.expandToInclude(second));
    try {
      assert(() {
        debugCaptureStarted?.call();
        return true;
      }());
      final sample = await due.first.capture(area);
      for (final request in due) {
        request.result.complete(request.isCurrent() ? sample : null);
      }
    } on Object catch (error, stack) {
      for (final request in due) {
        request.result.completeError(error, stack);
      }
    }
  }
}

class _CaptureRequest {
  _CaptureRequest(this.area, this.isCurrent, this.capture);

  final Rect area;
  final bool Function() isCurrent;
  final Future<GlassPixelSample?> Function(Rect) capture;
  final result = Completer<GlassPixelSample?>.sync();
}

/// The glass behind one element's labels, as colors without the legibility
/// overlay: samples inside [outline], in a ring around each of [glyphRects]
/// (the glyph boxes themselves are skipped). Empty when the element has no
/// labels or the capture misses it.
///
/// The glyph boxes are skipped whole, whatever color the label is, so the
/// same pixels are sampled whichever label color is showing. Excluding glyph
/// pixels by color would make the light label drop light pixels and the dark
/// label drop dark ones, so each state would see a different background and
/// the label would flip between light and dark forever.
List<Color> backgroundSamplesBehindGlyphs({
  required final GlassPixelSample sample,
  required final RRect outline,
  required final List<Rect> glyphRects,
  required final Color overlayColor,
  required final double overlayOpacity,
  final Rect? focus,
  final Rect? visibleClip,
  final List<Rect> neighboringLabels = const [],
  final bool restoreNativeBlur = false,
}) {
  if (glyphRects.isEmpty) return const <Color>[];
  final List<Color> colors = <Color>[];
  // Keep a full capture pixel clear of the antialiased edge and two
  // clear of ink. At half scale a sample spans two layer points.
  final pixel = math.max(1 / math.min(sample.scale, sample.scaleY), 1);
  final inkAreas = [
    for (final glyph in glyphRects) glyph.inflate(glyphInkMargin * pixel),
  ];
  final edge = overlayEdgeWidth * pixel;
  final Rect? visible = visibleClip?.deflate(edge);
  final RRect fullyCovered = outline.deflate(edge);
  bool readable(final Offset point) {
    if (visible != null && !visible.contains(point)) return false;
    if (!fullyCovered.contains(point) || _isInAny(inkAreas, point)) {
      return false;
    }
    return !neighboringLabels.any(
      (final rect) => rect.inflate(labelBackingRadius).contains(point),
    );
  }

  // Limit this pass to one label but exclude ink from every sibling.
  final Iterable<Rect> selected = focus == null
      ? _inkAreasOf(glyphRects)
      : <Rect>[focus.inflate(glyphInkMargin)];
  for (final Rect inkArea in selected) {
    final Rect neighborhood = inkArea
        .inflate(glyphNeighborhoodInflation)
        .intersect(fullyCovered.outerRect);
    for (final Offset point in _gridPoints(neighborhood, sample)) {
      if (!readable(point)) continue;
      final Color? observed = sample.colorAt(point);
      if (observed == null) continue;
      final filtered = restoreNativeBlur
          ? _restoreBlur(sample, point, readable, observed)
          : observed;
      colors.add(removeOverlay(filtered, overlayColor, overlayOpacity));
    }
  }
  return _thinned(colors);
}

// The native snapshot preserves sharp lines which the displayed glass
// has already softened. Restore about 1.6 points of blur only where
// samples are valid, excluding all ink and renormalizing at clips.
Color _restoreBlur(
  final GlassPixelSample sample,
  final Offset center,
  final bool Function(Offset) readable,
  final Color original,
) {
  const weights = [2, 4, 6, 7, 6, 4, 2];
  const radius = 3;
  double red = 0;
  double green = 0;
  double blue = 0;
  int total = 0;
  for (int y = -radius; y <= radius; y++) {
    for (int x = -radius; x <= radius; x++) {
      final point = center + Offset(x.toDouble(), y.toDouble());
      if (!readable(point)) continue;
      final color = sample.colorAt(point);
      if (color == null) continue;
      final weight = weights[x + radius] * weights[y + radius];
      total += weight;
      red += weight * color.r;
      green += weight * color.g;
      blue += weight * color.b;
    }
  }
  if (total == 0) return original;
  return Color.from(
    alpha: 1,
    red: red / total,
    green: green / total,
    blue: blue / total,
  );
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
  required final GlassPixelSample sample,
  required final RRect outline,
  required final List<Rect> glyphRects,
  final Rect? focus,
  final Rect? visibleClip,
}) {
  final Rect? visible = visibleClip?.deflate(overlayEdgeWidth);
  final RRect clearOfEdge = outline.inflate(overlayEdgeWidth);
  final RRect ringOuter = outline.inflate(sampleReachOutsideGlass);
  final List<Rect> inkAreas = _inkAreasOf(glyphRects);
  final Rect area = focus == null
      ? ringOuter.outerRect
      : ringOuter.outerRect.intersect(
          focus.inflate(
            sampleReachOutsideGlass + glyphInkMargin + overlayEdgeWidth,
          ),
        );
  final List<Color> colors = <Color>[
    for (final Offset point in _gridPoints(area, sample))
      if ((visible == null || visible.contains(point)) &&
          ringOuter.contains(point) &&
          !clearOfEdge.contains(point) &&
          !_isInAny(inkAreas, point))
        ?sample.colorAt(point),
  ];
  return _thinned(colors);
}

// Each glyph box grown by the band its anti-aliased ink can reach.
List<Rect> _inkAreasOf(final List<Rect> glyphRects) {
  return <Rect>[
    for (final Rect glyphRect in glyphRects) glyphRect.inflate(glyphInkMargin),
  ];
}

bool _isInAny(final List<Rect> areas, final Offset point) {
  for (final Rect area in areas) {
    if (area.contains(point)) return true;
  }
  return false;
}

// At most [maximumSamplesPerElement], evenly spread.
List<Color> _thinned(final List<Color> colors) {
  if (colors.length <= maximumSamplesPerElement) return colors;
  final int stride = (colors.length / maximumSamplesPerElement).ceil();
  return <Color>[
    for (int index = 0; index < colors.length; index += stride) colors[index],
  ];
}

// Cover [area] row by row, without oversampling either capture axis.
Iterable<Offset> _gridPoints(
  final Rect area,
  final GlassPixelSample sample,
) sync* {
  final double stepX = math.max(1 / sample.scale, 1);
  final double stepY = math.max(1 / sample.scaleY, 1);
  for (double y = area.top; y < area.bottom; y += stepY) {
    for (double x = area.left; x < area.right; x += stepX) {
      yield Offset(x, y);
    }
  }
}
