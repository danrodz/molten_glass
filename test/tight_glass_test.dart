import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_layer.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';
import 'package:molten_glass/src/legibility/legibility_sampler.dart';

import 'support/legibility_harness.dart';
import 'support/test_values.dart';

// Glass with little or no room between a label and its edge. The sample
// ring normally starts 2 pt out from the label; at 3 pt or less of padding
// it holds nothing, and what lies just outside the glass is read instead,
// as the glass shows it near its edge.

Widget _tightSurface(double padding, {bool highContrast = false}) {
  return legibilityHost(
    GlassSurface(padding: EdgeInsets.all(padding), child: const Text('Tight')),
    highContrast: highContrast,
  );
}

void main() {
  for (final double padding in <double>[1, 2]) {
    testWidgets('a label $padding pt from the edge is still planned', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(_tightSurface(padding));
      await applySolidSample(tester, white);
      expect(
        firstGlassMember(tester).legibilityState.plan.foreground,
        darkForeground,
      );
    });
  }

  for (final double padding in <double>[0, 1, 2]) {
    testWidgets('a label $padding pt from the edge frosts under Increase '
        'Contrast', (WidgetTester tester) async {
      await tester.pumpWidget(_tightSurface(padding, highContrast: true));
      await applySolidSample(tester, white);
      expect(
        firstGlassMember(tester).legibilityState.plan.overlayOpacity,
        greaterThanOrEqualTo(0.86),
      );
    });
  }

  testWidgets('a tight label is planned for the glass it sits on, not the '
      'bare backdrop', (WidgetTester tester) async {
    // Bare, this grey would take a light label; the glass near its edge
    // (lifted, milky, under the edge glow) is light enough for a dark one.
    const Color midGrey = Color(0xFF606060);
    await tester.pumpWidget(_tightSurface(2));
    await applySolidSample(tester, midGrey);
    expect(
      firstGlassMember(tester).legibilityState.plan.foreground,
      darkForeground,
    );
  });

  testWidgets('tight glass whose capture shows nothing around it still '
      'frosts under Increase Contrast', (WidgetTester tester) async {
    await tester.pumpWidget(_tightSurface(0, highContrast: true));
    final RenderGlassLayer layer = firstGlassLayer(tester);
    final int width = layer.size.width.ceil();
    final int height = layer.size.height.ceil();
    // Only the layer itself, nothing outside it.
    layer.controller.applyLegibilitySample(
      GlassPixelSample(
        region: Offset.zero & layer.size,
        scale: 1,
        width: width,
        height: height,
        rgba: solidRgba(width, height, white),
      ),
    );
    await tester.pump();
    expect(
      firstGlassMember(tester).legibilityState.plan.overlayOpacity,
      greaterThanOrEqualTo(0.86),
    );
  });
}
