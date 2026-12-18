import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/legibility/label_classification.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';

import 'support/legibility_harness.dart';

// Smaller legibility rules: icons in every private use plane, frost without
// labels turning off with the setting, and a shared overlay for mixed label
// colors that is the least one reaching the floor.

const Color _midBackdrop = Color(0xFF808080);

void main() {
  test('icons in the last private use plane are icons', () {
    expect(isIconText(TextSpan(text: String.fromCharCode(0x100000))), isTrue);
    expect(isIconText(TextSpan(text: String.fromCharCode(0x10FFFD))), isTrue);
    expect(isIconText(TextSpan(text: String.fromCharCode(0x10FFFE))), isFalse);
  });

  testWidgets('glass with nothing to read clears its frost when Increase '
      'Contrast turns off', (WidgetTester tester) async {
    Widget screen({required bool highContrast}) => legibilityHost(
      const GlassSurface(child: SizedBox(width: 120, height: 80)),
      highContrast: highContrast,
    );
    await tester.pumpWidget(screen(highContrast: true));
    await applySolidSample(tester, _midBackdrop);
    expect(
      firstGlassMember(tester).legibilityState.plan.overlayOpacity,
      greaterThanOrEqualTo(0.86),
    );
    await tester.pumpWidget(screen(highContrast: false));
    await applyCapturedSample(tester, _midBackdrop);
    expect(firstGlassMember(tester).legibilityState.plan.overlayOpacity, 0);
  });

  test('a shared overlay is the least that reaches the floor, to 0.02 '
      '(the least intervention)', () {
    // A brand-red icon beside a free label over mid grey: one overlay for
    // both. Scan every opacity finely, on both sides, for the least that
    // brings every color present to the target.
    const Color brandRed = Color(0xFFE53935);
    const List<Color> backgrounds = <Color>[Color(0xFFC8C8C8)];
    const double target = 3.35;
    final LegibilityPlan plan = planLabels(
      backgrounds: backgrounds,
      target: target,
      developerColors: const <Color>[brandRed],
    );
    double least = double.infinity;
    for (final Color free in <Color>[lightForeground, darkForeground]) {
      for (final Color overlay in <Color>[
        darkeningOverlay,
        lighteningOverlay,
      ]) {
        for (int step = 0; step <= 720; step++) {
          final double opacity = step / 1000;
          final double worst = <Color>[brandRed, free]
              .map(
                (Color label) => worstCaseContrast(
                  foreground: label,
                  backgrounds: backgrounds,
                  overlay: overlay,
                  opacity: opacity,
                ),
              )
              .reduce((double a, double b) => a < b ? a : b);
          if (worst >= target) {
            if (opacity < least) least = opacity;
            break;
          }
        }
      }
    }
    expect(least, greaterThan(0.1), reason: 'the case needs an overlay');
    expect(plan.expectedContrast, greaterThanOrEqualTo(target));
    expect(plan.overlayOpacity - least, lessThan(0.021), reason: '$plan');
  });
}
