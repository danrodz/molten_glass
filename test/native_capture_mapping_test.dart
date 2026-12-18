import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_layer.dart';
import 'package:molten_glass/src/legibility/legibility_sampler.dart';
import 'package:molten_glass/src/platform/glass_channel_protocol.dart';
import 'package:molten_glass/src/render_box_on_screen.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/legibility_harness.dart';
import 'support/test_values.dart';

// The native view answers a capture of the screen area Dart asks for. A
// layer drawn scaled must read that answer in its own points: each of its
// points has to find the pixel the screen shows there.

const Offset _glassAt = Offset(40, 300);
const double _halfScale = 0.5;

/// A native answer whose red and green channels encode screen coordinates.
Map<Object?, Object?> _screenCoordinatesAnswer(MethodCall call) {
  final Map<Object?, Object?> arguments =
      call.arguments! as Map<Object?, Object?>;
  final double scale = (arguments[GlassChannelKey.scale]! as num).toDouble();
  final Map<Object?, Object?> area =
      arguments[GlassChannelKey.area]! as Map<Object?, Object?>;
  final double left = (area[GlassChannelKey.x]! as num).toDouble();
  final double top = (area[GlassChannelKey.y]! as num).toDouble();
  final int width = ((area[GlassChannelKey.width]! as num) * scale).ceil();
  final int height = ((area[GlassChannelKey.height]! as num) * scale).ceil();
  final Uint8List pixels = Uint8List(width * height * bytesPerPixel);
  for (int y = 0; y < height; y++) {
    final int screenY = (top + (y + 0.5) / scale).floor();
    for (int x = 0; x < width; x++) {
      final int screenX = (left + (x + 0.5) / scale).floor();
      writeOpaquePixel(
        pixels,
        (y * width + x) * bytesPerPixel,
        Color.fromARGB(opaqueByte, screenX, screenY % 256, 0),
      );
    }
  }
  return <Object?, Object?>{
    GlassChannelKey.width: width,
    GlassChannelKey.height: height,
    GlassChannelKey.scale: scale,
    GlassChannelKey.pixels: pixels,
  };
}

void main() {
  for (final double scaleY in <double>[_halfScale, 2]) {
    testWidgetsOnIos('native capture at x=$_halfScale, y=$scaleY', (
      WidgetTester tester,
      FakeIosPlatformViews views,
    ) async {
      views.sampleAnswer = _screenCoordinatesAnswer;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: <Widget>[
              Positioned(
                left: _glassAt.dx,
                top: _glassAt.dy,
                child: Transform.scale(
                  scaleX: _halfScale,
                  scaleY: scaleY,
                  alignment: Alignment.topLeft,
                  child: GlassButton(
                    onPressed: () {},
                    child: const SizedBox(width: 400, height: 40),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pump();
      final RenderGlassLayer layer = firstGlassLayer(tester);
      final GlassPixelSample sample = (await layer.controller.capturePixels(
        1,
      ))!;
      for (double y = 10.5; y < layer.size.height; y += 7) {
        for (double x = 10.5; x < layer.size.width; x += 50) {
          final Offset point = Offset(x, y);
          final Offset screen = layer.localToGlobal(point);
          final Color read = sample.colorAt(point)!;
          expect(
            (read.r * opaqueByte).round(),
            screen.dx.floor(),
            reason: '$point',
          );
          expect(
            (read.g * opaqueByte).round(),
            closeTo(screen.dy.floor() % 256, 1),
            reason: '$point',
          );
        }
      }
    });
  }

  testWidgetsOnIos('the native capture reaches past the layer as far as the '
      'ring outside the glass', (
    WidgetTester tester,
    FakeIosPlatformViews views,
  ) async {
    views.answerSolid(white);
    await tester.pumpWidget(
      hostForTest(GlassButton(onPressed: () {}, child: const Text('Go'))),
    );
    await tester.pump();
    final RenderGlassLayer layer = firstGlassLayer(tester);
    await layer.controller.capturePixels(1);
    final MethodCall request = views.viewCalls.lastWhere(
      (MethodCall call) => call.method == GlassChannelMethod.sample,
    );
    final Map<Object?, Object?> area =
        (request.arguments! as Map<Object?, Object?>)[GlassChannelKey.area]!
            as Map<Object?, Object?>;
    // 5 points: past the overlay's 1-point edge, one 4-point ring wide.
    const double reach = 5;
    final Rect expected = layer.rectOnScreen(
      (Offset.zero & layer.size).inflate(reach),
    );
    expect(area[GlassChannelKey.x], closeTo(expected.left, 1e-9));
    expect(area[GlassChannelKey.y], closeTo(expected.top, 1e-9));
    expect(area[GlassChannelKey.width], closeTo(expected.width, 1e-9));
    expect(area[GlassChannelKey.height], closeTo(expected.height, 1e-9));
  });
}
