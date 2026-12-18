import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_element.dart';
import 'package:molten_glass/src/legibility/label_classification.dart';
import 'package:molten_glass/src/color_math.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';

import 'support/legibility_harness.dart';
import 'support/test_values.dart';

const Color _brandRed = Color(0xFFE53935);
const Color _amber = Color(0xFFFFB300);
// Dark enough that one overlay can bring it to 4.5:1 on a mid backdrop
// (a mid-luminance red can't, on either side, within the overlay limit).
const Color _deepRed = Color(0xFFB71C1C);
const Color _midBackdrop = Color(0xFF8899AA);

// Icons.add's code point in the Material font.

void main() {
  group('a developer-colored label beside free ones', () {
    testWidgets('a sibling text keeps the layer color', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        legibilityHost(
          const GlassSurface(
            padding: EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text('Sale', style: TextStyle(color: _brandRed)),
                Text('Details'),
              ],
            ),
          ),
        ),
      );
      await applySolidSample(tester, lightGlassGrey);
      expect(labelColorOf(tester, 'Sale'), _brandRed);
      expect(labelColorOf(tester, 'Details'), darkForeground);
    });

    testWidgets('a colored icon leaves the text beside it alone', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        legibilityHost(
          GlassButton(
            onPressed: () {},
            child: const Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(addIcon, color: _amber),
                Text('Details'),
              ],
            ),
          ),
        ),
      );
      await applySolidSample(tester, lightGlassGrey);
      // Amber needs the glass darkened, so the text takes the layer's light
      // color over the same overlay; never the icon's amber.
      final Color details = labelColorOf(tester, 'Details')!;
      expect(details, isNot(_amber));
      expect(isLayerForeground(details), isTrue);
    });

    testWidgets('the overlay brings every color present to the floor', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        legibilityHost(
          const GlassSurface(
            padding: EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text('Sale', style: TextStyle(color: _deepRed)),
                Text('Details'),
              ],
            ),
          ),
        ),
      );
      await applySolidSample(tester, _midBackdrop);
      final LegibilityPlan plan = firstGlassMember(tester).legibilityState.plan;
      final Color seen = compositeOver(
        _midBackdrop,
        plan.overlayColor,
        plan.overlayOpacity,
      );
      for (final Color label in <Color>[_deepRed, plan.foreground]) {
        expect(
          contrastRatio(
            relativeLuminance(labelOver(seen, label)),
            relativeLuminance(seen),
          ),
          greaterThanOrEqualTo(4.5),
        );
      }
    });
  });

  testWidgets("a developer's opaque copy of the layer's dark is the "
      "developer's", (WidgetTester tester) async {
    expect(isLayerForeground(const Color(0xFF1C1C1E)), isFalse);
    expect(isLayerForeground(const Color(0xFFFEFEFE)), isFalse);
    expect(isLayerForeground(darkForeground), isTrue);
    // An icon theme can fade the layer's color on the way to the glyph;
    // text gets it exactly, so a faded copy on text is the developer's.
    expect(
      isLayerForeground(
        darkForeground.withValues(alpha: 0.5),
        mayBeFaded: true,
      ),
      isTrue,
    );
    expect(isLayerForeground(darkForeground.withValues(alpha: 0.5)), isFalse);
  });

  testWidgets('glass with nothing to read frosts under Reduce Transparency', (
    WidgetTester tester,
  ) async {
    MoltenGlassAccessibility.debugReduceTransparency = true;
    addTearDown(MoltenGlassAccessibility.debugReset);
    await tester.pumpWidget(
      legibilityHost(
        const GlassSurface(child: SizedBox(width: 120, height: 80)),
      ),
    );
    await applySolidSample(tester, _midBackdrop);
    final LegibilityPlan plan = firstGlassMember(tester).legibilityState.plan;
    expect(plan.overlayOpacity, greaterThanOrEqualTo(0.86));
    expect(plan.overlayColor, lighteningOverlay);
  });

  testWidgets('glass with nothing to read stays clear otherwise', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      legibilityHost(
        const GlassSurface(child: SizedBox(width: 120, height: 80)),
      ),
    );
    await applySolidSample(tester, _midBackdrop);
    expect(firstGlassMember(tester).legibilityState.plan.overlayOpacity, 0);
  });

  test('icons in the supplementary private use planes are icons', () {
    // Icons.abc in the Material font.
    expect(isIconText(TextSpan(text: String.fromCharCode(0xf04b6))), isTrue);
    expect(isIconText(const TextSpan(text: '')), isTrue);
    expect(isIconText(const TextSpan(text: 'A')), isFalse);
  });

  testWidgets('a surface leaves the labels of glass nested in it alone', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      legibilityHost(
        GlassSurface(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text('Outer'),
              GlassButton(onPressed: () {}, child: const Text('Inner')),
            ],
          ),
        ),
      ),
    );
    final RenderGlassMember outer = firstGlassMember(tester);
    // Only 'Outer': the button plans 'Inner' itself.
    expect(outer.glyphsIn(firstGlassLayer(tester)), hasLength(1));
  });
}
