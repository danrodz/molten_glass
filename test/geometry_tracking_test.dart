import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_layer.dart';
import 'package:molten_glass/src/glass_member_geometry.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/legibility_harness.dart';

/// Every painted glass element is where its element actually is.
void _expectGlassFollowsElements(WidgetTester tester) {
  final RenderGlassLayer layer = firstGlassLayer(tester);
  final List<GlassMemberGeometry> painted = layer.controller.latestGeometry;
  expect(painted, isNotEmpty);
  for (final GlassMemberGeometry geometry in painted) {
    final RenderBox element =
        layer.controller.memberFor(geometry.identifier)! as RenderBox;
    expect(
      geometry.bounds,
      MatrixUtils.transformRect(
        element.getTransformTo(layer),
        Offset.zero & element.size,
      ),
      reason: 'glass ${geometry.identifier} is not where its element is',
    );
  }
}

Widget _scrollingChips(ScrollController controller, {GlassRenderMode? mode}) {
  return hostForTest(
    SizedBox(
      width: 200,
      height: 60,
      child: GlassGroup.custom(
        renderMode: mode ?? GlassRenderMode.automatic,
        child: SingleChildScrollView(
          controller: controller,
          scrollDirection: Axis.horizontal,
          child: Row(
            children: <Widget>[
              for (int index = 0; index < 8; index++)
                GlassButton(onPressed: () {}, child: Text('C$index')),
            ],
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('glass follows an element that moves behind a RepaintBoundary', (
    WidgetTester tester,
  ) async {
    final ValueNotifier<Alignment> alignment = ValueNotifier<Alignment>(
      Alignment.centerLeft,
    );
    await tester.pumpWidget(
      hostForTest(
        GlassGroup.custom(
          child: SizedBox(
            width: 300,
            height: 100,
            child: RepaintBoundary(
              child: ValueListenableBuilder<Alignment>(
                valueListenable: alignment,
                builder:
                    (BuildContext context, Alignment value, Widget? child) {
                      return Align(alignment: value, child: child);
                    },
                child: const GlassSurface(
                  child: SizedBox(width: 50, height: 50),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    expect(
      firstGlassLayer(tester).controller.latestGeometry.single.bounds.left,
      0,
    );

    alignment.value = Alignment.centerRight;
    await tester.pump();

    expect(
      firstGlassLayer(tester).controller.latestGeometry.single.bounds.left,
      250,
    );
    _expectGlassFollowsElements(tester);
  });

  testWidgets('glass follows a scrolled row in the same frame', (
    WidgetTester tester,
  ) async {
    final ScrollController controller = ScrollController();
    await tester.pumpWidget(_scrollingChips(controller));
    _expectGlassFollowsElements(tester);

    controller.jumpTo(100);
    await tester.pump();
    _expectGlassFollowsElements(tester);

    controller.jumpTo(37);
    await tester.pump();
    _expectGlassFollowsElements(tester);
  });

  testWidgets('glass follows ListView items, each behind its own boundary', (
    WidgetTester tester,
  ) async {
    final ScrollController controller = ScrollController();
    await tester.pumpWidget(
      hostForTest(
        SizedBox(
          width: 200,
          height: 300,
          child: GlassGroup.custom(
            child: ListView.builder(
              controller: controller,
              itemCount: 30,
              itemBuilder: (BuildContext context, int index) {
                return Padding(
                  padding: const EdgeInsets.all(8),
                  child: GlassSurface(
                    child: SizedBox(height: 40, child: Text('Row $index')),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    _expectGlassFollowsElements(tester);

    controller.jumpTo(250);
    await tester.pump();
    _expectGlassFollowsElements(tester);
  });

  testWidgets('a partly scrolled-out element only shows its visible part', (
    WidgetTester tester,
  ) async {
    final ScrollController controller = ScrollController();
    await tester.pumpWidget(_scrollingChips(controller));
    controller.jumpTo(30);
    await tester.pump();

    final List<GlassMemberGeometry> painted = firstGlassLayer(
      tester,
    ).controller.latestGeometry;
    final GlassMemberGeometry leftmost = painted.reduce(
      (GlassMemberGeometry a, GlassMemberGeometry b) =>
          a.bounds.left < b.bounds.left ? a : b,
    );
    expect(leftmost.bounds.left, lessThan(0));
    expect(leftmost.visibleClip, const Rect.fromLTWH(0, 0, 200, 60));
    for (final GlassMemberGeometry geometry in painted) {
      expect(
        geometry.bounds.overlaps(const Rect.fromLTWH(0, 0, 200, 60)),
        isTrue,
      );
    }
    final GlassMemberGeometry middle = painted.firstWhere(
      (GlassMemberGeometry geometry) =>
          geometry.bounds.left > 0 && geometry.bounds.right < 200,
    );
    expect(middle.visibleClip, isNull);
  });

  testWidgetsOnIos('the native view gets the scrolled frames and the clip', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    final ScrollController controller = ScrollController();
    await tester.pumpWidget(_scrollingChips(controller));
    await tester.pump();
    final double firstLeftBefore =
        platformViews.lastShapes().first['x']! as double;

    controller.jumpTo(30);
    await tester.pump();
    await tester.pump();

    final List<Map<Object?, Object?>> shapes = platformViews.lastShapes();
    final Map<Object?, Object?> leftmost = shapes.first;
    expect(leftmost['x'], firstLeftBefore - 30);
    expect(leftmost['clip'], <Object?, Object?>{
      'x': 0.0,
      'y': 0.0,
      'width': 200.0,
      'height': 60.0,
    });
  });

  testWidgetsOnIos('a tap on the scrolled-away part of native glass is not '
      'claimed by the view', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    final ScrollController controller = ScrollController();
    await tester.pumpWidget(_scrollingChips(controller));
    controller.jumpTo(30);
    await tester.pump();
    final RenderGlassLayer layer = firstGlassLayer(tester);
    final GlassMemberGeometry leftmost = layer.controller.latestGeometry.first;
    expect(leftmost.bounds.left, lessThan(-5));
    final Offset hiddenPart = Offset(
      leftmost.bounds.left + 2,
      leftmost.bounds.center.dy,
    );
    final Offset visiblePart = Offset(2, leftmost.bounds.center.dy);
    expect(layer.controller.isTappableAt(hiddenPart), isFalse);
    expect(layer.controller.isTappableAt(visiblePart), isTrue);
  });
}
