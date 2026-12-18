import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

import 'support/legibility_harness.dart';
import 'support/test_values.dart';

const Duration _settle = Duration(seconds: 3);
const Duration _covered = Duration(seconds: 4);
const Duration _afterPop = Duration(seconds: 3);

const Color _darkPage = Color(0xFF101114);
const Color _lightPage = Color(0xFFF4F4F4);
// Material's default dialog barrier (black at 54%) and exit time.
const Color _dialogBarrier = Color(0x8A000000);

enum _Motion { none, parallax, fade }

Widget _transitionFor(
  _Motion motion,
  Animation<double> animation,
  Animation<double> secondaryAnimation,
  Widget child,
) {
  switch (motion) {
    case _Motion.none:
      return child;
    case _Motion.parallax:
      return SlideTransition(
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
      );
    case _Motion.fade:
      return FadeTransition(opacity: animation, child: child);
  }
}

PageRouteBuilder<void> _route(_Motion motion, Widget page) {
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
        ) => _transitionFor(motion, animation, secondaryAnimation, child),
  );
}

Widget _glassPage() {
  return Stack(
    children: <Widget>[
      const Positioned.fill(child: ColoredBox(color: _darkPage)),
      Center(
        child: GlassButton(
          renderMode: GlassRenderMode.imitation,
          onPressed: () {},
          child: const Text('Go'),
        ),
      ),
    ],
  );
}

/// Advances the clock by [duration] in steps, letting each sample's pixel
/// read-back finish, and returns every color the label showed.
Future<Set<int>> _labelColorsOver(
  WidgetTester tester,
  Duration duration,
) async {
  final Set<int> seen = <int>{};
  for (
    Duration elapsed = Duration.zero;
    elapsed < duration;
    elapsed += sampleTimingStep
  ) {
    await tester.pump(sampleTimingStep);
    await tester.runAsync(() => Future<void>.delayed(readBackTime));
    await tester.pump();
    seen.add(labelColorOf(tester, 'Go')!.toARGB32());
  }
  return seen;
}

/// Glass at [alignment] over a page whose color [pageColor] holds.
Widget _glassOver(
  ValueNotifier<Color> pageColor, {
  Alignment alignment = Alignment.center,
}) {
  return Stack(
    children: <Widget>[
      Positioned.fill(
        child: RepaintBoundary(
          child: ValueListenableBuilder<Color>(
            valueListenable: pageColor,
            builder: (BuildContext context, Color color, Widget? _) =>
                ColoredBox(color: color),
          ),
        ),
      ),
      Align(
        alignment: alignment,
        child: GlassButton(
          renderMode: GlassRenderMode.imitation,
          onPressed: () {},
          child: const Text('Go'),
        ),
      ),
    ],
  );
}

/// [page] inside a navigator of its own (as in a per-tab layout), inside a
/// root navigator reachable through [root].
Widget _nestedNavigators(GlobalKey<NavigatorState> root, Widget page) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Navigator(
      key: root,
      onGenerateRoute: (RouteSettings _) => _route(
        _Motion.none,
        Navigator(
          onGenerateRoute: (RouteSettings _) => _route(_Motion.none, page),
        ),
      ),
    ),
  );
}

/// After whatever covered the glass is gone, the layer samples again: a new
/// page color behind it gets a new label.
Future<void> _expectSamplingAgain(
  WidgetTester tester,
  ValueNotifier<Color> pageColor,
) async {
  final int before = labelColorOf(tester, 'Go')!.toARGB32();
  pageColor.value = pageColor.value == _lightPage ? _darkPage : _lightPage;
  final Set<int> after = await _labelColorsOver(tester, _settle);
  expect(after, contains(isNot(before)));
}

