import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/src/legibility/legibility_sampler.dart';

import 'support/test_values.dart';

// Glass too tight to leave a ring inside it is read just outside its
// outline: past the overlay's anti-aliased edge (1 point out), as far as 5
// points out, and never near a label (ink can spill past the edge). Each
// band of the capture is painted its own color, so the test sees exactly
// which points were read. The numbers are written out on purpose.

// Small enough that the ring stays under the sampler's 600-sample cap, so
// every point of it is read (past the cap the sampler keeps an even spread).
final RRect _glass = RRect.fromRectAndRadius(
  const Rect.fromLTWH(20, 20, 30, 14),
  const Radius.circular(4),
);
// A label touching the glass's left edge.
const Rect _label = Rect.fromLTWH(20, 24, 10, 6);
// Offset half a pixel, so each pixel is painted from exactly the point that
// reads it.
const Rect _captured = Rect.fromLTWH(-0.5, -0.5, 70, 54);

const Color _inside = Color(0xFF101010);
const Color _edge = Color(0xFF202020);
const Color _ring = Color(0xFF303030);
const Color _ringOuterPoint = Color(0xFF404040);
const Color _beyond = Color(0xFF505050);
const Color _ink = Color(0xFF606060);

Color _paintAt(Offset point) {
  if (_glass.contains(point)) return _inside;
  if (_label.inflate(2).contains(point)) return _ink;
  if (_glass.inflate(1).contains(point)) return _edge;
  if (_glass.inflate(4).contains(point)) return _ring;
  if (_glass.inflate(5).contains(point)) return _ringOuterPoint;
  return _beyond;
}

GlassPixelSample _bandedCapture() {
  final int width = _captured.width.toInt();
  final int height = _captured.height.toInt();
  final Uint8List rgba = Uint8List(width * height * bytesPerPixel);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      writeOpaquePixel(
        rgba,
        (y * width + x) * bytesPerPixel,
        _paintAt(Offset(x + _captured.left + 0.5, y + _captured.top + 0.5)),
      );
    }
  }
  return GlassPixelSample(
    region: _captured,
    scale: 1,
    width: width,
    height: height,
    rgba: rgba,
  );
}

void main() {
  test('a downscaled X axis does not skip rows on a denser Y axis', () {
    const int width = 10;
    const int height = 40;
    final Uint8List rgba = Uint8List(width * height * bytesPerPixel);
    for (int y = 0; y < height; y++) {
      for (int x = 0; x < width; x++) {
        writeOpaquePixel(
          rgba,
          (y * width + x) * bytesPerPixel,
          y % 4 == 2 ? white : _inside,
        );
      }
    }
    final List<Color> read = backgroundSamplesAroundGlass(
      sample: GlassPixelSample(
        region: const Rect.fromLTWH(0, 0, 20, 20),
        scale: 0.5,
        scaleY: 2,
        width: width,
        height: height,
        rgba: rgba,
      ),
      outline: RRect.fromRectAndRadius(
        const Rect.fromLTWH(5, 5, 10, 10),
        const Radius.circular(1),
      ),
      glyphRects: const <Rect>[],
    );
    expect(read.map((Color color) => color.toARGB32()).toSet(), <int>{
      white.toARGB32(),
      _inside.toARGB32(),
    });
  });

  test('the ring outside the glass is 1 to 5 points out and away from '
      'labels', () {
    final Set<int> read = backgroundSamplesAroundGlass(
      sample: _bandedCapture(),
      outline: _glass,
      glyphRects: const <Rect>[_label],
    ).map((Color color) => color.toARGB32()).toSet();
    expect(read, <int>{_ring.toARGB32(), _ringOuterPoint.toARGB32()});
  });
}
