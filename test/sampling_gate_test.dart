import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/legibility_harness.dart';
import 'support/test_values.dart';

// When glass may be sampled, at the edges of being covered: what the layer
// checks before a capture, after it answers, and when it comes back. The
// layer can't hear a dialog on an outer navigator, so it asks; and a
// capture can answer after things changed.

// Light enough that the plan needs no overlay (the fake's capture is plain
// color).
// What a capture answering late shows: dark enough to flip the label.
// Longer than any wait between samples, so a request goes out meanwhile.
const Duration _lateAnswer = Duration(milliseconds: 900);
const Duration _idle = Duration(seconds: 6);

Widget _nestedGlass(GlobalKey<NavigatorState> root) {
  PageRouteBuilder<void> plain(Widget page) => PageRouteBuilder<void>(
    transitionDuration: Duration.zero,
    reverseTransitionDuration: Duration.zero,
    pageBuilder: (_, _, _) => page,
  );
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Navigator(
      key: root,
      onGenerateRoute: (RouteSettings _) => plain(
        Navigator(
          onGenerateRoute: (RouteSettings _) => plain(
            Center(
              child: GlassButton(onPressed: () {}, child: const Text('Go')),
            ),
          ),
        ),
      ),
    ),
  );
}

RawDialogRoute<void> _dialog() {
  return RawDialogRoute<void>(
    transitionDuration: dialogTransition,
    pageBuilder: (_, _, _) => const SizedBox.shrink(),
  );
}

void _answer(FakeIosPlatformViews platformViews, Color color) {
  platformViews.answerSolid(color);
}

void _answerLate(FakeIosPlatformViews platformViews, Color color) {
  platformViews.sampleAnswer = (MethodCall call) => Future<Object?>.delayed(
    _lateAnswer,
    () => solidNativeSample(call, color),
  );
}

Color _plannedLabel(WidgetTester tester) {
  return firstGlassMember(tester).legibilityState.plan.foreground;
}

