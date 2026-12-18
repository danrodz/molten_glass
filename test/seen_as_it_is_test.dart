import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/test_values.dart';

// Each term of "seen as it is" decides on its own in some ordinary case, and
// sampling comes back at the short pace once the layer is seen again.
// - tickers off with nothing else changing (an inactive tab);
// - a dialog over the page (the page's covering animation doesn't run for a
//   popup, so only "is the route current" stops it);
// - the page's own route sliding in;
// - a pop: sampling must resume when the covering animation finishes, and
//   keep the short pace for the sample after.

Widget _glassPage() {
  return Center(
    child: GlassButton(onPressed: () {}, child: const Text('Go')),
  );
}

PageRouteBuilder<void> _slidingRoute(Widget page) {
  return PageRouteBuilder<void>(
    transitionDuration: pageTransition,
    reverseTransitionDuration: pageTransition,
    pageBuilder: (_, _, _) => page,
    transitionsBuilder:
        (
          BuildContext context,
          Animation<double> animation,
          Animation<double> secondaryAnimation,
          Widget child,
        ) => SlideTransition(
          position: Tween<Offset>(
            begin: Offset.zero,
            end: const Offset(-0.33, 0),
          ).animate(secondaryAnimation),
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(1, 0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
  );
}

Widget _navigatorWith(GlobalKey<NavigatorState> navigator, Widget home) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Navigator(
      key: navigator,
      onGenerateRoute: (RouteSettings _) => _slidingRoute(home),
    ),
  );
}

void main() {
  testWidgetsOnIos('tickers turned off stop sampling', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    platformViews.answerSolid(lightGlassGrey);
    Widget screen({required bool ticking}) => Directionality(
      textDirection: TextDirection.ltr,
      child: TickerMode(enabled: ticking, child: _glassPage()),
    );
    await tester.pumpWidget(screen(ticking: true));
    expect(
      await sampleTimesOver(tester, platformViews, const Duration(seconds: 2)),
      isNotEmpty,
    );
    await tester.pumpWidget(screen(ticking: false));
    expect(
      await sampleTimesOver(tester, platformViews, const Duration(seconds: 6)),
      isEmpty,
    );
  });

  testWidgetsOnIos('a dialog over the page stops sampling', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    platformViews.answerSolid(lightGlassGrey);
    final GlobalKey<NavigatorState> navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_navigatorWith(navigator, _glassPage()));
    await sampleTimesOver(tester, platformViews, const Duration(seconds: 3));
    navigator.currentState!.push(
      RawDialogRoute<void>(
        transitionDuration: pageTransition,
        pageBuilder: (_, _, _) =>
            const Center(child: SizedBox(width: 100, height: 100)),
      ),
    );
    await tester.pump(pageTransition);
    await tester.pump(sampleTimingStep);
    expect(
      await sampleTimesOver(tester, platformViews, const Duration(seconds: 6)),
      isEmpty,
    );
  });

  testWidgetsOnIos('a page sliding in is not sampled until it arrives', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    platformViews.answerSolid(lightGlassGrey);
    final GlobalKey<NavigatorState> navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_navigatorWith(navigator, const SizedBox.expand()));
    navigator.currentState!.push(_slidingRoute(_glassPage()));
    final List<Duration> times = await sampleTimesOver(
      tester,
      platformViews,
      const Duration(seconds: 2),
    );
    expect(times, isNotEmpty);
    expect(times.first, greaterThanOrEqualTo(pageTransition));
  });

  testWidgetsOnIos('after a pop sampling resumes at the short pace', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    platformViews.answerSolid(lightGlassGrey);
    final GlobalKey<NavigatorState> navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_navigatorWith(navigator, _glassPage()));
    // Long enough to back off to the idle pace.
    await sampleTimesOver(tester, platformViews, const Duration(seconds: 8));
    navigator.currentState!.push(_slidingRoute(const SizedBox.expand()));
    await sampleTimesOver(tester, platformViews, const Duration(seconds: 4));
    navigator.currentState!.pop();
    // The first frame starts the reverse transition; the second ends it.
    await tester.pump();
    await tester.pump(pageTransition);
    final List<Duration> times = await sampleTimesOver(
      tester,
      platformViews,
      const Duration(seconds: 2),
    );
    expect(times.length, greaterThanOrEqualTo(2), reason: '$times');
    expect(times.first, lessThanOrEqualTo(const Duration(milliseconds: 400)));
    expect(
      times[1] - times[0],
      lessThanOrEqualTo(const Duration(milliseconds: 700)),
      reason: '$times',
    );
  });
}
