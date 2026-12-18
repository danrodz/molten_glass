import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_layer.dart';
import 'package:molten_glass/src/legibility/legibility_sampler.dart';

import 'support/legibility_harness.dart';
import 'support/test_values.dart';

// The imitation plans from a capture of its own area. Its edge band and blur
// pull in what lies just outside the glass, so a capture of the area alone
// shows something the screen doesn't: inside the glass, the planner's
// capture must match the screen. Glass drawn scaled (Transform.scale,
// FittedBox, InteractiveViewer) must read its own points, not screen points.

const Size _screen = Size(800, 600);
const Offset _glassAt = Offset(100, 300);
// A dark strip right above the glass, where the edge band reaches.
const double _stripTop = 290;
const double _stripHeight = 8;
const Color _page = Color(0xFFF0F0F0);
const Color _strip = Color(0xFF202040);
// Sum of the three channel differences, in bytes, that still counts as the
// same pixel (rasterization noise).
const int _sameColorTolerance = 12;

int _channelDifference(double channel, ByteData bytes, int byte) {
  return ((channel * opaqueByte).round() - bytes.getUint8(byte)).abs();
}

void main() {
  for (final double drawnScale in <double>[1, 0.5, 2]) {
    testWidgets('the imitation plans from what the screen shows (drawn at '
        '$drawnScale)', (WidgetTester tester) async {
      await _expectCaptureMatchesScreen(tester, drawnScale);
    });
  }
}

Future<void> _expectCaptureMatchesScreen(
  WidgetTester tester,
  double drawnScale,
) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = _screen;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: <Widget>[
          const Positioned.fill(child: ColoredBox(color: _page)),
          const Positioned(
            left: 0,
            right: 0,
            top: _stripTop,
            height: _stripHeight,
            child: ColoredBox(color: _strip),
          ),
          Positioned(
            left: _glassAt.dx,
            top: _glassAt.dy,
            child: Transform.scale(
              scale: drawnScale,
              alignment: Alignment.topLeft,
              child: GlassButton(
                renderMode: GlassRenderMode.imitation,
                onPressed: () {},
                child: const Text('Chip'),
              ),
            ),
          ),
        ],
      ),
    ),
  );
  final RenderGlassLayer layer = firstGlassLayer(tester);
  final GlassPixelSample capture = (await tester.runAsync<GlassPixelSample?>(
    () => layer.captureFlutterPixels(1),
  ))!;
  final OffsetLayer viewLayer =
      tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  final ui.Image screen = viewLayer.toImageSync(Offset.zero & _screen);
  addTearDown(screen.dispose);
  final ByteData screenBytes = (await tester.runAsync<ByteData?>(
    () => screen.toByteData(),
  ))!;

  int differing = 0;
  for (int y = 0; y < layer.size.height; y++) {
    for (int x = 0; x < layer.size.width; x++) {
      final Offset point = Offset(x + 0.5, y + 0.5);
      final Color captured = capture.colorAt(point)!;
      final Offset onScreen = layer.localToGlobal(point);
      final int byte =
          ((onScreen.dy.floor() * _screen.width + onScreen.dx.floor())
              .toInt()) *
          bytesPerPixel;
      final int difference =
          _channelDifference(captured.r, screenBytes, byte + redByte) +
          _channelDifference(captured.g, screenBytes, byte + greenByte) +
          _channelDifference(captured.b, screenBytes, byte + blueByte);
      if (difference > _sameColorTolerance) differing++;
    }
  }
  expect(differing, 0);
}
