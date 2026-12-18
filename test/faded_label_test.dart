import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/color_math.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';

import 'support/legibility_harness.dart';

// A theme can fade the glass's label color on its way to the glyph (an icon
// theme with an opacity, a faded copy of the soft dark). Such a label still
// takes the glass's color, so it must be planned as it is drawn.

const Color _midGrey = Color(0xFF808080);
const double _iconTarget = 3.35;
// How far the planned contrast may sit from the one drawn (rounding of
// the composite).
const double _measurementTolerance = 0.05;
const IconData _star = IconData(0xE838);

/// The contrast of [label], as drawn, over [backdrop] seen through the
/// element's planned overlay.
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

Color _drawnColorOf(WidgetTester tester, Finder label) {
  return tester
      .widget<RichText>(
        find.descendant(of: label, matching: find.byType(RichText)),
      )
      .text
      .style!
      .color!;
}

void main() {
  testWidgets('an icon faded by its theme is planned as drawn', (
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
    await applySolidSample(tester, _midGrey);
    final Color drawn = _drawnColorOf(tester, find.byType(Icon));
    expect(drawn.a, lessThan(0.5));
    expect(
      _drawnContrast(tester, drawn, _midGrey),
      greaterThanOrEqualTo(_iconTarget - _measurementTolerance),
    );
  });

  testWidgets('a faded copy of the soft dark on text is the developer\'s, '
      'planned as drawn', (WidgetTester tester) async {
    const Color fadedDark = Color(0x991C1C1E);
    await tester.pumpWidget(
      legibilityHost(
        GlassButton(
          onPressed: () {},
          child: const Text('Faded', style: TextStyle(color: fadedDark)),
        ),
      ),
    );
    await applySolidSample(tester, _midGrey);
    expect(_drawnColorOf(tester, find.text('Faded')), fadedDark);
    // Dark at 60% can't reach 4.85:1 on any backdrop (its best is 4.56 on
    // white); what matters is that the plan is made for it as drawn, not
    // for an opaque dark it isn't.
    expect(
      _drawnContrast(tester, fadedDark, _midGrey),
      closeTo(
        firstGlassMember(tester).legibilityState.plan.expectedContrast,
        _measurementTolerance,
      ),
    );
  });
}
