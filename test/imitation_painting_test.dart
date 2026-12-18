import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_element.dart';
import 'package:molten_glass/src/glass_layer.dart';
import 'package:molten_glass/src/imitation/glass_imitation_appearance.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/legibility_harness.dart';

const Color _blue = Color(0xFF0A84FF);

/// Matches when any drawPath call on the glass uses [color].
PaintPattern _paintsPathWithColor(final Color color) {
  return paints
    ..something((final Symbol method, final List<dynamic> arguments) {
      if (method != #drawPath) return false;
      // Paint keeps its color in 32-bit floats; compare within that precision.
      final Color drawn = (arguments[1] as Paint).color;
      const double tolerance = 0.001;
      return (drawn.a - color.a).abs() < tolerance &&
          (drawn.r - color.r).abs() < tolerance &&
          (drawn.g - color.g).abs() < tolerance &&
          (drawn.b - color.b).abs() < tolerance;
    });
}

/// Matches when the glass draws a rounded rectangle close to [expected].
PaintPattern _paintsRRectNear(final RRect expected) {
  return paints
    ..something((final Symbol method, final List<dynamic> arguments) {
      if (method != #drawRRect) return false;
      final RRect drawn = arguments[0] as RRect;
      const double tolerance = 0.01;
      return (drawn.left - expected.left).abs() < tolerance &&
          (drawn.top - expected.top).abs() < tolerance &&
          (drawn.width - expected.width).abs() < tolerance &&
          (drawn.height - expected.height).abs() < tolerance &&
          (drawn.tlRadiusX - expected.tlRadiusX).abs() < tolerance;
    });
}

PaintPattern get _paintsAnyRRect => paints
  ..something(
    (final Symbol method, final List<dynamic> arguments) =>
        method == #drawRRect,
  );

List<ui.ImageFilter> _backdropFilters(final WidgetTester tester) {
  final List<ui.ImageFilter> filters = <ui.ImageFilter>[];
  void visit(Layer? layer) {
    while (layer != null) {
      if (layer is BackdropFilterLayer && layer.filter != null) {
        filters.add(layer.filter!);
      }
      if (layer is ContainerLayer) visit(layer.firstChild);
      layer = layer.nextSibling;
    }
  }

  visit(tester.layers.first);
  return filters;
}

void main() {
  testWidgets('a tint is painted as colored glass at the style strength', (
    final WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      hostForTest(
        const GlassSurface(
          tint: _blue,
          child: SizedBox(width: 120, height: 60),
        ),
      ),
    );
    final Color expectedRegular = _blue.withValues(
      alpha: GlassImitationAppearance.regular.tintStrength,
    );
    expect(expectedRegular.a, greaterThan(0.3));
    expect(firstGlassLayer(tester), _paintsPathWithColor(expectedRegular));

    await tester.pumpWidget(
      hostForTest(
        const GlassSurface(
          style: GlassStyle.clear,
          tint: _blue,
          child: SizedBox(width: 120, height: 60),
        ),
      ),
    );
    expect(
      firstGlassLayer(tester),
      _paintsPathWithColor(
        _blue.withValues(alpha: GlassImitationAppearance.clear.tintStrength),
      ),
    );
  });

  testWidgets('untinted glass paints no tint', (
    final WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      hostForTest(const GlassSurface(child: SizedBox(width: 120, height: 60))),
    );
    expect(
      firstGlassLayer(tester),
      isNot(
        _paintsPathWithColor(
          _blue.withValues(
            alpha: GlassImitationAppearance.regular.tintStrength,
          ),
        ),
      ),
    );
  });

  testWidgets('a pressed element is drawn grown, with a highlight', (
    final WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      hostForTest(
        const GlassSurface(
          shape: GlassShape.capsule(),
          child: SizedBox(width: 120, height: 60),
        ),
      ),
    );
    final RenderGlassLayer layer = firstGlassLayer(tester);
    expect(layer, isNot(_paintsAnyRRect));

    tester
            .renderObject<RenderGlassMember>(
              find.byType(GlassMemberRenderWidget),
            )
            .pressProgress =
        1;
    // At full press the outline is 14% larger around its center:
    // 120 x 60 becomes 136.8 x 68.4, a capsule of radius 34.2.
    final RRect grownOutline = RRect.fromRectAndRadius(
      Rect.fromCenter(center: const Offset(60, 30), width: 136.8, height: 68.4),
      const Radius.circular(34.2),
    );
    expect(layer, _paintsRRectNear(grownOutline));
  });

  testWidgets('a merged group keeps each element\'s own style', (
    final WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      hostForTest(
        const GlassGroup(
          gap: 4,
          children: <Widget>[
            GlassSurface(child: SizedBox(width: 60, height: 60)),
            GlassSurface(
              style: GlassStyle.clear,
              child: SizedBox(width: 60, height: 60),
            ),
          ],
        ),
      ),
    );
    final List<ui.ImageFilter> filters = _backdropFilters(tester);
    expect(filters, contains(GlassImitationAppearance.regular.backdropFilter));
    expect(
      filters,
      contains(
        GlassImitationAppearance.forStyle(GlassStyle.clear).backdropFilter,
      ),
    );
  });
}
