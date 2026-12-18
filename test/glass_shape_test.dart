import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

void main() {
  const Rect wideBox = Rect.fromLTWH(10, 20, 200, 50);

  test('a capsule fills its box with half the shorter side as radius', () {
    const GlassShape capsule = GlassShape.capsule();
    expect(capsule.resolveFrame(wideBox), wideBox);
    expect(capsule.resolveCornerRadius(wideBox), 25);
  });

  test('a circle is the centered square that fits the box', () {
    const GlassShape circle = GlassShape.circle();
    final Rect frame = circle.resolveFrame(wideBox);
    expect(frame, const Rect.fromLTWH(85, 20, 50, 50));
    expect(circle.resolveCornerRadius(frame), 25);
  });

  test('a rounded rectangle keeps its radius unless the box is too small', () {
    const GlassShape rounded = GlassShape.roundedRectangle(cornerRadius: 12);
    expect(rounded.resolveCornerRadius(wideBox), 12);
    const GlassShape huge = GlassShape.roundedRectangle(cornerRadius: 80);
    expect(huge.resolveCornerRadius(wideBox), 25);
  });

  test('shapes compare by kind and radius', () {
    expect(const GlassShape.capsule(), const GlassShape.capsule());
    expect(
      const GlassShape.roundedRectangle(cornerRadius: 8),
      isNot(const GlassShape.roundedRectangle(cornerRadius: 9)),
    );
    expect(const GlassShape.circle(), isNot(const GlassShape.capsule()));
  });
}
