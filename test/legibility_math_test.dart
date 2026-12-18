import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/src/color_math.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';
import 'package:molten_glass/src/legibility/legibility_sampler.dart';
import 'package:molten_glass/src/legibility/legibility_state.dart';
import 'package:molten_glass/src/legibility/legibility_coordinator.dart';
import 'support/test_values.dart';
import 'support/legibility_harness.dart';

const Color _midGray = Color(0xFF777777);

List<Color> _repeat(Color color, int count) => List<Color>.filled(count, color);

void main() {
  group('luminance and contrast', () {
    test('match the WCAG reference values', () {
      expect(relativeLuminance(white), closeTo(1, 1e-9));
      expect(relativeLuminance(black), 0);
      expect(contrastRatio(1, 0), closeTo(21, 1e-9));
      // #777777 on white is the classic 4.48:1, just under AA.
      expect(
        contrastRatio(relativeLuminance(_midGray), 1),
        closeTo(4.48, 0.01),
      );
    });

    test('removing an overlay undoes compositing it', () {
      const Color base = Color(0xFF3366CC);
      final Color composited = compositeOver(base, black, 0.4);
      final Color restored = removeOverlay(composited, black, 0.4);
      expect(restored.r, closeTo(base.r, 1e-9));
      expect(restored.g, closeTo(base.g, 1e-9));
      expect(restored.b, closeTo(base.b, 1e-9));
    });
  });

  group('planLegibility', () {
    test('a dark backdrop gets the light label and no overlay', () {
      final LegibilityPlan plan = planLegibility(
        backgrounds: _repeat(const Color(0xFF1B1F3B), 50),
      );
      expect(plan.foreground, lightForeground);
      expect(plan.overlayOpacity, 0);
      expect(plan.expectedContrast, greaterThanOrEqualTo(textContrastTarget));
    });

    test('a light backdrop gets the dark label and no overlay', () {
      final LegibilityPlan plan = planLegibility(
        backgrounds: _repeat(const Color(0xFFDDF4FF), 50),
      );
      expect(plan.foreground, darkForeground);
      expect(plan.overlayOpacity, 0);
    });

    test('a busy backdrop gets the least overlay that reaches the target', () {
      final List<Color> busy = <Color>[
        // Neither label passes over all of these without help: white fails
        // on white, the dark label fails on black, both miss on #777777.
        ..._repeat(white, 25),
        ..._repeat(black, 25),
        ..._repeat(_midGray, 25),
      ];
      final LegibilityPlan plan = planLegibility(backgrounds: busy);
      expect(plan.overlayOpacity, greaterThan(0));
      expect(plan.overlayOpacity, lessThanOrEqualTo(maximumOverlayOpacity));
      expect(plan.expectedContrast, greaterThanOrEqualTo(textContrastTarget));
      final double lessOverlay = worstCaseContrast(
        foreground: plan.foreground,
        backgrounds: busy,
        overlay: plan.overlayColor,
        opacity: plan.overlayOpacity - 0.05,
      );
      expect(lessOverlay, lessThan(textContrastTarget));
    });

    test('a brighter backdrop needs more dimming for a white label', () {
      double dimFor(Color background) => planLegibility(
        backgrounds: _repeat(background, 40),
        fixedForeground: lightForeground,
      ).overlayOpacity;
      expect(dimFor(const Color(0xFFFFFFFF)), greaterThan(dimFor(_midGray)));
      expect(dimFor(_midGray), greaterThan(dimFor(const Color(0xFF202020))));
    });

    test('a fixed white label over white is dimmed with black', () {
      final LegibilityPlan plan = planLegibility(
        backgrounds: _repeat(white, 40),
        fixedForeground: lightForeground,
      );
      expect(plan.foreground, lightForeground);
      expect(plan.overlayColor, black);
      expect(plan.expectedContrast, greaterThanOrEqualTo(textContrastTarget));
    });

    test('frosted (Reduce Transparency, Increase Contrast) is near-opaque', () {
      final LegibilityPlan plan = planLegibility(
        backgrounds: _repeat(const Color(0xFF1B1F3B), 40),
        target: highContrastTarget,
        frosted: true,
      );
      expect(plan.overlayOpacity, greaterThanOrEqualTo(frostedOverlayOpacity));
      expect(plan.expectedContrast, greaterThanOrEqualTo(highContrastTarget));
    });

    test('the label keeps its side unless switching clearly saves overlay', () {
      // Find a gray where both label colors reach the target and cost about
      // the same overlay: the case where flipping would only be noise.
      List<Color>? nearlyEven;
      for (int level = 0x30; level <= 0xD0 && nearlyEven == null; level++) {
        final List<Color> gray = _repeat(
          Color.fromARGB(255, level, level, level),
          40,
        );
        final LegibilityPlan light = planLegibility(
          backgrounds: gray,
          fixedForeground: lightForeground,
        );
        final LegibilityPlan dark = planLegibility(
          backgrounds: gray,
          fixedForeground: darkForeground,
        );
        final bool bothReach =
            light.expectedContrast >= textContrastTarget &&
            dark.expectedContrast >= textContrastTarget;
        final double costDifference =
            (light.overlayOpacity - dark.overlayOpacity).abs();
        if (bothReach && costDifference < foregroundSwitchHysteresis) {
          nearlyEven = gray;
        }
      }
      expect(nearlyEven, isNotNull);
      for (final Color previousForeground in <Color>[
        lightForeground,
        darkForeground,
      ]) {
        final LegibilityPlan kept = planLegibility(
          backgrounds: nearlyEven!,
          previous: LegibilityPlan(
            foreground: previousForeground,
            overlayColor: black,
            overlayOpacity: 0.1,
            expectedContrast: 4.6,
          ),
        );
        expect(kept.foreground, previousForeground);
      }
    });
  });

  group('disabled labels', () {
    test('are dimmed, but never below 3:1', () {
      final List<Color> backgrounds = _repeat(const Color(0xFF8FD3FF), 40);
      final LegibilityPlan plan = planLegibility(backgrounds: backgrounds);
      final double opacity = disabledLabelOpacity(
        plan: plan,
        backgrounds: backgrounds,
      );
      expect(opacity, lessThan(1));
      expect(opacity, greaterThanOrEqualTo(minimumDisabledLabelOpacity));
      final Color seen = compositeOver(
        backgrounds.first,
        plan.overlayColor,
        plan.overlayOpacity,
      );
      final Color label = compositeOver(seen, plan.foreground, opacity);
      expect(
        contrastRatio(relativeLuminance(label), relativeLuminance(seen)),
        greaterThanOrEqualTo(disabledContrastTarget),
      );
    });
  });

  group('sampling', () {
    test('only the glass around the glyphs counts, overlay removed', () {
      final GlassPixelSample sample = solidSample(
        const Size(100, 40),
        compositeOver(const Color(0xFF336699), black, 0.3),
      );
      final List<Color> colors = backgroundSamplesBehindGlyphs(
        sample: sample,
        outline: RRect.fromRectAndRadius(
          const Rect.fromLTWH(0, 0, 100, 40),
          const Radius.circular(20),
        ),
        glyphRects: const <Rect>[Rect.fromLTWH(30, 12, 40, 16)],
        overlayColor: black,
        overlayOpacity: 0.3,
      );
      expect(colors, isNotEmpty);
      expect(colors.first.b, closeTo(const Color(0xFF336699).b, 0.01));
    });

    test('no labels, nothing to plan', () {
      expect(
        backgroundSamplesBehindGlyphs(
          sample: solidSample(const Size(10, 10), white),
          outline: RRect.fromLTRBR(0, 0, 10, 10, Radius.zero),
          glyphRects: const <Rect>[],
          overlayColor: black,
          overlayOpacity: 0,
        ),
        isEmpty,
      );
    });
  });

  group('applying plans', () {
    const LegibilityPlan base = LegibilityPlan(
      foreground: lightForeground,
      overlayColor: black,
      overlayOpacity: 0.2,
      expectedContrast: 5,
    );
    GlassLegibilityState stateWith({
      Color foreground = lightForeground,
      double overlay = 0.2,
      double label = 1,
    }) {
      return GlassLegibilityState(
        plan: LegibilityPlan(
          foreground: foreground,
          overlayColor: black,
          overlayOpacity: overlay,
          expectedContrast: 5,
        ),
        labelOpacity: label,
      );
    }

    test('noise is ignored, real changes are applied', () {
      final GlassLegibilityState current = GlassLegibilityState(
        plan: base,
        labelOpacity: 1,
      );
      expect(
        isMaterialLegibilityChange(current, stateWith(overlay: 0.22)),
        isFalse,
      );
      expect(
        isMaterialLegibilityChange(current, stateWith(overlay: 0.3)),
        isTrue,
      );
      expect(
        isMaterialLegibilityChange(
          current,
          stateWith(foreground: darkForeground),
        ),
        isTrue,
      );
      expect(
        isMaterialLegibilityChange(current, stateWith(label: 0.8)),
        isTrue,
      );
    });
  });

  group('overlayFor', () {
    test('a dark label gets a lightening overlay, a light one darkening', () {
      expect(overlayFor(darkForeground), lighteningOverlay);
      expect(overlayFor(lightForeground), darkeningOverlay);
    });

    test("a developer's black label gets a lightening overlay", () {
      expect(overlayFor(black), lighteningOverlay);
      final LegibilityPlan plan = planLegibility(
        backgrounds: List<Color>.filled(40, const Color(0xFF555555)),
        fixedForeground: black,
      );
      expect(plan.overlayColor, lighteningOverlay);
      expect(plan.expectedContrast, greaterThanOrEqualTo(textContrastTarget));
    });

    test('both overlays are opaque colors (their strength is the opacity)', () {
      expect(lighteningOverlay.a, 1);
      expect(darkeningOverlay.a, 1);
    });
  });
}
