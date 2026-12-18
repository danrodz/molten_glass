// A developer's translucent icon color in a hue of its own stays the
// developer's, and doesn't fade the plan of the labels beside it.
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';

void main() {
  test("a developer's translucent icon color is not the layer's", () {
    const Color translucentRed = Color(0x80FF3B30);
    const Color translucentGrey = Color(0x801C1C1F);
    expect(isLayerForeground(translucentRed, mayBeFaded: true), isFalse);
    expect(isLayerForeground(translucentGrey, mayBeFaded: true), isFalse);
    expect(layerForegroundStrength(translucentRed), 1);
  });
}
