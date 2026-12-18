import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/test_values.dart';

// A layer that repaints
// every frame without moving (an animation beside it on the same page) is
// still a still screen for its glass: sampling backs off to every 2 s, the
// way it does with no frames at all.

class _Spinner extends StatefulWidget {
  const _Spinner();

  @override
  State<_Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<_Spinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 1),
  )..repeat();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      size: const Size(20, 20),
      painter: _SpinnerPainter(_controller),
    );
  }
}

class _SpinnerPainter extends CustomPainter {
  _SpinnerPainter(this.turns) : super(repaint: turns);

  final Animation<double> turns;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(
      Offset.zero & Size(size.width * turns.value, size.height),
      Paint()..color = const Color(0xFF336699),
    );
  }

  @override
  bool shouldRepaint(_SpinnerPainter oldDelegate) => true;
}

void main() {
  testWidgetsOnIos('a layer repainting in place backs off like a still one', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    platformViews.answerSolid(lightGlassGrey);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const _Spinner(),
            GlassButton(onPressed: () {}, child: const Text('Go')),
          ],
        ),
      ),
    );
    // Let it settle and back off.
    for (int index = 0; index < 100; index++) {
      await tester.pump(sampleTimingStep);
    }
    final int before = platformViews.sampleCount;
    for (int index = 0; index < 200; index++) {
      await tester.pump(sampleTimingStep);
    }
    // 10 s at the idle pace is about 5 samples; at the short pace, 40.
    expect(platformViews.sampleCount - before, lessThanOrEqualTo(7));
  });
}
