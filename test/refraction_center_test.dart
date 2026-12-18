import 'dart:ui' as ui;

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/src/imitation/glass_imitation_painter.dart';

void main() {
  // An element 90 points into its layer, painted 200 points into its
  // repaint boundary, whose band a merged neighbor cut 6 points short.
  final RRect outline = RRect.fromRectAndRadius(
    const Rect.fromLTWH(90, 0, 64, 64),
    const Radius.circular(32),
  );
  const Rect bandBounds = Rect.fromLTWH(96, 0, 58, 64);
  const Offset paintOffset = Offset(40, 200);

  test('Skia and CanvasKit: the center in painting coordinates', () {
    expect(
      refractionCenterForSkia(outline: outline, paintOffset: paintOffset),
      const Offset(162, 232),
    );
  });

  test("Impeller: the center in the band's own bounds", () {
    expect(
      refractionCenterForImpeller(outline: outline, bandBounds: bandBounds),
      const Offset(26, 32),
    );
  });

  test('the backend in use picks its convention', () {
    // Widget tests never render with Impeller.
    expect(ui.ImageFilter.isShaderFilterSupported, isFalse);
    expect(
      glassRefractionCenter(
        outline: outline,
        bandBounds: bandBounds,
        paintOffset: paintOffset,
      ),
      const Offset(162, 232),
    );
  });
}
