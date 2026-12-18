import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_layer.dart';
import 'package:molten_glass/src/legibility/legibility_sampler.dart';

const Size _screen = Size(800, 600);
const Offset _glassAt = Offset(100, 300);

void main() {
  for (final double drawnScale in <double>[1, 0.5, 2]) {
    testWidgets('scaled layer $drawnScale', (final WidgetTester tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = _screen;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Stack(
            children: <Widget>[
              // Top half dark, bottom half light: where the planner reads
              // matters.
              const Positioned.fill(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Expanded(child: ColoredBox(color: Color(0xFF101018))),
                    Expanded(child: ColoredBox(color: Color(0xFFF4F4F4))),
                  ],
                ),
              ),
              Positioned(
                left: _glassAt.dx,
                top: _glassAt.dy - 20,
                child: Transform.scale(
                  scaleX: drawnScale,
                  scaleY: 1,
                  alignment: Alignment.topLeft,
                  child: GlassButton(
                    renderMode: GlassRenderMode.flutter,
                    onPressed: () {},
                    child: const SizedBox(width: 240, height: 120),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      final RenderGlassLayer layer = tester
          .renderObjectList<RenderGlassLayer>(
            find.byWidgetPredicate(
              (final Widget w) =>
                  w.runtimeType.toString() == '_GlassLayerRenderWidget',
            ),
          )
          .first;
      final GlassPixelSample capture = (await tester
          .runAsync<GlassPixelSample?>(() => layer.captureFlutterPixels(1)))!;
      final OffsetLayer viewLayer =
          tester.binding.renderViews.first.debugLayer! as OffsetLayer;
      final ui.Image screen = viewLayer.toImageSync(Offset.zero & _screen);
      final ByteData bytes = (await tester.runAsync<ByteData?>(
        () => screen.toByteData(),
      ))!;
      screen.dispose();
      int differing = 0;
      int total = 0;
      for (int y = 0; y < layer.size.height; y += 2) {
        for (int x = 0; x < layer.size.width; x += 2) {
          final Offset point = Offset(x + 0.5, y + 0.5);
          final Color? captured = capture.colorAt(point);
          final Offset onScreen = layer.localToGlobal(point);
          if (!(Offset.zero & _screen).contains(onScreen)) continue;
          final int byte =
              ((onScreen.dy.floor() * _screen.width + onScreen.dx.floor())
                  .toInt()) *
              4;
          total++;
          if (captured == null) {
            differing++;
            continue;
          }
          final int d =
              ((captured.r * 255).round() - bytes.getUint8(byte)).abs() +
              ((captured.g * 255).round() - bytes.getUint8(byte + 1)).abs() +
              ((captured.b * 255).round() - bytes.getUint8(byte + 2)).abs();
          if (d > 24) differing++;
        }
      }
      expect(total, 10080);
      expect(
        differing,
        0,
        reason: 'Capture must read both screen axes at their drawn scale.',
      );
    });
  }
}