void main() {
  testWidgetsOnIos('glass under a dialog on an outer navigator takes no '
      'captures', (WidgetTester tester, FakeIosPlatformViews views) async {
    _answer(views, lightGlassGrey);
    final GlobalKey<NavigatorState> root = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_nestedGlass(root));
    await sampleTimesOver(tester, views, _idle);
    root.currentState!.push(_dialog());
    await tester.pump();
    await tester.pump(dialogTransition);
    expect(await sampleTimesOver(tester, views, _idle), isEmpty);
  });

  testWidgetsOnIos('after a dialog on an outer navigator closes, the first '
      'capture waits for it to fade out', (
    WidgetTester tester,
    FakeIosPlatformViews views,
  ) async {
    _answer(views, lightGlassGrey);
    final GlobalKey<NavigatorState> root = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_nestedGlass(root));
    await sampleTimesOver(tester, views, _idle);
    root.currentState!.push(_dialog());
    await sampleTimesOver(tester, views, _idle);
    root.currentState!.pop();
    final List<Duration> times = await sampleTimesOver(
      tester,
      views,
      const Duration(seconds: 2),
    );
    expect(times, isNotEmpty);
    expect(
      times.first,
      greaterThanOrEqualTo(const Duration(milliseconds: 450)),
    );
  });

  testWidgetsOnIos('a dialog on an outer navigator shown and closed between '
      'two idle samples is not captured fading out', (
    WidgetTester tester,
    FakeIosPlatformViews views,
  ) async {
    // Cupertino's modal popup leaves in 335 ms; it opens 1.3 s into a 2 s
    // idle wait and closes 300 ms before the next capture is due.
    const Duration exit = Duration(milliseconds: 335);
    const Duration beforeOpening = Duration(milliseconds: 1300);
    const Duration open = Duration(milliseconds: 400);
    _answer(views, lightGlassGrey);
    final GlobalKey<NavigatorState> root = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_nestedGlass(root));
    await sampleTimesOver(tester, views, _idle);
    await untilNextSample(tester, views);
    await tester.pump(beforeOpening);
    root.currentState!.push(
      RawDialogRoute<void>(
        transitionDuration: exit,
        pageBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
    final List<Duration> whileOpen = await sampleTimesOver(tester, views, open);
    root.currentState!.pop();
    final List<Duration> afterClosing = await sampleTimesOver(
      tester,
      views,
      const Duration(seconds: 2),
    );
    expect(whileOpen, isEmpty);
    expect(afterClosing, isNotEmpty);
    expect(afterClosing.first, greaterThan(exit));
  });

  testWidgetsOnIos('a dialog on an outer navigator that opens after the first '
      'look before a capture is still seen', (
    WidgetTester tester,
    FakeIosPlatformViews views,
  ) async {
    // Before a capture due 2 s after the last one, the gate is looked at
    // 500 ms and 250 ms before it. The dialog opens just after the first
    // look and closes just after the second, 200 ms before the capture, and
    // takes 335 ms to leave.
    const Duration exit = Duration(milliseconds: 335);
    const Duration beforeOpening = Duration(milliseconds: 1550);
    const Duration open = Duration(milliseconds: 250);
    views.answerSolid(lightGlassGrey);
    final GlobalKey<NavigatorState> root = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_nestedGlass(root));
    await sampleTimesOver(tester, views, _idle);
    await untilNextSample(tester, views);
    await tester.pump(beforeOpening);
    root.currentState!.push(
      RawDialogRoute<void>(
        transitionDuration: exit,
        pageBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
    final List<Duration> whileOpen = await sampleTimesOver(tester, views, open);
    root.currentState!.pop();
    final List<Duration> afterClosing = await sampleTimesOver(
      tester,
      views,
      const Duration(seconds: 2),
    );
    expect(whileOpen, isEmpty);
    expect(afterClosing, isNotEmpty);
    expect(afterClosing.first, greaterThan(exit));
  });

  testWidgetsOnIos('a capture that answers after a dialog opened on an '
      'outer navigator is not used', (
    WidgetTester tester,
    FakeIosPlatformViews views,
  ) async {
    _answer(views, lightGlassGrey);
    final GlobalKey<NavigatorState> root = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_nestedGlass(root));
    await sampleTimesOver(tester, views, _idle);
    final Color planned = _plannedLabel(tester);
    _answerLate(views, darkBackdrop);
    await untilNextSample(tester, views);
    root.currentState!.push(_dialog());
    await tester.pump(_lateAnswer);
    await tester.pump(_lateAnswer);
    expect(_plannedLabel(tester), planned);
  });

  testWidgetsOnIos('a capture that answers after the app paused is not used', (
    WidgetTester tester,
    FakeIosPlatformViews views,
  ) async {
    _answer(views, lightGlassGrey);
    await tester.pumpWidget(
      hostForTest(GlassButton(onPressed: () {}, child: const Text('Go'))),
    );
    await sampleTimesOver(tester, views, _idle);
    final Color planned = _plannedLabel(tester);
    _answerLate(views, darkBackdrop);
    await untilNextSample(tester, views);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(_lateAnswer);
    await tester.pump(_lateAnswer);
    expect(_plannedLabel(tester), planned);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
  });

  testWidgetsOnIos('back from the background, glass is sampled at the short '
      'pace', (WidgetTester tester, FakeIosPlatformViews views) async {
    _answer(views, lightGlassGrey);
    await tester.pumpWidget(
      hostForTest(GlassButton(onPressed: () {}, child: const Text('Go'))),
    );
    // Long enough to back off to the idle pace.
    await sampleTimesOver(tester, views, _idle);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await sampleTimesOver(tester, views, _idle);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final List<Duration> times = await sampleTimesOver(
      tester,
      views,
      const Duration(seconds: 2),
    );
    expect(times.length, greaterThanOrEqualTo(2), reason: '$times');
    expect(times.first, lessThanOrEqualTo(const Duration(milliseconds: 300)));
    expect(
      times[1] - times[0],
      lessThanOrEqualTo(const Duration(milliseconds: 700)),
    );
  });

  test('a faded light icon and a faded dark icon are both the layer\'s; an '
      'opaque copy on an icon is the developer\'s', () {
    expect(
      isLayerForeground(
        lightForeground.withValues(alpha: 0.5),
        mayBeFaded: true,
      ),
      isTrue,
    );
    expect(
      isLayerForeground(
        darkForeground.withValues(alpha: 0.5),
        mayBeFaded: true,
      ),
      isTrue,
    );
    expect(
      isLayerForeground(darkForeground.withValues(alpha: 1), mayBeFaded: true),
      isFalse,
    );
  });

  testWidgets('an icon faded by its theme follows the side the glass picks', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      legibilityHost(
        GlassButton(
          onPressed: () {},
          child: IconTheme.merge(
            // Faded lightly enough that the dark side still reaches
            // its floor over white (at half strength neither side's
            // label could without an overlay).
            data: const IconThemeData(opacity: 0.9),
            child: const Icon(addIcon),
          ),
        ),
      ),
    );
    await applySolidSample(tester, white);
    final Color drawn = tester
        .widget<RichText>(
          find.descendant(
            of: find.byType(Icon),
            matching: find.byType(RichText),
          ),
        )
        .text
        .style!
        .color!;
    expect(drawn.withValues(alpha: 1), darkForeground.withValues(alpha: 1));
  });
}
