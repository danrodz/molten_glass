// After a dialog on an outer navigator closes, the glass is looked at again
// at the short pace while it was covered, so the first capture comes one look
// plus the settle after the dialog is gone, not an idle wait later.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/test_values.dart';

const Duration _idle = Duration(seconds: 6);
// One look while hidden (250 ms), the settle (500 ms), one pump step.
const Duration _latestFirstCapture = Duration(milliseconds: 800);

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

void main() {
  for (final int openMilliseconds in const <int>[6000, 6500, 7000, 7500]) {
    testWidgetsOnIos('after an outer dialog open for $openMilliseconds ms '
        'closes, the first capture comes within a look and a settle', (
      WidgetTester tester,
      FakeIosPlatformViews views,
    ) async {
      views.answerSolid(lightGlassGrey);
      final GlobalKey<NavigatorState> root = GlobalKey<NavigatorState>();
      await tester.pumpWidget(_nestedGlass(root));
      await sampleTimesOver(tester, views, _idle);
      root.currentState!.push(
        RawDialogRoute<void>(
          transitionDuration: dialogTransition,
          pageBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
      );
      await sampleTimesOver(
        tester,
        views,
        Duration(milliseconds: openMilliseconds),
      );
      root.currentState!.pop();
      final List<Duration> times = await sampleTimesOver(
        tester,
        views,
        const Duration(seconds: 3),
      );
      expect(times, isNotEmpty);
      expect(
        times.first,
        lessThanOrEqualTo(_latestFirstCapture),
        reason: '$times',
      );
    });
  }
}
