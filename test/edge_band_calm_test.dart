import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'support/pixel_reading.dart';

// The edge band reads no more colorful than what is behind the glass, the
// same as the body.

const Color _saturatedBackdrop = Color(0xFFC0609A);
const Size _screenSize = Size(400, 240);
const Rect _glassRect = Rect.fromLTWH(100, 60, 200, 120);
// The band starts at the outline; its first pixel is the specular rim.
const double _rimClearance = 2;
const double _bandSampleWidth = 6;

void main() {
  for (final (name, style, look) in [
    ('Regular', GlassStyle.regular, null),
    ('Classic Clear', GlassStyle.clear, GlassLook.classicClear),
  ]) {
    testWidgets(
      'the $name edge band is no more colorful than what is behind it',
      (final WidgetTester tester) async {
        tester.view.physicalSize = _screenSize;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Stack(
              children: <Widget>[
                const Positioned.fill(
                  child: ColoredBox(color: _saturatedBackdrop),
                ),
                Positioned.fromRect(
                  rect: _glassRect,
                  child: GlassSurface(
                    style: style,
                    look: look,
                    shape: const GlassShape.roundedRectangle(cornerRadius: 8),
                    adaptiveLegibility: false,
                    renderMode: GlassRenderMode.flutter,
                    child: const SizedBox.expand(),
                  ),
                ),
              ],
            ),
          ),
        );
        final RenderView view = tester.binding.renderViews.first;
        final OffsetLayer layer = view.debugLayer! as OffsetLayer;
        late double outside;
        late double leftBand;
        late double rightBand;
        await tester.runAsync(() async {
          final ui.Image image = await layer.toImage(Offset.zero & _screenSize);
          final ByteData pixels = (await image.toByteData())!;
          final double top = _glassRect.top + 40;
          final double bottom = _glassRect.bottom - 40;
          outside = meanChroma(
            pixels,
            image.width,
            const Rect.fromLTRB(20, 20, 80, 50),
          );
          leftBand = meanChroma(
            pixels,
            image.width,
            Rect.fromLTRB(
              _glassRect.left + _rimClearance,
              top,
              _glassRect.left + _rimClearance + _bandSampleWidth,
              bottom,
            ),
          );
          rightBand = meanChroma(
            pixels,
            image.width,
            Rect.fromLTRB(
              _glassRect.right - _rimClearance - _bandSampleWidth,
              top,
              _glassRect.right - _rimClearance,
              bottom,
            ),
          );
          image.dispose();
        });
        expect(outside, greaterThan(0.3), reason: 'the backdrop is colorful');
        expect(leftBand, lessThanOrEqualTo(outside), reason: 'left band');
        expect(rightBand, lessThanOrEqualTo(outside), reason: 'right band');
      },
    );
  }
}
