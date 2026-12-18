import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/test_values.dart';

// On iOS 26 a capture
// takes time to answer. While one is out, movement must not start another;
// two captures in flight answer out of order and the older one can be
// applied last.

const Duration _captureLatency = Duration(milliseconds: 700);

void main() {
  testWidgetsOnIos('a moving layer never has two captures in flight', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    int outstanding = 0;
    int mostOutstanding = 0;
    platformViews.sampleAnswer = (MethodCall call) {
      outstanding += 1;
      if (outstanding > mostOutstanding) mostOutstanding = outstanding;
      return Future<Map<Object?, Object?>>.delayed(_captureLatency, () {
        outstanding -= 1;
        return solidNativeSample(call, lightGlassGrey);
      });
    };
    double left = 0;
    late StateSetter setLeft;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: StatefulBuilder(
          builder: (BuildContext context, StateSetter setState) {
            setLeft = setState;
            return Stack(
              children: <Widget>[
                Positioned(
                  left: left,
                  top: 100,
                  child: GlassButton(onPressed: () {}, child: const Text('Go')),
                ),
              ],
            );
          },
        ),
      ),
    );
    // Move the button a little every frame for 3 s.
    for (int frame = 0; frame < 60; frame++) {
      setLeft(() => left += 2);
      await tester.pump(sampleTimingStep);
    }
    await tester.pump(_captureLatency * 2);
    expect(platformViews.sampleCount, greaterThan(1));
    expect(mostOutstanding, 1);
  });
}
