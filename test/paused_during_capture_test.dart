// A capture that answers while the app is in the background is dropped, and
// it leaves nothing behind: after coming back, sampling resumes at the short
// pace rather than waiting as if something had covered the glass.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/test_values.dart';

const Duration _lateAnswer = Duration(milliseconds: 900);
const Duration _idle = Duration(seconds: 6);

void main() {
  testWidgetsOnIos('back from the background after a capture answered there, '
      'glass is sampled at the short pace', (
    WidgetTester tester,
    FakeIosPlatformViews views,
  ) async {
    views.answerSolid(lightGlassGrey);
    await tester.pumpWidget(
      hostForTest(GlassButton(onPressed: () {}, child: const Text('Go'))),
    );
    await sampleTimesOver(tester, views, _idle);
    views.sampleAnswer = (MethodCall call) => Future<Object?>.delayed(
      _lateAnswer,
      () => solidNativeSample(call, lightGlassGrey),
    );
    await untilNextSample(tester, views);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    // The capture answers while the app is in the background.
    await tester.pump(_lateAnswer);
    await tester.pump(_lateAnswer);
    expect(await sampleTimesOver(tester, views, _idle), isEmpty);
    views.answerSolid(lightGlassGrey);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final List<Duration> times = await sampleTimesOver(
      tester,
      views,
      const Duration(seconds: 2),
    );
    expect(times, isNotEmpty);
    expect(
      times.first,
      lessThanOrEqualTo(const Duration(milliseconds: 300)),
      reason: '$times',
    );
  });
}
