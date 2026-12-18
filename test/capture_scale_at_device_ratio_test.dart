// On a phone (device pixel ratio 3) the capture is a whole number of pixels
// over a region a fraction of a point wider or narrower, so its scale must be
// read from the image over the region, not taken from the request, or reads
// drift up to a pixel toward the far edge.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_layer.dart';
import 'package:molten_glass/src/legibility/legibility_sampler.dart';

import 'support/legibility_harness.dart';

const double _phoneRatio = 3;
const Size _screenPoints = Size(390, 844);
const double _scaleTolerance = 1e-9;

void main() {
  for (final Offset glassAt in const <Offset>[
    Offset(100.2, 300.4),
    Offset(37.5, 120.1),
  ]) {
    testWidgets('at a phone pixel ratio the sample maps its region onto the '
        'whole image (glass at $glassAt)', (WidgetTester tester) async {
      tester.view.devicePixelRatio = _phoneRatio;
      tester.view.physicalSize = _screenPoints * _phoneRatio;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: <Widget>[
              const Positioned.fill(
                child: ColoredBox(color: Color(0xFF808080)),
              ),
              Positioned(
                left: glassAt.dx,
                top: glassAt.dy,
                child: GlassButton(
                  renderMode: GlassRenderMode.imitation,
                  onPressed: () {},
                  child: const Text('Chip'),
                ),
              ),
            ],
          ),
        ),
      );
      final RenderGlassLayer layer = firstGlassLayer(tester);
      final GlassPixelSample capture = (await tester
          .runAsync<GlassPixelSample?>(() => layer.captureFlutterPixels(1)))!;
      expect(
        capture.region.width * capture.scale,
        closeTo(capture.width, _scaleTolerance),
      );
      // The far corner of the region is the last pixel, not past it.
      final Offset farCorner =
          capture.region.bottomRight - const Offset(0.01, 0.01);
      expect(capture.colorAt(farCorner), isNotNull);
      expect(
        ((farCorner.dx - capture.region.left) * capture.scale).floor(),
        capture.width - 1,
      );
    });
  }
}
