import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_element.dart';

import 'support/fake_ios_platform_views.dart';
import 'package:molten_glass/src/platform/glass_channel_protocol.dart';
import 'support/test_values.dart';

void main() {
  testWidgetsOnIos('iOS 26 hosts one native view per lone surface', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    await tester.pumpWidget(
      hostForTest(
        const GlassSurface(
          shape: GlassShape.capsule(),
          style: GlassStyle.clear,
          tint: Color(0x800A84FF),
          child: SizedBox(width: 140, height: 50),
        ),
      ),
    );
    await tester.pump();

    expect(find.byType(UiKitView), findsOneWidget);
    expect(platformViews.createdViews, hasLength(1));
    expect(platformViews.createdViews.single['viewType'], moltenGlassViewType);
    expect(
      platformViews.decodedCreationParams(0).containsKey('containerSpacing'),
      isTrue,
    );

    final Map<Object?, Object?> shape = platformViews.lastShapes().single;
    expect(shape['shape'], 'capsule');
    expect(shape['style'], 'clear');
    expect(shape['tint'], 0x800A84FF);
    expect(shape['width'], 140.0);
    expect(shape['height'], 50.0);
    expect(shape['cornerRadius'], 25.0);
    expect(shape['interactive'], false);
  });

  testWidgetsOnIos('a group sends its spacing and every element frame', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    await tester.pumpWidget(
      hostForTest(
        GlassGroup(
          spacing: 24,
          gap: 6,
          children: <Widget>[
            for (int index = 0; index < 3; index++)
              GlassButton(
                shape: const GlassShape.circle(),
                onPressed: () {},
                child: const SizedBox(width: 20, height: 20),
              ),
          ],
        ),
      ),
    );
    await tester.pump();

    expect(platformViews.createdViews, hasLength(1));
    final MethodCall update = platformViews.viewCalls.lastWhere(
      (MethodCall call) => call.method == 'update',
    );
    expect((update.arguments as Map<Object?, Object?>)['containerSpacing'], 24);
    final List<Map<Object?, Object?>> shapes = platformViews.lastShapes();
    expect(shapes, hasLength(3));
    final List<double> lefts = <double>[
      for (final Map<Object?, Object?> shape in shapes) shape['x']! as double,
    ];
    expect(lefts[1] - lefts[0], closeTo(44 + 6, 0.001));
    expect(lefts[2] - lefts[1], closeTo(44 + 6, 0.001));
    for (final Map<Object?, Object?> shape in shapes) {
      expect(shape['tappable'], true);
      expect(shape['interactive'], true);
    }
  });

  testWidgetsOnIos(
    'a parameter change sends one new update, a still frame none',
    (WidgetTester tester, FakeIosPlatformViews platformViews) async {
      Widget surface(Color? tint) {
        return hostForTest(
          GlassSurface(
            tint: tint,
            child: const SizedBox(width: 80, height: 80),
          ),
        );
      }

      await tester.pumpWidget(surface(null));
      await tester.pump();
      int updateCount() => platformViews.viewCalls
          .where((MethodCall call) => call.method == 'update')
          .length;
      final int updatesBefore = updateCount();
      await tester.pump();
      expect(updateCount(), updatesBefore);

      await tester.pumpWidget(surface(const Color(0xFFFF9500)));
      await tester.pump();
      expect(updateCount(), updatesBefore + 1);
      expect(platformViews.lastShapes().single['tint'], 0xFFFF9500);
    },
  );

  testWidgetsOnIos('native taps and presses come back to the right button', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    final List<String> taps = <String>[];
    await tester.pumpWidget(
      hostForTest(
        GlassGroup(
          children: <Widget>[
            GlassButton(
              onPressed: () => taps.add('first'),
              child: const Text('First'),
            ),
            GlassButton(
              onPressed: () => taps.add('second'),
              child: const Text('Second'),
            ),
          ],
        ),
      ),
    );
    await tester.pump();
    final int viewId = platformViews.createdViews.single['id']! as int;
    final List<Map<Object?, Object?>> shapes = platformViews.lastShapes();
    final int secondIdentifier = shapes[1]['id']! as int;

    await platformViews.sendFromNative(viewId, 'pressChanged', <String, Object>{
      'id': secondIdentifier,
      'pressed': true,
    });
    await platformViews.sendFromNative(viewId, 'tap', <String, Object>{
      'id': secondIdentifier,
    });
    await platformViews.sendFromNative(viewId, 'pressChanged', <String, Object>{
      'id': secondIdentifier,
      'pressed': false,
    });
    await tester.pumpAndSettle();

    expect(taps, <String>['second']);
  });

  testWidgetsOnIos('a native press animates without resending geometry', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    await tester.pumpWidget(
      hostForTest(GlassButton(onPressed: () {}, child: const Text('Hold'))),
    );
    await tester.pump();
    final int viewId = platformViews.createdViews.single['id']! as int;
    final int identifier = platformViews.lastShapes().single['id']! as int;
    int updateCount() => platformViews.viewCalls
        .where((MethodCall call) => call.method == 'update')
        .length;
    final int callsBefore = updateCount();

    await platformViews.sendFromNative(viewId, 'pressChanged', <String, Object>{
      'id': identifier,
      'pressed': true,
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    await tester.pump(const Duration(milliseconds: 60));
    await platformViews.sendFromNative(viewId, 'pressChanged', <String, Object>{
      'id': identifier,
      'pressed': false,
    });
    await tester.pumpAndSettle();

    expect(updateCount(), callsBefore);
  });

  testWidgetsOnIos('a touch on native glass is claimed by the view', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    int backgroundTaps = 0;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => backgroundTaps += 1,
          child: Center(
            child: GlassButton(onPressed: () {}, child: const Text('Mine')),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.text('Mine'), warnIfMissed: false);
    await tester.pump();
    expect(backgroundTaps, 0);
  });

  testWidgetsOnIos(
    'imitation mode never creates a native view, even on iOS 26',
    (WidgetTester tester, FakeIosPlatformViews platformViews) async {
      await tester.pumpWidget(
        hostForTest(
          const GlassSurface(
            renderMode: GlassRenderMode.imitation,
            child: SizedBox(width: 50, height: 50),
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(UiKitView), findsNothing);
      expect(platformViews.createdViews, isEmpty);
    },
  );

  testWidgetsOnIos(
    'touches between glass elements are not claimed by the view',
    (WidgetTester tester, FakeIosPlatformViews platformViews) async {
      int backgroundTaps = 0;
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => backgroundTaps += 1,
            child: Center(
              child: GlassGroup(
                gap: 40,
                children: <Widget>[
                  GlassButton(onPressed: () {}, child: const Text('A')),
                  GlassButton(onPressed: () {}, child: const Text('B')),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      final Offset betweenButtons = Offset.lerp(
        tester.getCenter(find.text('A')),
        tester.getCenter(find.text('B')),
        0.5,
      )!;
      await tester.tapAt(betweenButtons);
      expect(backgroundTaps, 1);
    },
  );

  testWidgetsOnIos('the Flutter child follows a native press', (
    WidgetTester tester,
    FakeIosPlatformViews views,
  ) async {
    await tester.pumpWidget(
      hostForTest(GlassButton(onPressed: () {}, child: const Text('Hold'))),
    );
    await tester.pump();
    final int viewId = views.createdViews.single['id']! as int;
    final int identifier = views.lastShapes().single['id']! as int;
    final RenderGlassMember member = tester.renderObject<RenderGlassMember>(
      find.byType(GlassMemberRenderWidget),
    );

    await views.sendFromNative(viewId, 'pressChanged', <String, Object>{
      'id': identifier,
      'pressed': true,
    });
    await tester.pump();
    await tester.pump(pressSettleTime);
    expect(member.pressProgress, greaterThan(pressSettledProgress));

    await views.sendFromNative(viewId, 'pressChanged', <String, Object>{
      'id': identifier,
      'pressed': false,
    });
    await tester.pumpAndSettle();
    expect(member.pressProgress, 0);
  });

  testWidgetsOnIos('changing only a group\'s spacing reaches the native view', (
    WidgetTester tester,
    FakeIosPlatformViews views,
  ) async {
    Widget group(double spacing) {
      return hostForTest(
        GlassGroup(
          spacing: spacing,
          children: <Widget>[
            GlassButton(onPressed: () {}, child: const Text('A')),
            GlassButton(onPressed: () {}, child: const Text('B')),
          ],
        ),
      );
    }

    await tester.pumpWidget(group(16));
    await tester.pump();
    final List<Map<Object?, Object?>> shapesBefore = views.lastShapes();

    await tester.pumpWidget(group(30));
    await tester.pump();
    final MethodCall update = views.viewCalls.lastWhere(
      (MethodCall call) => call.method == 'update',
    );
    expect((update.arguments as Map<Object?, Object?>)['containerSpacing'], 30);
    expect(views.lastShapes(), shapesBefore);
  });
}
