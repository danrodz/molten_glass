import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_element.dart';
import 'package:molten_glass/src/legibility/legibility_coordinator.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';
import 'support/test_values.dart';
import 'support/legibility_harness.dart';

const Color _light = Color(0xFFF2F4F7);

// Room past each wait for the frame and the read-back that follow it.
const Duration _slack = Duration(milliseconds: 150);
// Long enough for the first sample and the check after its change.
final Duration _firstSamples =
    legibilitySampleInterval + legibilitySettleTime + _slack;
// Longer than the longest idle interval, so a timed sample is due.
final Duration _waitForTimedSample =
    legibilityIdleSampleInterval + legibilitySettleTime + _slack;
// The pixel read-back a sample starts finishes on the real clock.
const Duration _readBackTime = Duration(milliseconds: 300);
// Intervals of [_firstSamples] after which sampling waits its longest: one
// per back-off step from the short interval to the idle one, and one more.
final int _idleIntervals = _backOffSteps() + 1;

int _backOffSteps() {
  int steps = 0;
  Duration interval = legibilitySampleInterval;
  while (interval < legibilityIdleSampleInterval) {
    interval *= legibilityIdleBackoffFactor;
    steps += 1;
  }
  return steps;
}

/// The background sits behind its own repaint boundary, so changing it
/// doesn't repaint the glass: only a timed sample can notice.
Widget _screen(ValueNotifier<Color> background) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      children: <Widget>[
        Positioned.fill(
          child: RepaintBoundary(
            child: ValueListenableBuilder<Color>(
              valueListenable: background,
              builder: (BuildContext context, Color color, Widget? _) {
                return ColoredBox(color: color);
              },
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
  );
}

/// Lets the sampling timer run for [duration] of the test's clock, and the
/// read-backs it starts finish.
Future<void> _runSampling(WidgetTester tester, Duration duration) async {
  await tester.pump(duration);
  await tester.runAsync(() => Future<void>.delayed(_readBackTime));
  await tester.pump();
}

void main() {
  testWidgets('a still screen is sampled again when what is behind changes', (
    WidgetTester tester,
  ) async {
    final ValueNotifier<Color> background = ValueNotifier<Color>(_light);
    addTearDown(background.dispose);
    await tester.pumpWidget(_screen(background));
    await _runSampling(tester, _firstSamples);
    await _runSampling(tester, _firstSamples);
    expect(labelColorOf(tester, 'Go'), darkForeground);

    // Draw the new background first: a pump runs due timers before it draws
    // its frame.
    background.value = darkBackdrop;
    await tester.pump();
    await _runSampling(tester, _waitForTimedSample);
    expect(labelColorOf(tester, 'Go'), lightForeground);
  });

  testWidgets('a disposed layer stops sampling', (WidgetTester tester) async {
    await tester.pumpWidget(_screen(ValueNotifier<Color>(_light)));
    await tester.pumpWidget(const SizedBox());
    // The assertion is the framework's: a test fails when a timer is still
    // pending after its widget tree is gone, so the layer's sampling timer
    // must be cancelled with it.
    expect(find.byType(GlassButton), findsNothing);
  });

  testWidgets('turning on Increase Contrast frosts the glass right away', (
    WidgetTester tester,
  ) async {
    final ValueNotifier<Color> background = ValueNotifier<Color>(_light);
    addTearDown(background.dispose);
    Widget withContrast(bool highContrast) => MediaQuery(
      data: MediaQueryData(highContrast: highContrast),
      child: _screen(background),
    );
    await tester.pumpWidget(withContrast(false));
    // Long enough for the sampling to back off to its idle pace.
    for (int interval = 0; interval < _idleIntervals; interval++) {
      await _runSampling(tester, _firstSamples);
    }
    await tester.pumpWidget(withContrast(true));
    // One frame and one read-back, far less than the idle pace.
    await _runSampling(tester, Duration.zero);
    final RenderGlassMember member = tester.renderObject<RenderGlassMember>(
      find.byType(GlassMemberRenderWidget),
    );
    expect(
      member.legibilityState.plan.overlayOpacity,
      greaterThanOrEqualTo(0.86),
    );
  });
}
