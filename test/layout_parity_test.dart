import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_element.dart';

import 'support/fake_ios_platform_views.dart';

/// Pumps [layout] once per renderer and returns the size of every glass
/// element, so the two paths can be compared.
Future<Map<GlassRenderPath, List<Size>>> _elementSizesOnBothPaths(
  WidgetTester tester,
  Widget Function(GlassRenderMode mode) layout,
) async {
  final Map<GlassRenderPath, List<Size>> sizes =
      <GlassRenderPath, List<Size>>{};
  for (final GlassRenderMode mode in <GlassRenderMode>[
    GlassRenderMode.imitation,
    GlassRenderMode.native,
  ]) {
    await tester.pumpWidget(
      KeyedSubtree(key: ValueKey<GlassRenderMode>(mode), child: layout(mode)),
    );
    await tester.pump();
    final GlassRenderPath path = MoltenGlassSupport.resolveRenderPath(mode);
    sizes[path] = <Size>[
      for (final Element element
          in find.byType(GlassMemberRenderWidget).evaluate())
        (element.renderObject! as RenderBox).size,
    ];
  }
  return sizes;
}

void main() {
  testWidgetsOnIos('a tightly sized button is the same size on both paths', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    final Map<GlassRenderPath, List<Size>> sizes =
        await _elementSizesOnBothPaths(tester, (GlassRenderMode mode) {
          return hostForTest(
            SizedBox(
              width: 300,
              height: 60,
              child: GlassButton(
                renderMode: mode,
                onPressed: () {},
                child: const Text('Go'),
              ),
            ),
          );
        });
    expect(sizes[GlassRenderPath.imitation], <Size>[const Size(300, 60)]);
    expect(sizes[GlassRenderPath.native], <Size>[const Size(300, 60)]);
  });

  testWidgetsOnIos('Expanded glass fills the same space on both paths', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    final Map<GlassRenderPath, List<Size>> sizes =
        await _elementSizesOnBothPaths(tester, (GlassRenderMode mode) {
          return hostForTest(
            SizedBox(
              width: 400,
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: GlassSurface(
                      renderMode: mode,
                      child: const SizedBox(height: 50),
                    ),
                  ),
                  const SizedBox(width: 100, height: 50),
                ],
              ),
            ),
          );
        });
    expect(sizes[GlassRenderPath.imitation], <Size>[const Size(300, 50)]);
    expect(sizes[GlassRenderPath.native], sizes[GlassRenderPath.imitation]);
  });

  testWidgetsOnIos('stretched glass in a group is the same on both paths', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    final Map<GlassRenderPath, List<Size>> sizes =
        await _elementSizesOnBothPaths(tester, (GlassRenderMode mode) {
          return hostForTest(
            SizedBox(
              width: 320,
              child: GlassGroup(
                renderMode: mode,
                direction: Axis.vertical,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  GlassButton(onPressed: () {}, child: const Text('One')),
                  GlassButton(onPressed: () {}, child: const Text('Two')),
                ],
              ),
            ),
          );
        });
    final List<Size> imitationSizes = sizes[GlassRenderPath.imitation]!;
    expect(imitationSizes.map((Size size) => size.width), <double>[320, 320]);
    expect(sizes[GlassRenderPath.native], imitationSizes);
  });
}
