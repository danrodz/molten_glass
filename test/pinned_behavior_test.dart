import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_layer_controller.dart';
import 'package:molten_glass/src/imitation/glass_imitation_appearance.dart';
import 'package:molten_glass/src/legibility/label_classification.dart';
import 'package:molten_glass/src/color_math.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';
import 'package:molten_glass/src/legibility/legibility_sampler.dart';
import 'package:molten_glass/src/legibility/legibility_state.dart';
import 'package:molten_glass/src/platform/glass_channel_protocol.dart';
import 'package:molten_glass/src/legibility/legibility_coordinator.dart';

import 'support/legibility_harness.dart';
import 'support/test_values.dart';

// The settled legibility numbers, written out as literals: a test that compares
// with the package's own constant moves with it when the constant changes.

GlassLegibilityRequest _request({
  final bool highContrast = false,
  final bool disabled = false,
}) {
  return GlassLegibilityRequest(
    fixedForeground: null,
    highContrast: highContrast,
    reduceTransparency: false,
    disabled: disabled,
  );
}

/// A grey where the soft dark label reaches 3:1 icons but not 4.5:1 text
/// without an overlay, and the light label does worse: the case that tells
/// the icon floor from the text floor.
Color _greyBetweenTheFloors() {
  for (int level = 0x60; level <= 0xC0; level++) {
    final Color grey = Color.fromARGB(255, level, level, level);
    double withoutOverlay(final Color label) => worstCaseContrast(
      foreground: label,
      backgrounds: <Color>[grey],
      overlay: lighteningOverlay,
      opacity: 0,
    );
    final double dark = withoutOverlay(darkForeground);
    final double light = withoutOverlay(lightForeground);
    if (dark > 3.5 && dark < 4.4 && light < 4.4) return grey;
  }
  throw StateError('no grey between the floors');
}

