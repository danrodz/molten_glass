import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/color_math.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/legibility_harness.dart';

const Size _screen = Size(400, 300);
const String _label = 'Tight glass';
const String _font = 'GlassContrastTest';

void main() {
  String? fontFamily;
  setUpAll(() async {
    final File arial = File('/System/Library/Fonts/Supplemental/Arial.ttf');
    if (!arial.existsSync()) return;
    final Uint8List bytes = arial.readAsBytesSync();
    await (FontLoader(
      _font,
    )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
    fontFamily = _font;
  });

  for (final GlassStyle style in GlassStyle.values) {
    for (final Color tint in <Color>[opaqueBlack, opaqueWhite]) {
      for (final double padding in <double>[1, 2, 3, 8]) {
        testWidgets('$style tint $tint, $padding pt label contrast', (
          tester,
        ) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = _screen;
          addTearDown(tester.view.reset);

          Widget scene({required bool showLabel}) {
            return Directionality(
              textDirection: TextDirection.ltr,
              child: Stack(
                children: <Widget>[
                  Positioned.fill(
                    child: ColoredBox(
                      color: tint == opaqueBlack ? opaqueWhite : opaqueBlack,
                    ),
                  ),
                  Positioned(
                    left: 100,
                    top: 100,
                    child: GlassSurface(
                      padding: EdgeInsets.all(padding),
                      shape: const GlassShape.roundedRectangle(cornerRadius: 0),
                      tint: tint,
                      style: style,
                      renderMode: GlassRenderMode.imitation,
                      child: Visibility(
                        visible: showLabel,
                        maintainState: true,
                        maintainAnimation: true,
                        maintainSize: true,
                        child: Text(
                          _label,
                          style: TextStyle(
                            fontFamily: fontFamily,
                            fontSize: 15,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }

          await tester.pumpWidget(scene(showLabel: true));
          for (int sample = 0; sample < 5; sample++) {
            await tester.runAsync(GlassLegibilityTesting.sampleNow);
            await tester.pump();
          }
          final Color foreground = labelColorOf(tester, _label)!;
          final Rect box = tester.getRect(find.text(_label));
          final ByteData inked = await _pixels(tester);
          await tester.pumpWidget(scene(showLabel: false));
          final ByteData clean = await _pixels(tester);
          final List<double> contrasts = _glyphContrasts(
            box,
            inked,
            clean,
            foreground,
          );
          expect(contrasts.length, greaterThan(20));
          expect(
            contrasts[(contrasts.length * .05).floor()],
            greaterThanOrEqualTo(4.5),
          );
        });
      }
    }
  }

  testWidgetsOnIos('tight native glass plans from its configured tint', (
    tester,
    views,
  ) async {
    views.answerSolid(opaqueWhite);
    await tester.pumpWidget(
      legibilityHost(
        const GlassSurface(
          padding: EdgeInsets.all(1),
          shape: GlassShape.roundedRectangle(cornerRadius: 0),
          tint: opaqueBlack,
          child: Text(_label, style: TextStyle(fontSize: 15)),
        ),
      ),
    );
    await untilNextSample(tester, views);
    await tester.pump();
    expect(relativeLuminance(labelColorOf(tester, _label)!), greaterThan(0.9));
  });
}

List<double> _glyphContrasts(
  Rect box,
  ByteData inked,
  ByteData clean,
  Color foreground,
) {
  final List<double> contrasts = <double>[];
  for (int y = box.top.ceil(); y < box.bottom.floor(); y++) {
    for (int x = box.left.ceil(); x < box.right.floor(); x++) {
      final int byte = (y * _screen.width.toInt() + x) * 4;
      if ((inked.getUint8(byte) - clean.getUint8(byte)).abs() < 25) continue;
      final Color background = Color.fromARGB(
        255,
        clean.getUint8(byte),
        clean.getUint8(byte + 1),
        clean.getUint8(byte + 2),
      );
      final Color drawn = compositeOver(
        background,
        foreground.withValues(alpha: 1),
        foreground.a,
      );
      contrasts.add(
        contrastRatio(relativeLuminance(drawn), relativeLuminance(background)),
      );
    }
  }
  return contrasts..sort();
}

Future<ByteData> _pixels(WidgetTester tester) async {
  final OffsetLayer layer =
      tester.binding.renderViews.first.debugLayer! as OffsetLayer;
  final ui.Image image = layer.toImageSync(Offset.zero & _screen);
  try {
    return (await tester.runAsync(image.toByteData))!;
  } finally {
    image.dispose();
  }
}
