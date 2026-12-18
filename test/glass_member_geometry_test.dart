import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_member_geometry.dart';

void main() {
  const GlassMemberGeometry tintedCircle = GlassMemberGeometry(
    identifier: 7,
    bounds: Rect.fromLTWH(10, 20, 60, 44),
    shape: GlassShape.circle(),
    style: GlassStyle.clear,
    tint: Color(0xFF0A84FF),
    interactive: true,
    tappable: false,
  );

  test('the channel map carries every parameter the Swift side reads', () {
    expect(tintedCircle.toChannelMap(), <String, Object?>{
      'id': 7,
      'x': 18.0,
      'y': 20.0,
      'width': 44.0,
      'height': 44.0,
      'shape': 'circle',
      'cornerRadius': 22.0,
      'style': 'clear',
      'tint': 0xFF0A84FF,
      'interactive': true,
      'tappable': false,
      'clip': null,
    });
  });

  test('untinted glass sends a null tint', () {
    final Map<String, Object?> map = tintedCircle
        .copyWithoutTintForTest()
        .toChannelMap();
    expect(map.containsKey('tint'), isTrue);
    expect(map['tint'], isNull);
  });

  test('the payload wraps the container spacing and the shapes', () {
    final Map<String, Object?> payload = encodeGlassLayerPayload(
      containerSpacing: 16,
      members: const <GlassMemberGeometry>[tintedCircle],
    );
    expect(payload['containerSpacing'], 16);
    expect(payload['shapes'], hasLength(1));
    expect(
      encodeGlassLayerPayload(
        containerSpacing: null,
        members: const <GlassMemberGeometry>[],
      ),
      <String, Object?>{'containerSpacing': null, 'shapes': <Object?>[]},
    );
  });

  test('a press grows the drawn outline around its center', () {
    final GlassMemberGeometry pressed = tintedCircle.withPressProgress(1);
    expect(pressed.displayedBounds.center, tintedCircle.bounds.center);
    expect(
      pressed.displayedBounds.width,
      closeTo(60 * (1 + glassPressedScaleIncrease), 0.0001),
    );
    // A visible growth, not just a formula: at least 3% at full press.
    expect(pressed.displayedBounds.width, greaterThan(60 * 1.03));
    expect(pressed.displayedBounds.height, greaterThan(44 * 1.03));
    expect(tintedCircle.displayedBounds, tintedCircle.bounds);
  });

  test('press progress never reaches the native payload', () {
    expect(
      tintedCircle.withPressProgress(0.5).toChannelMap(),
      tintedCircle.toChannelMap(),
    );
  });
}

extension on GlassMemberGeometry {
  GlassMemberGeometry copyWithoutTintForTest() {
    return GlassMemberGeometry(
      identifier: identifier,
      bounds: bounds,
      shape: shape,
      style: style,
      tint: null,
      interactive: interactive,
      tappable: tappable,
    );
  }
}