void main() {
  group('targets', () {
    test('text 4.5, icons and large text 3, Increase Contrast 7, '
        'each plus a 0.35 margin', () {
      expect(_request().targetFor(allGlyphsLarge: false), closeTo(4.85, 1e-9));
      expect(_request().targetFor(allGlyphsLarge: true), closeTo(3.35, 1e-9));
      expect(
        _request(highContrast: true).targetFor(allGlyphsLarge: false),
        closeTo(7.35, 1e-9),
      );
      expect(
        _request(highContrast: true).targetFor(allGlyphsLarge: true),
        closeTo(7.35, 1e-9),
      );
    });

    test('disabled 3, and 4.5 under Increase Contrast, plus the margin', () {
      expect(_request(disabled: true).disabledTarget, closeTo(3.35, 1e-9));
      expect(
        _request(disabled: true, highContrast: true).disabledTarget,
        closeTo(4.85, 1e-9),
      );
    });

    testWidgets('an icon gets the icon floor; text beside it the text floor', (
      final WidgetTester tester,
    ) async {
      final Color grey = _greyBetweenTheFloors();
      Future<double> overlayFor(final Widget child) async {
        // A fresh element each time, so no earlier plan carries over.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(
          legibilityHost(GlassButton(onPressed: () {}, child: child)),
        );
        await applySolidSample(tester, grey);
        return firstGlassMember(tester).legibilityState.plan.overlayOpacity;
      }

      const IconData add = addIcon;
      // Minimum intervention: an icon that already reads gets no overlay.
      expect(await overlayFor(const Icon(add)), 0);
      expect(await overlayFor(const Text('Go')), greaterThan(0));
      expect(
        await overlayFor(
          const Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[Icon(add), Text('Go')],
          ),
        ),
        greaterThan(0),
      );
    });
  });

  group('label colors and overlays', () {
    test('the soft dark is #1C1C1E at 76%, the soft light #FEFEFE at 94%', () {
      expect(darkForeground, const Color(0xC21C1C1E));
      expect(lightForeground, const Color(0xF0FEFEFE));
    });

    test('the overlay never covers more than 72% of the glass', () {
      // White on white with a target a little past what 72% gives: its floor
      // is in reach, the target isn't, and the overlay stops at its cap.
      final atCap = worstCaseContrast(
        foreground: white,
        backgrounds: <Color>[white],
        overlay: darkeningOverlay,
        opacity: 0.72,
      );
      final LegibilityPlan plan = planLegibility(
        backgrounds: <Color>[white],
        fixedForeground: white,
        target: atCap + 0.2,
      );
      expect(plan.overlayOpacity, closeTo(0.72, 1e-9));
    });

    test('the frost covers 86% to 97% of the glass', () {
      final LegibilityPlan easy = planLegibility(
        backgrounds: <Color>[white],
        fixedForeground: darkForeground,
        frosted: true,
      );
      final LegibilityPlan hard = planLegibility(
        backgrounds: <Color>[white],
        fixedForeground: white,
        target:
            worstCaseContrast(
              foreground: white,
              backgrounds: <Color>[white],
              overlay: darkeningOverlay,
              opacity: 0.97,
            ) +
            0.2,
        frosted: true,
      );
      expect(easy.overlayOpacity, closeTo(0.86, 1e-9));
      expect(hard.overlayOpacity, closeTo(0.97, 1e-9));
    });

    test('the plan reads the worst 5% of the backdrop, not the median', () {
      final LegibilityPlan plan = planLegibility(
        backgrounds: <Color>[
          for (int index = 0; index < 30; index++) white,
          for (int index = 0; index < 70; index++) black,
        ],
        fixedForeground: lightForeground,
      );
      expect(plan.overlayOpacity, greaterThan(0.5));
    });

    test('the side that reaches the target wins; if neither, the one that '
        'gets further', () {
      // On white the soft dark gets about 7.7:1 at most (white is already
      // as light as the glass gets), the soft light about 8.3:1 over the
      // fullest darkening.
      final LegibilityPlan reaching = planLegibility(
        backgrounds: <Color>[white],
        target: 8,
      );
      expect(reaching.foreground, lightForeground);
      expect(reaching.expectedContrast, greaterThanOrEqualTo(8));
      final LegibilityPlan furthest = planLegibility(
        backgrounds: <Color>[white],
        target: 20,
      );
      final LegibilityPlan darkBest = planLegibility(
        backgrounds: <Color>[white],
        target: 20,
        fixedForeground: darkForeground,
      );
      expect(furthest.foreground, lightForeground);
      expect(furthest.expectedContrast, greaterThan(darkBest.expectedContrast));
    });

    test('switching the overlay side at the same opacity is applied', () {
      const LegibilityPlan dimmed = LegibilityPlan(
        foreground: lightForeground,
        overlayColor: darkeningOverlay,
        overlayOpacity: 0.3,
        expectedContrast: 5,
      );
      const LegibilityPlan lifted = LegibilityPlan(
        foreground: lightForeground,
        overlayColor: lighteningOverlay,
        overlayOpacity: 0.3,
        expectedContrast: 5,
      );
      expect(
        isMaterialLegibilityChange(
          const GlassLegibilityState(plan: dimmed, labelOpacity: 1),
          const GlassLegibilityState(plan: lifted, labelOpacity: 1),
        ),
        isTrue,
      );
    });
  });

  group('the planner keeps its side', () {
    testWidgets('a label near the switch point stays on its side across '
        'samples', (final WidgetTester tester) async {
      // A grey where the light label is the cheaper one, then the lightest
      // grey where the dark label is cheaper but by less than the hysteresis:
      // the element must stay with the side it started on. That grey sits at
      // the far edge of the band, several levels from the switch point, so
      // the byte rounding of taking the overlay back out of a capture can't
      // decide it.
      Color? lightSide;
      Color? darkSide;
      LegibilityPlan? lightPlan;
      for (int level = 0x40; level <= 0xC0; level++) {
        final Color grey = Color.fromARGB(255, level, level, level);
        final LegibilityPlan fresh = planLegibility(
          backgrounds: <Color>[grey],
          target: 4.85,
        );
        if (!fresh.usesDarkForeground) {
          lightSide = grey;
          lightPlan = fresh;
          continue;
        }
        final LegibilityPlan held = planLegibility(
          backgrounds: <Color>[grey],
          target: 4.85,
          previous: lightPlan,
        );
        if (held.usesDarkForeground) break;
        darkSide = grey;
      }
      expect(
        (darkSide!.r - lightSide!.r) * 255,
        greaterThanOrEqualTo(3),
        reason: 'the hysteresis band should span several grey levels',
      );
      await tester.pumpWidget(
        legibilityHost(
          GlassButton(onPressed: () {}, child: const Text('Go')),
          platformBrightness: Brightness.dark,
        ),
      );
      await applySolidSample(tester, lightSide);
      expect(labelColorOf(tester, 'Go'), lightForeground);
      // One byte inside the boundary survives quantization when the
      // initial veil and the measured overlay are both inverted.
      final int level = (darkSide.toARGB32() & 255) - 1;
      await applyCapturedSample(
        tester,
        Color.fromARGB(255, level, level, level),
      );
      expect(labelColorOf(tester, 'Go'), lightForeground);
    });
  });

  group('text classification', () {
    test('18.66 px is large only when bold', () {
      expect(isLargeText(const TextStyle(fontSize: 19)), isFalse);
      expect(
        isLargeText(const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
        isTrue,
      );
      expect(isLargeText(const TextStyle(fontSize: 24)), isTrue);
    });
  });

  group('the disabled label', () {
    testWidgets('dimmed, but at 3:1 or more against what is behind', (
      final WidgetTester tester,
    ) async {
      const Color sky = Color(0xFF6CC7F5);
      await tester.pumpWidget(
        legibilityHost(const GlassButton(onPressed: null, child: Text('Off'))),
      );
      await applySolidSample(tester, sky);
      final GlassLegibilityState state = firstGlassMember(
        tester,
      ).legibilityState;
      final Color seen = compositeOver(
        sky,
        state.plan.overlayColor,
        state.plan.overlayOpacity,
      );
      final Color dimmed = state.plan.foreground.withValues(
        alpha: state.plan.foreground.a * state.labelOpacity,
      );
      expect(state.labelOpacity, lessThan(1));
      expect(
        contrastRatio(
          relativeLuminance(labelOver(seen, dimmed)),
          relativeLuminance(seen),
        ),
        greaterThanOrEqualTo(3),
      );
    });

    testWidgets('with legibility off, drawn at 45%', (
      final WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        legibilityHost(
          const GlassButton(
            onPressed: null,
            adaptiveLegibility: false,
            child: Text('Off'),
          ),
        ),
      );
      final Opacity dim = tester.widget<Opacity>(
        find.ancestor(of: find.text('Off'), matching: find.byType(Opacity)),
      );
      // Written out on purpose: pins minimumDisabledLabelOpacity.
      expect(dim.opacity, closeTo(0.45, 1e-9));
    });
  });

  group('the imitation captures what its glass pulls in', () {
    test('the filter reads three blur sigmas beyond the surface', () {
      expect(
        GlassImitationAppearance.regular.backdropReachOutside,
        closeTo(27, 0.01),
      );
      expect(
        GlassImitationAppearance.clear.backdropReachOutside,
        closeTo(6, 0.01),
      );
      expect(
        GlassImitationAppearance.maximumBackdropReachOutside,
        closeTo(27, 0.01),
      );
    });
  });

  group('how glass shows a flat backdrop near its edge', () {
    double channel(final Color color) => color.r * opaqueByte;
    const Color grey = Color(0xFF606060);

    test('regular glass: 143.4 plain, 143.4 to 183.6 near the edge', () {
      const GlassImitationAppearance regular = GlassImitationAppearance.regular;
      expect(channel(regular.glassColorOver(grey)), closeTo(143.4, 0.5));
      final List<Color> nearEdge = regular.glassColorsNearEdgeOver(grey);
      expect(nearEdge.map(channel), <Matcher>[
        closeTo(143.4, 0.5),
        closeTo(183.6, 0.5),
      ]);
    });

    test('clear glass: 112.2 plain, 112.2 to 163.6 near the edge', () {
      const GlassImitationAppearance clear = GlassImitationAppearance.clear;
      expect(channel(clear.glassColorOver(grey)), closeTo(112.2, 0.5));
      final List<Color> nearEdge = clear.glassColorsNearEdgeOver(grey);
      expect(nearEdge.map(channel), <Matcher>[
        closeTo(112.2, 0.5),
        closeTo(163.6, 0.5),
      ]);
    });

    test('translucent tint goes over the milky fill before the edge light', () {
      const GlassImitationAppearance regular = GlassImitationAppearance.regular;
      // The 143.4 grey of the filled body takes black at 128/255 × 0.62.
      final List<Color> nearEdge = regular.glassColorsNearEdgeOver(
        grey,
        tint: const Color(0x80000000),
      );
      expect(nearEdge.map(channel), <Matcher>[
        closeTo(98.8, 0.5),
        closeTo(155.0, 0.5),
      ]);
    });
  });

  group('the public disabled dim', () {
    test('defaults to the disabled floor plus the margin, 3.35', () {
      const List<Color> backdrop = <Color>[Color(0xFF6A6A6A)];
      final LegibilityPlan plan = planLegibility(backgrounds: backdrop);
      const double pinnedTarget = 3.35;
      final double withDefault = disabledLabelOpacity(
        plan: plan,
        backgrounds: backdrop,
      );
      expect(
        withDefault,
        disabledLabelOpacity(
          plan: plan,
          backgrounds: backdrop,
          target: pinnedTarget,
        ),
      );
      expect(
        withDefault,
        isNot(
          disabledLabelOpacity(plan: plan, backgrounds: backdrop, target: 3),
        ),
      );
    });
  });

  group('the imitation stays calmer than what is behind it', () {
    test('saturation inside the glass is 0.9 (regular) and 0.95 (clear)', () {
      expect(GlassImitationAppearance.regular.backdropSaturation, 0.9);
      expect(GlassImitationAppearance.clear.backdropSaturation, 0.95);
    });

    test('the saturation matrix keeps greys grey and scales color around '
        'them', () {
      // Rows of a 5x4 matrix applied to (r, g, b, a, 1).
      List<double> apply(final List<double> matrix, final List<double> rgb) {
        return <double>[
          for (int row = 0; row < 3; row++)
            matrix[row * 5] * rgb[0] +
                matrix[row * 5 + 1] * rgb[1] +
                matrix[row * 5 + 2] * rgb[2] +
                matrix[row * 5 + 4],
        ];
      }

      final List<double> matrix = saturationMatrix(0.9, 0);
      final List<double> grey = apply(matrix, <double>[0.4, 0.4, 0.4]);
      for (final double channel in grey) {
        expect(channel, closeTo(0.4, 1e-9));
      }
      // Pure red: luminance 0.2126 stays, distance from it shrinks to 0.9.
      final List<double> red = apply(matrix, <double>[1, 0, 0]);
      expect(red[0], closeTo(0.2126 + 0.9 * (1 - 0.2126), 1e-9));
      expect(red[1], closeTo(0.2126 + 0.9 * (0 - 0.2126), 1e-9));
      expect(red[2], closeTo(0.2126 + 0.9 * (0 - 0.2126), 1e-9));
      final List<double> lifted = apply(saturationMatrix(1, 0.05), <double>[
        0.4,
        0.4,
        0.4,
      ]);
      expect(lifted[0], closeTo(0.45, 1e-9));
    });
  });

  group('the overlay', () {
    testWidgets('is painted inside the glass outline', (
      final WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        legibilityHost(
          // The default shape: a rounded rectangle with 24-point corners.
          const GlassSurface(
            child: SizedBox(width: 200, height: 80, child: Text('Read')),
          ),
        ),
      );
      await applySolidSample(tester, white);
      await applyCapturedSample(tester, const Color(0xFF7A7A7A));
      final RenderBox member = firstGlassMember(tester);
      final LegibilityPlan plan = firstGlassMember(tester).legibilityState.plan;
      expect(plan.overlayOpacity, greaterThan(0));
      expect(
        member,
        paints..clipRRect(
          rrect: RRect.fromRectAndRadius(
            Offset.zero & member.size,
            const Radius.circular(24),
          ),
        ),
      );
    });

    testWidgets('is removed when legibility is turned off, and a late sample '
        'changes nothing', (final WidgetTester tester) async {
      Widget surface(final bool adaptive) => legibilityHost(
        GlassSurface(
          adaptiveLegibility: adaptive,
          child: const SizedBox(width: 200, height: 80, child: Text('Read')),
        ),
      );
      await tester.pumpWidget(surface(true));
      await applySolidSample(tester, const Color(0xFF7A7A7A));
      expect(
        firstGlassMember(tester).legibilityState.plan.overlayOpacity,
        greaterThan(0),
      );
      await tester.pumpWidget(surface(false));
      expect(firstGlassMember(tester), isNot(paints..rrect()));
      await applySolidSample(tester, const Color(0xFF7A7A7A));
      expect(
        firstGlassMember(tester).legibilityState.plan,
        LegibilityPlan.none,
      );
      expect(firstGlassMember(tester), isNot(paints..rrect()));
    });
  });

  group('sampling', () {
    test('pixels of a label, its anti-aliased edges included, never count '
        'as what is behind it', () {
      const Color glyphColor = Color(0xFF123456);
      const Color backdrop = Color(0xFFCCCCCC);
      const int size = 40;
      const Rect glyph = Rect.fromLTWH(10, 10, 20, 20);
      final Uint8List rgba = Uint8List(size * size * bytesPerPixel);
      for (int y = 0; y < size; y++) {
        for (int x = 0; x < size; x++) {
          // Ink reaches a pixel past the laid-out box, as anti-aliased
          // edges do.
          final Color color =
              glyph.inflate(1).contains(Offset(x + 0.5, y + 0.5))
              ? glyphColor
              : backdrop;
          writeOpaquePixel(rgba, (y * size + x) * bytesPerPixel, color);
        }
      }
      final List<Color> samples = backgroundSamplesBehindGlyphs(
        sample: GlassPixelSample(
          region: const Rect.fromLTWH(0, 0, 40, 40),
          scale: 1,
          width: size,
          height: size,
          rgba: rgba,
        ),
        outline: RRect.fromRectAndRadius(
          const Rect.fromLTWH(0, 0, 40, 40),
          const Radius.circular(8),
        ),
        glyphRects: <Rect>[glyph],
        overlayColor: darkeningOverlay,
        overlayOpacity: 0,
      );
      expect(samples, isNotEmpty);
      expect(
        samples.where((final Color color) => color.toARGB32() == 0xFF123456),
        isEmpty,
      );
    });

    test('the native sample covers the region asked for, at its pixels per '
        'layer unit', () {
      // 100 x 50 pixels for a 200 x 100 area in the layer's coordinates.
      const Rect region = Rect.fromLTWH(-5, -5, 200, 100);
      final GlassPixelSample? sample =
          decodeNativePixelSample(<Object?, Object?>{
            GlassChannelKey.width: 100,
            GlassChannelKey.height: 50,
            GlassChannelKey.scale: 1.5,
            GlassChannelKey.pixels: Uint8List(100 * 50 * bytesPerPixel),
          }, region: region);
      expect(sample!.region, region);
      expect(sample.scale, 0.5);
    });
  });

  testWidgets("a fixed foregroundColor is the label's color, sampled or not", (
    final WidgetTester tester,
  ) async {
    const Color brand = Color(0xFF0057B8);
    await tester.pumpWidget(
      legibilityHost(
        GlassButton(
          onPressed: () {},
          foregroundColor: brand,
          child: const Text('Brand'),
        ),
      ),
    );
    expect(labelColorOf(tester, 'Brand'), brand);
    await applySolidSample(tester, darkBackdrop);
    expect(labelColorOf(tester, 'Brand'), brand);
  });
}
