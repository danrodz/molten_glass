import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/platform/glass_channel_protocol.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/test_values.dart';

// The schedule the layer promises: 250 ms while things change, doubling to
// at most 2 s while nothing does, and 500 ms after a change before checking
// it. The numbers are written out here on purpose, so changing them in the
// package fails these tests.
// Light enough that the plan needs no overlay: the fake's capture is plain
// color, while a real capture also shows the overlay the layer painted (and
// the sampler takes it back out).

Widget _button({Alignment alignment = Alignment.center}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: alignment,
      child: GlassButton(onPressed: () {}, child: const Text('Go')),
    ),
  );
}

void main() {
  testWidgetsOnIos('the native view is sampled soon after it attaches', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    platformViews.answerSolid(lightGlassGrey);
    await tester.pumpWidget(_button());
    final List<Duration> times = await sampleTimesOver(
      tester,
      platformViews,
      const Duration(milliseconds: 600),
    );
    expect(times, isNotEmpty);
    expect(times.first, lessThanOrEqualTo(const Duration(milliseconds: 400)));
  });

  testWidgetsOnIos('the native view is sampled at one pixel per point', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    // At half a pixel per point the thin dark refraction beside a label
    // averages away, and the plan would expect more contrast than the screen
    // shows.
    platformViews.answerSolid(lightGlassGrey);
    await tester.pumpWidget(_button());
    await sampleTimesOver(
      tester,
      platformViews,
      const Duration(milliseconds: 600),
    );
    final MethodCall sample = platformViews.viewCalls.firstWhere(
      (MethodCall call) => call.method == GlassChannelMethod.sample,
    );
    final Map<Object?, Object?> arguments =
        sample.arguments! as Map<Object?, Object?>;
    expect(arguments[GlassChannelKey.scale], 1);
  });

  testWidgetsOnIos('a view that attaches late is sampled soon after', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    // By then the layer has asked for pixels with no view and backed off;
    // the attach itself has to bring the next sample.
    platformViews.createDelay = const Duration(milliseconds: 1200);
    platformViews.answerSolid(lightGlassGrey);
    await tester.pumpWidget(_button());
    Duration? attachedAt;
    Duration? firstSampleAt;
    for (
      Duration elapsed = sampleTimingStep;
      elapsed <= const Duration(seconds: 3);
      elapsed += sampleTimingStep
    ) {
      await tester.pump(sampleTimingStep);
      if (attachedAt == null && platformViews.createdViews.isNotEmpty) {
        attachedAt = elapsed;
      }
      if (firstSampleAt == null && platformViews.sampleCount > 0) {
        firstSampleAt = elapsed;
      }
    }
    expect(attachedAt, isNotNull);
    expect(firstSampleAt, isNotNull);
    expect(
      firstSampleAt! - attachedAt!,
      lessThanOrEqualTo(const Duration(milliseconds: 300)),
    );
  });

  testWidgetsOnIos('a change is checked 500 ms later, not sooner', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    platformViews.answerSolid(lightGlassGrey);
    await tester.pumpWidget(_button());
    // The first sample changes the label (nothing was planned before).
    final List<Duration> times = await sampleTimesOver(
      tester,
      platformViews,
      const Duration(seconds: 2),
    );
    expect(times.length, greaterThanOrEqualTo(2));
    expect(
      times[1] - times[0],
      greaterThanOrEqualTo(const Duration(milliseconds: 450)),
    );
  });

  testWidgetsOnIos('a still screen backs off to every 2 s, no slower', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    platformViews.answerSolid(lightGlassGrey);
    await tester.pumpWidget(_button());
    await sampleTimesOver(tester, platformViews, const Duration(seconds: 5));
    final List<Duration> times = await sampleTimesOver(
      tester,
      platformViews,
      const Duration(seconds: 20),
    );
    // About one sample every 2 s: not 250 ms (no back-off), not 4 s or more
    // (no cap).
    expect(times.length, inInclusiveRange(9, 11));
    for (int index = 1; index < times.length; index++) {
      expect(
        (times[index] - times[index - 1]).inMilliseconds,
        inInclusiveRange(1950, 2100),
      );
    }
  });

  testWidgetsOnIos('moving glass is sampled again at the short pace', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    platformViews.answerSolid(lightGlassGrey);
    await tester.pumpWidget(_button());
    await sampleTimesOver(tester, platformViews, const Duration(seconds: 6));
    // Move right after an idle sample, so the next idle one is 2 s away and
    // only the move can bring a sample sooner.
    await untilNextSample(tester, platformViews);
    await tester.pumpWidget(_button(alignment: Alignment.topLeft));
    final List<Duration> times = await sampleTimesOver(
      tester,
      platformViews,
      const Duration(seconds: 1),
    );
    expect(times, isNotEmpty);
    expect(times.first, lessThanOrEqualTo(const Duration(milliseconds: 300)));
  });

  testWidgetsOnIos('glass scrolled inside a list item is sampled again at '
      'the short pace', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    // Each list item is a repaint boundary above the button's own layer, so
    // scrolling moves the layer without repainting it.
    platformViews.answerSolid(lightGlassGrey);
    final ScrollController scroll = ScrollController();
    addTearDown(scroll.dispose);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: ListView(
          controller: scroll,
          children: <Widget>[
            for (int index = 0; index < 20; index++)
              SizedBox(
                height: 120,
                child: Center(
                  child: index == 1
                      ? GlassButton(onPressed: () {}, child: const Text('Go'))
                      : const SizedBox.shrink(),
                ),
              ),
          ],
        ),
      ),
    );
    await sampleTimesOver(tester, platformViews, const Duration(seconds: 6));
    await untilNextSample(tester, platformViews);
    scroll.jumpTo(80);
    final List<Duration> times = await sampleTimesOver(
      tester,
      platformViews,
      const Duration(seconds: 1),
    );
    expect(times, isNotEmpty);
    expect(times.first, lessThanOrEqualTo(const Duration(milliseconds: 300)));
  });

  testWidgetsOnIos('an empty capture is retried, less often each time', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    platformViews.sampleAnswer = null;
    await tester.pumpWidget(_button());
    final List<Duration> times = await sampleTimesOver(
      tester,
      platformViews,
      const Duration(seconds: 5),
    );
    expect(times.length, inInclusiveRange(3, 6));
    expect(times[2] - times[1], greaterThan(times[1] - times[0]));
  });

  testWidgetsOnIos('a failed sample is retried, less often each time', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    platformViews.sampleAnswer = (MethodCall _) =>
        throw PlatformException(code: 'capture-failed');
    await tester.pumpWidget(_button());
    final List<Duration> times = await sampleTimesOver(
      tester,
      platformViews,
      const Duration(seconds: 5),
    );
    expect(times.length, inInclusiveRange(3, 6));
  });
}
