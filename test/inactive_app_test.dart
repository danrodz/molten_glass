// Inactive and hidden (Control Center, the app switcher, an incoming call
// banner) show something other than the app over the glass, the same as
// paused: nothing is captured.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/test_values.dart';

const Duration _idle = Duration(seconds: 6);

void main() {
  for (final List<AppLifecycleState> steps in const <List<AppLifecycleState>>[
    <AppLifecycleState>[AppLifecycleState.inactive],
    <AppLifecycleState>[AppLifecycleState.inactive, AppLifecycleState.hidden],
  ]) {
    testWidgetsOnIos('glass takes no captures while the app is '
        '${steps.last.name}', (
      WidgetTester tester,
      FakeIosPlatformViews views,
    ) async {
      views.answerSolid(lightGlassGrey);
      await tester.pumpWidget(
        hostForTest(GlassButton(onPressed: () {}, child: const Text('Go'))),
      );
      expect(await sampleTimesOver(tester, views, _idle), isNotEmpty);
      for (final AppLifecycleState state in steps) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      expect(await sampleTimesOver(tester, views, _idle), isEmpty);
      for (final AppLifecycleState state in steps.reversed.skip(1)) {
        tester.binding.handleAppLifecycleStateChanged(state);
      }
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      expect(await sampleTimesOver(tester, views, _idle), isNotEmpty);
    });
  }
}
