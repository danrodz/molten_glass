import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';

import 'support/legibility_harness.dart';

// A foregroundColor that
// happens to be the layer's own soft dark (same RGB, alpha at or below the
// layer's) is read back from the label as the layer's color, so only the
// request's fixedForeground tells the planner the label is fixed. Without
// it the planner picks the light label for a dark backdrop, while the
// developer's dark label is what is drawn.

const Color _developerSoftDark = Color(0xC21C1C1E);
const Color _darkBackdrop = Color(0xFF303030);
const double _textFloor = 4.5;

void main() {
  testWidgets('a foregroundColor equal to the layer soft dark is planned '
      'for, over a dark backdrop', (WidgetTester tester) async {
    await tester.pumpWidget(
      legibilityHost(
        GlassButton(
          onPressed: () {},
          foregroundColor: _developerSoftDark,
          child: const Text('Go'),
        ),
      ),
    );
    await applySolidSample(tester, _darkBackdrop);
    final LegibilityPlan plan = firstGlassMember(tester).legibilityState.plan;
    expect(labelColorOf(tester, 'Go'), _developerSoftDark);
    final double drawnContrast = worstCaseContrast(
      foreground: _developerSoftDark,
      backgrounds: const <Color>[_darkBackdrop],
      overlay: plan.overlayColor,
      opacity: plan.overlayOpacity,
    );
    expect(drawnContrast, greaterThanOrEqualTo(_textFloor), reason: '$plan');
  });
}
