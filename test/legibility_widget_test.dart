import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_element.dart';
import 'package:molten_glass/src/legibility/label_classification.dart';
import 'package:molten_glass/src/color_math.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';
import 'package:molten_glass/src/legibility/legibility_state.dart';
import 'support/legibility_harness.dart';
import 'support/test_values.dart';

const Color _nearBlack = Color(0xFF101418);

void main() {
  tearDown(MoltenGlassAccessibility.debugReset);

  testWidgets('over light glass the label turns dark; over dark, light', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      legibilityHost(GlassButton(onPressed: () {}, child: const Text('Go'))),
    );
    await applySolidSample(tester, const Color(0xFFE8F6FF));
    expect(labelColorOf(tester, 'Go'), darkForeground);

    await applySolidSample(tester, _nearBlack);
    expect(labelColorOf(tester, 'Go'), lightForeground);
  });

  testWidgets('the overlay is painted under the label, inside the outline', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      legibilityHost(
        GlassButton(
          foregroundColor: white,
          onPressed: () {},
          child: const Text('Go'),
        ),
      ),
    );
    await applySolidSample(tester, white);
    final RenderGlassMember member = firstGlassMember(tester);
    final double overlay = member.legibilityState.plan.overlayOpacity;
    expect(overlay, greaterThan(0));
    expect(
      member,
      paints..rrect(color: darkeningOverlay.withValues(alpha: overlay)),
    );
  });

  testWidgets('with legibility off nothing adapts and nothing is painted', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      legibilityHost(
        GlassButton(
          adaptiveLegibility: false,
          onPressed: () {},
          child: const Text('Go'),
        ),
      ),
    );
    await applySolidSample(tester, white);
    expect(labelColorOf(tester, 'Go'), white);
    expect(firstGlassMember(tester).legibilityState.plan.overlayOpacity, 0);
    expect(firstGlassMember(tester), isNot(paints..rrect()));
  });

  testWidgets('a developer label color is kept; only the overlay adapts', (
    WidgetTester tester,
  ) async {
    const Color brand = Color(0xFFFFFFFF);
    await tester.pumpWidget(
      legibilityHost(
        GlassButton(
          foregroundColor: brand,
          onPressed: () {},
          child: const Text('Go'),
        ),
      ),
    );
    await applySolidSample(tester, lightGlassGrey);
    expect(labelColorOf(tester, 'Go'), brand);
    expect(
      firstGlassMember(tester).legibilityState.plan.expectedContrast,
      greaterThanOrEqualTo(textContrastTarget),
    );
  });

  testWidgets('Increase Contrast falls back to frosted glass at 7:1', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      legibilityHost(
        GlassButton(onPressed: () {}, child: const Text('Go')),
        highContrast: true,
      ),
    );
    await applySolidSample(tester, const Color(0xFF8899AA));
    final LegibilityPlan plan = firstGlassMember(tester).legibilityState.plan;
    expect(plan.overlayOpacity, greaterThanOrEqualTo(frostedOverlayOpacity));
    expect(plan.expectedContrast, greaterThanOrEqualTo(highContrastTarget));
  });

  testWidgets('Reduce Transparency falls back to frosted glass', (
    WidgetTester tester,
  ) async {
    MoltenGlassAccessibility.debugReduceTransparency = true;
    await tester.pumpWidget(
      legibilityHost(GlassButton(onPressed: () {}, child: const Text('Go'))),
    );
    await applySolidSample(tester, const Color(0xFF8899AA));
    expect(
      firstGlassMember(tester).legibilityState.plan.overlayOpacity,
      greaterThanOrEqualTo(frostedOverlayOpacity),
    );
  });

  for (final Brightness brightness in Brightness.values) {
    testWidgets('frosted glass follows the ${brightness.name} appearance', (
      WidgetTester tester,
    ) async {
      MoltenGlassAccessibility.debugReduceTransparency = true;
      await tester.pumpWidget(
        legibilityHost(
          GlassButton(onPressed: () {}, child: const Text('Go')),
          platformBrightness: brightness,
        ),
      );
      // A mid gray, where either label color would reach the target at the
      // same frosting: the appearance decides, not a tie-break.
      await applySolidSample(tester, const Color(0xFF8899AA));
      final LegibilityPlan plan = firstGlassMember(tester).legibilityState.plan;
      final bool dark = brightness == Brightness.dark;
      expect(plan.foreground, dark ? lightForeground : darkForeground);
      expect(plan.overlayColor, dark ? darkeningOverlay : lighteningOverlay);
      expect(plan.expectedContrast, greaterThanOrEqualTo(textContrastTarget));
    });
  }

  testWidgets('under Increase Contrast a disabled label keeps 4.5:1', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      legibilityHost(
        const GlassButton(onPressed: null, child: Text('Off')),
        highContrast: true,
      ),
    );
    await applySolidSample(tester, const Color(0xFF6CC7F5));
    final GlassLegibilityState state = firstGlassMember(tester).legibilityState;
    final Color dimmed = state.plan.foreground.withValues(
      alpha: state.plan.foreground.a * state.labelOpacity,
    );
    final Color seen = compositeOver(
      const Color(0xFF6CC7F5),
      state.plan.overlayColor,
      state.plan.overlayOpacity,
    );
    expect(
      contrastRatio(
        relativeLuminance(labelOver(seen, dimmed)),
        relativeLuminance(seen),
      ),
      greaterThanOrEqualTo(textContrastTarget),
    );
  });

  test('large text is judged at the size it is drawn', () {
    const TextStyle body = TextStyle(fontSize: 17);
    expect(isLargeText(body), isFalse);
    expect(isLargeText(body, textScaler: const TextScaler.linear(2)), isTrue);
    expect(
      isLargeText(const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
      isTrue,
    );
  });

  testWidgets('a disabled label is dimmed but stays at 3:1 or more', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      legibilityHost(const GlassButton(onPressed: null, child: Text('Off'))),
    );
    await applySolidSample(tester, const Color(0xFF6CC7F5));
    final double labelOpacity = firstGlassMember(
      tester,
    ).legibilityState.labelOpacity;
    expect(labelOpacity, lessThan(1));
    expect(labelOpacity, greaterThanOrEqualTo(minimumDisabledLabelOpacity));
    final Opacity opacity = tester.widget<Opacity>(
      find.ancestor(of: find.text('Off'), matching: find.byType(Opacity)).first,
    );
    expect(opacity.opacity, labelOpacity);
  });

  // Flutter's textContrastGuideline reads a GlassSurface's text, but not a
  // GlassButton's label (merged into the button's semantics node, which it
  // skips), and it passes a label it can't tell apart from the glass. So it
  // is a check, not the measure: the pixel script on device screenshots is.
  testWidgets(
    'Flutter\'s contrast guideline: fails off, passes with the layer',
    (WidgetTester tester) async {
      Widget overGray({required bool adaptive}) {
        return Directionality(
          textDirection: TextDirection.ltr,
          child: ColoredBox(
            color: const Color(0xFF9E9E9E),
            child: Center(
              child: GlassSurface(
                adaptiveLegibility: adaptive,
                foregroundColor: adaptive ? null : white,
                renderMode: GlassRenderMode.imitation,
                padding: const EdgeInsets.all(12),
                child: const Text('Continue', style: TextStyle(fontSize: 17)),
              ),
            ),
          ),
        );
      }

      final SemanticsHandle handle = tester.ensureSemantics();
      await tester.pumpWidget(overGray(adaptive: false));
      final Evaluation without = await textContrastGuideline.evaluate(tester);
      expect(without.passed, isFalse, reason: 'white label on gray glass');

      await tester.pumpWidget(overGray(adaptive: true));
      await tester.runAsync(GlassLegibilityTesting.sampleNow);
      await tester.pump();
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      handle.dispose();
    },
  );

  testWidgets('the imitation samples the screen under the glass, at any '
      'pixel ratio', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(400, 300) * 3;
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    // Black on the left, white on the right; the button sits on the white.
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Row(
          children: <Widget>[
            const Expanded(child: ColoredBox(color: black)),
            Expanded(
              child: ColoredBox(
                color: white,
                child: Center(
                  child: GlassButton(
                    renderMode: GlassRenderMode.imitation,
                    onPressed: () {},
                    child: const Text('Go'),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
    await tester.runAsync(GlassLegibilityTesting.sampleNow);
    await tester.pump();
    expect(labelColorOf(tester, 'Go'), darkForeground);
  });

  testWidgets('a label colored by the developer gets an overlay for its '
      'own color', (WidgetTester tester) async {
    await tester.pumpWidget(
      legibilityHost(
        const GlassSurface(
          padding: EdgeInsets.all(12),
          child: Text('Fixed', style: TextStyle(color: white)),
        ),
      ),
    );
    // Light glass: a free label would turn dark with no overlay; this one
    // stays white, so the glass under it is dimmed instead. A second sample
    // must keep that plan (it used to flip back once the plan's own color
    // matched the label).
    await applySolidSample(tester, const Color(0xFFF4F4F4));
    final GlassLegibilityState first = firstGlassMember(tester).legibilityState;
    await applySolidSample(tester, const Color(0xFFF4F4F4));
    expect(firstGlassMember(tester).legibilityState.plan, first.plan);
    final RenderGlassMember member = firstGlassMember(tester);
    // The developer's own (opaque) white is kept, not swapped for the
    // layer's softened white; the glass under it is dimmed instead.
    expect(labelColorOf(tester, 'Fixed'), white);
    expect(member.legibilityState.plan.overlayColor, darkeningOverlay);
    expect(member.legibilityState.plan.overlayOpacity, greaterThan(0.3));
    expect(
      member.legibilityState.plan.expectedContrast,
      greaterThanOrEqualTo(textContrastTarget),
    );
  });
}
