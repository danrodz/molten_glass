import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/src/legibility/legibility_sampler.dart';

import 'support/test_values.dart';

// The planner reads the backdrop in a ring that starts 2 points
// outside the glyph box and ends 6 points out, every point of it. Each band
// of the capture is painted its own color, so the test sees exactly which
// distances were read. The numbers are written out on purpose.

const Rect _glyph = Rect.fromLTWH(40, 40, 20, 10);
const Color _ink = Color(0xFFFF0000); // 0 to 2 points out: never read
const Color _near = Color(0xFF00FF00); // 2 to 4 points out: read
const Color _far = Color(0xFF0000FF); // 4 to 6 points out: read
// 6 points and more out: never read.
const Color _beyond = black;
const Color _inside = Color(0xFFFFFFFF); // the glyph box: never read
const int _size = 120;

Color _bandAt(double x, double y) {
  if (_glyph.contains(Offset(x, y))) return _inside;
  if (_glyph.inflate(2).contains(Offset(x, y))) return _ink;
  if (_glyph.inflate(4).contains(Offset(x, y))) return _near;
  if (_glyph.inflate(6).contains(Offset(x, y))) return _far;
  return _beyond;
}

GlassPixelSample _bandedCapture() {
  final Uint8List rgba = Uint8List(_size * _size * bytesPerPixel);
  for (int y = 0; y < _size; y++) {
    for (int x = 0; x < _size; x++) {
      final Color color = _bandAt(x + 0.5, y + 0.5);
      writeOpaquePixel(rgba, (y * _size + x) * bytesPerPixel, color);
    }
  }
  return GlassPixelSample(
    region: const Rect.fromLTWH(0, 0, 120, 120),
    scale: 1,
    width: _size,
    height: _size,
    rgba: rgba,
  );
}

void main() {
  test(
    'the ring read is 2 to 6 points out from the glyph box, every point',
    () {
      final List<Color> samples = backgroundSamplesBehindGlyphs(
        sample: _bandedCapture(),
        outline: RRect.fromRectAndRadius(
          const Rect.fromLTWH(0, 0, 120, 120),
          const Radius.circular(8),
        ),
        glyphRects: const <Rect>[_glyph],
        overlayColor: black,
        overlayOpacity: 0,
      );
      final Map<Color, int> counts = <Color, int>{};
      for (final Color color in samples) {
        counts[color] = (counts[color] ?? 0) + 1;
      }
      expect(counts[_ink], isNull, reason: 'anti-aliased ink is never read');
      expect(counts[_inside], isNull, reason: 'the glyph box is never read');
      expect(counts[_beyond], isNull, reason: 'nothing past 6 points');
      // Each band is 2 points wide all around the 20 x 10 box: every point
      // of it read once (368 points, under the per-element cap of 600).
      expect(counts[_near], (24 + 4) * (14 + 4) - 24 * 14);
      expect(counts[_far], (24 + 8) * (14 + 8) - (24 + 4) * (14 + 4));
    },
  );
}
