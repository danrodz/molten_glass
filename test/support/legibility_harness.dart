import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/src/glass_element.dart';
import 'package:molten_glass/src/glass_layer.dart';
import 'package:molten_glass/src/color_math.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';
import 'package:molten_glass/src/legibility/legibility_sampler.dart';
import 'test_values.dart';

/// The first glass layer on screen.
RenderGlassLayer firstGlassLayer(final WidgetTester tester) {
  return tester
      .renderObjectList<RenderGlassLayer>(findGlassLayerRenderWidget())
      .first;
}

/// The first glass element on screen.
RenderGlassMember firstGlassMember(final WidgetTester tester) {
  return tester
      .renderObjectList<RenderGlassMember>(find.byType(GlassMemberRenderWidget))
      .first;
}

/// A capture of a layer of [size] where every pixel is [color]. Like a real
/// capture it reaches past the layer, as far as the planner reads outside
/// the glass.
GlassPixelSample solidSample(final Size size, final Color color) {
  final Rect region = (Offset.zero & size).inflate(sampleReachOutsideGlass);
  final int width = region.width.ceil();
  final int height = region.height.ceil();
  final Uint8List rgba = solidRgba(width, height, color);
  return GlassPixelSample(
    region: region,
    scale: 1,
    width: width,
    height: height,
    rgba: rgba,
  );
}

/// Plans the first layer from a capture of [color] and shows the result.
Future<void> applySolidSample(
  final WidgetTester tester,
  final Color color,
) async {
  final RenderGlassLayer layer = firstGlassLayer(tester);
  final state = firstGlassMember(tester).legibilityState;
  if (state.provisional) {
    // The first real capture includes the opening veil. Let it settle
    // before injecting the test's bare backdrop.
    layer.controller.applyLegibilitySample(
      solidSample(
        layer.size,
        compositeOver(
          color,
          state.plan.overlayColor,
          state.plan.overlayOpacity,
        ),
      ),
    );
    await tester.pump();
    final painted = firstGlassMember(tester).legibilityState.plan;
    layer.controller.applyLegibilitySample(
      solidSample(
        layer.size,
        compositeOver(color, painted.overlayColor, painted.overlayOpacity),
      ),
    );
  } else {
    layer.controller.applyLegibilitySample(solidSample(layer.size, color));
  }
  await tester.pump();
}

/// Plans the first layer from what a real capture over [backdrop] would
/// show: the backdrop with the overlay the element already paints on it.
/// Use this for every sample after the first on the same element; a plain
/// [applySolidSample] lacks that overlay, which the sampler takes back out.
Future<void> applyCapturedSample(
  final WidgetTester tester,
  final Color backdrop,
) async {
  final LegibilityPlan painted = firstGlassMember(tester).legibilityState.plan;
  await applySolidSample(
    tester,
    compositeOver(backdrop, painted.overlayColor, painted.overlayOpacity),
  );
}

/// [child] centered, with the media settings the legibility layer reads.
Widget legibilityHost(
  final Widget child, {
  final bool highContrast = false,
  final Brightness platformBrightness = Brightness.light,
}) {
  return MediaQuery(
    data: MediaQueryData(
      highContrast: highContrast,
      platformBrightness: platformBrightness,
    ),
    child: Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: child),
    ),
  );
}

/// The color the text [label] is drawn with.
Color? labelColorOf(final WidgetTester tester, final String label) {
  return tester
      .widget<RichText>(
        find.descendant(
          of: find.text(label, skipOffstage: false),
          matching: find.byType(RichText, skipOffstage: false),
        ),
      )
      .text
      .style
      ?.color;
}
