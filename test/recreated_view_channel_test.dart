import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/legibility_harness.dart';

// Once the
// layer attaches a new native view, the old view's channel stops answering,
// so a late event from the old view can't tap or press the glass.

void main() {
  testWidgetsOnIos('a recreated view leaves the old channel silent', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    int taps = 0;
    await tester.pumpWidget(
      hostForTest(
        GlassButton(onPressed: () => taps += 1, child: const Text('Go')),
      ),
    );
    await tester.pump();
    final int oldViewId = platformViews.createdViews.single['id']! as int;
    final int identifier = platformViews.lastShapes().single['id']! as int;

    await platformViews.sendFromNative(oldViewId, 'tap', <String, Object>{
      'id': identifier,
    });
    expect(taps, 1, reason: 'the live view taps');

    // The engine recreated the view under a new id.
    firstGlassLayer(tester).controller.attachPlatformView(oldViewId + 1000);
    await platformViews.sendFromNative(oldViewId, 'tap', <String, Object>{
      'id': identifier,
    });
    expect(taps, 1, reason: 'the old view no longer reaches the glass');
  });
}
