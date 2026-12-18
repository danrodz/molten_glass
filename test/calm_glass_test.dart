import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';
import 'support/pixel_reading.dart';

// Moderately saturated, like the checkers and stripes behind the tab bar:
// a saturation boost has room to make these glow, which is what hurt.
const Color _neonPink = Color(0xFFC0609A);
const Color _acidGreen = Color(0xFF6FA860);
// Broad stripes, like the tab bar case: blur can't average pink and green
// into gray away from their boundary, so only the glass's own treatment of
// color decides how saturated the inside looks.
const double _stripeWidth = 100;
const Size _screenSize = Size(400, 240);
const Rect _glassRect = Rect.fromLTWH(100, 80, 200, 100);

// Sample columns 30 px clear of each stripe boundary (more than 3 sigma of
// the regular glass's blur), inside one green and one pink stripe.
const List<(double left, double right)> _sampleColumns = <(double, double)>[
  (130, 170),
  (230, 270),
];

/// The saturated pink and green stripes from the harsh tab bar case.
class _NeonStripes extends CustomPainter {
  const _NeonStripes();

  @override
  void paint(Canvas canvas, Size size) {
    for (double x = 0; x < size.width; x += _stripeWidth * 2) {
      canvas.drawRect(
        Rect.fromLTWH(x, 0, _stripeWidth, size.height),
        Paint()..color = _neonPink,
      );
      canvas.drawRect(
        Rect.fromLTWH(x + _stripeWidth, 0, _stripeWidth, size.height),
        Paint()..color = _acidGreen,
      );
    }
  }

  @override
  bool shouldRepaint(_NeonStripes oldDelegate) => false;
}

Future<(double inside, double outside)> _chromaInsideAndOutside(
  WidgetTester tester,
  GlassStyle style,
) async {
  tester.view.physicalSize = _screenSize;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Stack(
        children: <Widget>[
          const Positioned.fill(child: CustomPaint(painter: _NeonStripes())),
          Positioned.fromRect(
            rect: _glassRect,
            child: GlassSurface(
              style: style,
              adaptiveLegibility: false,
              renderMode: GlassRenderMode.imitation,
              child: const SizedBox.expand(),
            ),
          ),
        ],
      ),
    ),
  );
  final RenderView view = tester.binding.renderViews.first;
  final OffsetLayer layer = view.debugLayer! as OffsetLayer;
  late double inside;
  late double outside;
  await tester.runAsync(() async {
    final ui.Image image = await layer.toImage(Offset.zero & _screenSize);
    final ByteData pixels = (await image.toByteData())!;
    // Inside, away from the rim and the edge band; outside, the same stripes
    // above the glass.
    double insideTotal = 0;
    double outsideTotal = 0;
    for (final (double left, double right) in _sampleColumns) {
      insideTotal += meanChroma(
        pixels,
        image.width,
        Rect.fromLTRB(left, _glassRect.top + 30, right, _glassRect.bottom - 30),
      );
      outsideTotal += meanChroma(
        pixels,
        image.width,
        Rect.fromLTRB(left, 10, right, 60),
      );
    }
    inside = insideTotal / _sampleColumns.length;
    outside = outsideTotal / _sampleColumns.length;
    image.dispose();
  });
  return (inside, outside);
}

void main() {
  for (final GlassStyle style in GlassStyle.values) {
    testWidgets('${style.name} glass is calmer than the neon behind it', (
      WidgetTester tester,
    ) async {
      final (double inside, double outside) = await _chromaInsideAndOutside(
        tester,
        style,
      );
      expect(outside, greaterThan(0.25), reason: 'the stripes are colorful');
      expect(
        inside,
        lessThan(outside),
        reason: 'inside $inside, outside $outside',
      );
    });
  }

  test('the default labels are softened, not flat black or white', () {
    expect(darkForeground.a, lessThan(0.85));
    expect(darkForeground.toARGB32(), isNot(0xFF000000));
    expect(lightForeground.a, lessThan(1));
  });

  testWidgets('a label on light glass is the softened dark, not #000', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          color: const Color(0xFFF2F4F7),
          child: Center(
            child: GlassButton(
              renderMode: GlassRenderMode.imitation,
              onPressed: () {},
              child: const Text('Calm'),
            ),
          ),
        ),
      ),
    );
    await tester.runAsync(GlassLegibilityTesting.sampleNow);
    await tester.pump();
    final RichText label = tester.widget<RichText>(
      find.descendant(of: find.text('Calm'), matching: find.byType(RichText)),
    );
    final Color color = label.text.style!.color!;
    expect(color, darkForeground);
    expect(color.a, lessThan(1));
  });
}
