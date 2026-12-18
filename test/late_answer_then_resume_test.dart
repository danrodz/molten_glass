// A capture that answers while a dialog on an outer navigator covers the
// glass is dropped, and sampling comes back after the dialog closes.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/test_values.dart';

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

void main() {
  testWidgetsOnIos('after a capture answered under an outer dialog, sampling '
      'comes back when the dialog closes', (
    WidgetTester tester,
    FakeIosPlatformViews views,
  ) async {
    views.answerSolid(lightGlassGrey);
    final GlobalKey<NavigatorState> root = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_nestedGlass(root));
    await sampleTimesOver(tester, views, _idle);
    views.sampleAnswer = (MethodCall call) => Future<Object?>.delayed(
      _lateAnswer,
      () => solidNativeSample(call, lightGlassGrey),
    );
    await untilNextSample(tester, views);
    root.currentState!.push(
      RawDialogRoute<void>(
        transitionDuration: dialogTransition,
        pageBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
    await tester.pump(_lateAnswer);
    await tester.pump(_lateAnswer);
    views.answerSolid(lightGlassGrey);
    expect(await sampleTimesOver(tester, views, _idle), isEmpty);
    root.currentState!.pop();
    expect(
      await sampleTimesOver(tester, views, const Duration(seconds: 3)),
      isNotEmpty,
    );
  });
}
