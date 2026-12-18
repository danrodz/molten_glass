// An icon faded by its theme is planned exactly as drawn: the plan's expected
// contrast is the contrast of the icon at its drawn alpha.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/color_math.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';

import 'support/legibility_harness.dart';

const IconData _star = IconData(0xE838);
const double _measurementTolerance = 0.05;

double _drawnContrast(WidgetTester tester, Color label, Color backdrop) {
  final LegibilityPlan plan = firstGlassMember(tester).legibilityState.plan;
  final Color glass = compositeOver(
    backdrop,
    plan.overlayColor,
    plan.overlayOpacity,
  );
  final Color drawn = compositeOver(glass, label.withValues(alpha: 1), label.a);
  return contrastRatio(relativeLuminance(drawn), relativeLuminance(glass));
}

Color _drawnIconColor(WidgetTester tester) {
  return tester
      .widget<RichText>(
        find.descendant(of: find.byType(Icon), matching: find.byType(RichText)),
      )
      .text
      .style!
      .color!;
}

void main() {
  // Mid grey: a backdrop where the plan needs an overlay for the faded icon
  // (over very light or dark backdrops the plan can need none).
  for (final Color backdrop in const <Color>[Color(0xFF808080)]) {
    testWidgets('an icon faded by its theme is planned at its drawn contrast '
        'over ${backdrop.toARGB32().toRadixString(16)}', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        legibilityHost(
          GlassButton(
            onPressed: () {},
            child: IconTheme.merge(
              data: const IconThemeData(opacity: 0.5),
              child: const Icon(_star),
            ),
          ),
        ),
      );
      await applySolidSample(tester, backdrop);
      final Color drawn = _drawnIconColor(tester);
      expect(
        _drawnContrast(tester, drawn, backdrop),
        closeTo(
          firstGlassMember(tester).legibilityState.plan.expectedContrast,
          _measurementTolerance,
        ),
      );
    });
  }
}
