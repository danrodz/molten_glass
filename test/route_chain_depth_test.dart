// Glass two navigators deep (a tab inside a section inside the app): a dialog
// on the root navigator covers it, and it isn't captured while covered.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/test_values.dart';

const Duration _idle = Duration(seconds: 6);

// Glass three navigators deep: root, a tab navigator, a page navigator.
Widget _glassTwoNavigatorsDeep(GlobalKey<NavigatorState> root) {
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
            Navigator(
              onGenerateRoute: (RouteSettings _) => plain(
                Center(
                  child: GlassButton(onPressed: () {}, child: const Text('Go')),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgetsOnIos('glass two navigators deep takes no captures under a '
      'dialog on the root navigator', (
    WidgetTester tester,
    FakeIosPlatformViews views,
  ) async {
    views.answerSolid(lightGlassGrey);
    final GlobalKey<NavigatorState> root = GlobalKey<NavigatorState>();
    await tester.pumpWidget(_glassTwoNavigatorsDeep(root));
    expect(await sampleTimesOver(tester, views, _idle), isNotEmpty);
    root.currentState!.push(
      RawDialogRoute<void>(
        transitionDuration: dialogTransition,
        pageBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
    );
    await tester.pump();
    await tester.pump(dialogTransition);
    expect(await sampleTimesOver(tester, views, _idle), isEmpty);
    root.currentState!.pop();
    await tester.pump(dialogTransition);
    expect(await sampleTimesOver(tester, views, _idle), isNotEmpty);
  });
}