void main() {
  group('glass in a nested navigator', () {
    testWidgets('a dialog on the root navigator is not sampled', (
      WidgetTester tester,
    ) async {
      final ValueNotifier<Color> pageColor = ValueNotifier<Color>(_lightPage);
      addTearDown(pageColor.dispose);
      final GlobalKey<NavigatorState> root = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_nestedNavigators(root, _glassOver(pageColor)));
      await _labelColorsOver(tester, _settle);
      final int before = labelColorOf(tester, 'Go')!.toARGB32();

      root.currentState!.push(
        RawDialogRoute<void>(
          barrierColor: _dialogBarrier,
          transitionDuration: dialogTransition,
          pageBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      );
      final Set<int> whileCovered = await _labelColorsOver(tester, _covered);
      root.currentState!.pop();
      final Set<int> afterPop = await _labelColorsOver(tester, _afterPop);

      expect(whileCovered, <int>{before});
      expect(afterPop, <int>{before});
      await _expectSamplingAgain(tester, pageColor);
    });

    // A slide leaves the outgoing page longest over the trailing edge; a
    // fade covers the center until its last frame.
    const Map<_Motion, Alignment> glassPlaces = <_Motion, Alignment>{
      _Motion.parallax: Alignment.centerRight,
      _Motion.fade: Alignment.center,
    };
    for (final MapEntry<_Motion, Alignment> place in glassPlaces.entries) {
      final _Motion motion = place.key;
      testWidgets('a page on the root navigator is not sampled '
          '(${motion.name})', (WidgetTester tester) async {
        // Dark glass page, light page over it: an outgoing light page
        // sampled through the glass would flip the label to the dark side.
        final ValueNotifier<Color> pageColor = ValueNotifier<Color>(_darkPage);
        addTearDown(pageColor.dispose);
        final GlobalKey<NavigatorState> root = GlobalKey<NavigatorState>();
        await tester.pumpWidget(
          _nestedNavigators(
            root,
            _glassOver(pageColor, alignment: place.value),
          ),
        );
        await _labelColorsOver(tester, _settle);
        final int before = labelColorOf(tester, 'Go')!.toARGB32();

        root.currentState!.push(
          _route(motion, const ColoredBox(color: _lightPage)),
        );
        await _labelColorsOver(tester, _covered);
        root.currentState!.pop();
        final Set<int> afterPop = await _labelColorsOver(tester, _afterPop);

        expect(afterPop, <int>{before});
        await _expectSamplingAgain(tester, pageColor);
      });
    }
  });

  for (final _Motion motion in _Motion.values) {
    testWidgets('a covered page keeps its label through push and pop '
        '(${motion.name})', (WidgetTester tester) async {
      final GlobalKey<NavigatorState> navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Navigator(
            key: navigator,
            onGenerateRoute: (RouteSettings _) => _route(motion, _glassPage()),
          ),
        ),
      );
      await _labelColorsOver(tester, _settle);
      final int before = labelColorOf(tester, 'Go')!.toARGB32();

      navigator.currentState!.push(
        _route(motion, const ColoredBox(color: _lightPage)),
      );
      final Set<int> whileCovered = await _labelColorsOver(tester, _covered);
      navigator.currentState!.pop();
      final Set<int> afterPop = await _labelColorsOver(tester, _afterPop);

      expect(whileCovered, <int>{before});
      expect(afterPop, <int>{before});
    });
  }

  testWidgets('nothing is planned while the app is in the background', (
    WidgetTester tester,
  ) async {
    final ValueNotifier<Color> page = ValueNotifier<Color>(_darkPage);
    addTearDown(page.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: RepaintBoundary(
                child: ValueListenableBuilder<Color>(
                  valueListenable: page,
                  builder: (BuildContext context, Color color, Widget? _) =>
                      ColoredBox(color: color),
                ),
              ),
            ),
            Center(
              child: GlassButton(
                renderMode: GlassRenderMode.imitation,
                onPressed: () {},
                child: const Text('Go'),
              ),
            ),
          ],
        ),
      ),
    );
    await _labelColorsOver(tester, _settle);
    final int before = labelColorOf(tester, 'Go')!.toARGB32();

    // The new page reaches the screen first (a paused app draws no frames),
    // then the app leaves the foreground before the next sample is due.
    page.value = _lightPage;
    await tester.pump();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    // A paused app draws no frames, so watch the plan, which a sample sets
    // at once, rather than the drawn label.
    final Color planned = firstGlassMember(
      tester,
    ).legibilityState.plan.foreground;
    await _labelColorsOver(tester, _covered);
    expect(firstGlassMember(tester).legibilityState.plan.foreground, planned);

    // Back in the foreground, what is behind is checked again.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final Set<int> afterResume = await _labelColorsOver(tester, _settle);
    expect(afterResume, contains(isNot(before)));
  });
}
