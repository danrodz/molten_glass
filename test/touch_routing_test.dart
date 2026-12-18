import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

import 'support/fake_ios_platform_views.dart';

bool _hitReachesPlatformView(WidgetTester tester, Offset position) {
  final HitTestResult result = HitTestResult();
  tester.binding.hitTestInView(result, position, tester.view.viewId);
  return result.path.any(
    (HitTestEntry entry) => entry.target is RenderUiKitView,
  );
}

void main() {
  testWidgetsOnIos(
    'an opaque widget around native glass does not eat its taps',
    (WidgetTester tester, FakeIosPlatformViews platformViews) async {
      await tester.pumpWidget(
        hostForTest(
          GlassGroup.custom(
            child: Container(
              color: const Color(0x01000000),
              padding: const EdgeInsets.all(20),
              child: GlassButton(onPressed: () {}, child: const Text('Btn')),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(
        _hitReachesPlatformView(tester, tester.getCenter(find.text('Btn'))),
        isTrue,
      );

      final Offset onTheContainerOnly =
          tester.getTopLeft(find.byType(Container)) + const Offset(5, 5);
      expect(_hitReachesPlatformView(tester, onTheContainerOnly), isFalse);
    },
  );
}
