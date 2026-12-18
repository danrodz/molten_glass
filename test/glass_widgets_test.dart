import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_element.dart';
import 'package:molten_glass/src/glass_layer.dart';
import 'support/test_values.dart';
import 'support/legibility_harness.dart';
import 'support/fake_ios_platform_views.dart';

void main() {
  testWidgets('a lone surface makes its own imitation layer off iOS', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      hostForTest(const GlassSurface(child: SizedBox(width: 120, height: 60))),
    );
    expect(find.byType(GlassLayer), findsOneWidget);
    expect(find.byType(UiKitView), findsNothing);
    final RenderGlassLayer layer = firstGlassLayer(tester);
    expect(layer.renderPath, GlassRenderPath.imitation);
    expect(layer.controller.members.length, 1);
    expect(
      layer.controller.latestGeometry.single.bounds.size,
      const Size(120, 60),
    );
  });

  testWidgets('a group puts every descendant into one layer', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      hostForTest(
        GlassGroup(
          gap: 10,
          children: <Widget>[
            GlassButton(onPressed: () {}, child: const SizedBox(width: 20)),
            const GlassSurface(child: SizedBox(width: 30, height: 30)),
            GlassButton(
              shape: const GlassShape.circle(),
              onPressed: () {},
              child: const SizedBox(width: 20, height: 20),
            ),
          ],
        ),
      ),
    );
    expect(find.byType(GlassLayer), findsOneWidget);
    final RenderGlassLayer layer = firstGlassLayer(tester);
    expect(layer.controller.members.length, 3);
    expect(layer.controller.containerSpacing, defaultGlassGroupSpacing);
    final List<double> lefts = <double>[
      for (final geometry in layer.controller.latestGeometry)
        geometry.bounds.left,
    ];
    expect(lefts, orderedEquals(<double>[...lefts]..sort()));
  });

  testWidgets('glass parameters reach the painted geometry', (
    WidgetTester tester,
  ) async {
    const Color tint = Color(0xFFFF2D55);
    await tester.pumpWidget(
      hostForTest(
        const GlassSurface(
          shape: GlassShape.capsule(),
          style: GlassStyle.clear,
          tint: tint,
          interactive: true,
          child: SizedBox(width: 100, height: 40),
        ),
      ),
    );
    final geometry = firstGlassLayer(tester).controller.latestGeometry.single;
    expect(geometry.shape, const GlassShape.capsule());
    expect(geometry.style, GlassStyle.clear);
    expect(geometry.tint, tint);
    expect(geometry.interactive, isTrue);
    expect(geometry.tappable, isTrue);
  });

  testWidgets('a glass button reports taps and a disabled one does not', (
    WidgetTester tester,
  ) async {
    int taps = 0;
    await tester.pumpWidget(
      hostForTest(
        Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            GlassButton(onPressed: () => taps += 1, child: const Text('Go')),
            const GlassButton(onPressed: null, child: Text('Off')),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(taps, 1);
    await tester.tap(find.text('Off'), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets(
    'pressing interactive glass grows it; non-interactive glass stays',
    (WidgetTester tester) async {
      await tester.pumpWidget(
        hostForTest(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              GlassButton(onPressed: () {}, child: const Text('Live')),
              GlassButton(
                interactive: false,
                onPressed: () {},
                child: const Text('Still'),
              ),
            ],
          ),
        ),
      );
      RenderGlassMember memberFor(String label) {
        return tester.renderObject<RenderGlassMember>(
          find.ancestor(
            of: find.text(label),
            matching: find.byType(GlassMemberRenderWidget),
          ),
        );
      }

      final TestGesture liveGesture = await tester.startGesture(
        tester.getCenter(find.text('Live')),
      );
      await tester.pump();
      await tester.pump(pressSettleTime);
      expect(
        memberFor('Live').pressProgress,
        greaterThan(pressSettledProgress),
      );
      await liveGesture.up();
      await tester.pumpAndSettle();
      expect(memberFor('Live').pressProgress, 0);

      final TestGesture stillGesture = await tester.startGesture(
        tester.getCenter(find.text('Still')),
      );
      await tester.pump();
      await tester.pump(pressSettleTime);
      expect(memberFor('Still').pressProgress, 0);
      await stillGesture.up();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('an interactive surface owns its touches; a plain one does not', (
    WidgetTester tester,
  ) async {
    int innerTaps = 0;
    Widget surface({required bool interactive}) {
      return GlassSurface(
        interactive: interactive,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => innerTaps += 1,
          child: const SizedBox(width: 80, height: 40),
        ),
      );
    }

    await tester.pumpWidget(hostForTest(surface(interactive: false)));
    await tester.tap(find.byType(GlassSurface));
    expect(innerTaps, 1);

    await tester.pumpWidget(hostForTest(surface(interactive: true)));
    await tester.tap(find.byType(GlassSurface));
    await tester.pumpAndSettle();
    expect(innerTaps, 1);
  });

  testWidgets('a circle button is square around its content', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      hostForTest(
        GlassButton(
          shape: const GlassShape.circle(),
          onPressed: () {},
          child: const SizedBox(width: 30, height: 10),
        ),
      ),
    );
    final Size size = tester.getSize(find.byType(GlassMemberRenderWidget));
    expect(size.width, size.height);
    expect(size.width, greaterThanOrEqualTo(44));
  });

  testWidgets('a glass button is announced as a button', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(
      hostForTest(
        GlassButton(
          shape: const GlassShape.circle(),
          semanticLabel: 'Share',
          onPressed: () {},
          child: const SizedBox(width: 20, height: 20),
        ),
      ),
    );
    final SemanticsNode node = tester.getSemantics(
      find.bySemanticsLabel('Share'),
    );
    expect(node.flagsCollection.isButton, isTrue);
    handle.dispose();
  });

  testWidgets('the imitation paints a backdrop filter behind the glass', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      hostForTest(const GlassSurface(child: SizedBox(width: 120, height: 60))),
    );
    final RenderGlassLayer layer = firstGlassLayer(tester);
    expect(layer.alwaysNeedsCompositing, isTrue);
    bool foundBackdrop = false;
    void visit(Layer? current) {
      while (current != null) {
        if (current is BackdropFilterLayer) foundBackdrop = true;
        if (current is ContainerLayer) visit(current.firstChild);
        current = current.nextSibling;
      }
    }

    visit(tester.layers.first);
    expect(foundBackdrop, isTrue);
  });

  testWidgets('a disabled button never animates, whatever interactive says', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      hostForTest(const GlassButton(onPressed: null, child: Text('Off'))),
    );
    final RenderGlassLayer layer = firstGlassLayer(tester);
    expect(layer.controller.latestGeometry.single.interactive, isFalse);
    expect(layer.controller.latestGeometry.single.tappable, isFalse);

    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(find.text('Off')),
    );
    await tester.pump();
    await tester.pump(pressSettleTime);
    expect(
      tester
          .renderObject<RenderGlassMember>(find.byType(GlassMemberRenderWidget))
          .pressProgress,
      0,
    );
    await gesture.up();
  });

  testWidgets('disabling a button mid-press drops the press', (
    WidgetTester tester,
  ) async {
    Widget button({required bool enabled}) {
      return hostForTest(
        GlassButton(onPressed: enabled ? () {} : null, child: const Text('B')),
      );
    }

    await tester.pumpWidget(button(enabled: true));
    final TestGesture gesture = await tester.startGesture(
      tester.getCenter(find.text('B')),
    );
    await tester.pump();
    await tester.pump(pressSettleTime);
    RenderGlassMember member() => tester.renderObject<RenderGlassMember>(
      find.byType(GlassMemberRenderWidget),
    );
    expect(member().pressProgress, greaterThan(pressSettledProgress));

    await tester.pumpWidget(button(enabled: false));
    expect(member().pressProgress, 0);
    await gesture.up();
    await tester.pumpAndSettle();
  });
}
