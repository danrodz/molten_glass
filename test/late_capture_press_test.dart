import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_element.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';
import 'package:molten_glass/src/platform/glass_channel_protocol.dart';

import 'support/fake_ios_platform_views.dart';
import 'support/legibility_harness.dart';
import 'support/test_values.dart';

// On iOS 26 the
// capture answers a moment after the geometry it was asked with. A capture
// asked for while the label was grown under the finger, that answers once
// the press has sprung back, shows the grown label's ink where the rest-size
// label's sample ring is. Planning from it would read the label's own color
// as the backdrop, and the label would flip. The fake answers late on
// purpose.

const Duration _captureLatency = Duration(milliseconds: 900);
const Duration _hold = Duration(milliseconds: 400);
// Light enough that the soft dark label needs no overlay.
const Color _backdrop = Color(0xFFD8D8D8);
// What the grown label's ink looks like in a capture.
const Color _ink = Color(0xFF1C1C1E);

Map<Object?, Object?> _captureWithInk(MethodCall call, Rect inkInLayer) {
  final Map<Object?, Object?> arguments =
      call.arguments! as Map<Object?, Object?>;
  final double scale = (arguments[GlassChannelKey.scale]! as num).toDouble();
  final Map<Object?, Object?> area =
      arguments[GlassChannelKey.area]! as Map<Object?, Object?>;
  final int width = ((area[GlassChannelKey.width]! as num) * scale).ceil();
  final int height = ((area[GlassChannelKey.height]! as num) * scale).ceil();
  final Uint8List pixels = Uint8List(width * height * bytesPerPixel);
  for (int y = 0; y < height; y++) {
    for (int x = 0; x < width; x++) {
      final Offset point = Offset((x + 0.5) / scale, (y + 0.5) / scale);
      final Color color = inkInLayer.contains(point) ? _ink : _backdrop;
      writeOpaquePixel(pixels, (y * width + x) * bytesPerPixel, color);
    }
  }
  return <Object?, Object?>{
    GlassChannelKey.width: width,
    GlassChannelKey.height: height,
    GlassChannelKey.scale: scale,
    GlassChannelKey.pixels: pixels,
  };
}

Rect _grownAround(Rect rect, Offset center) {
  Offset grow(Offset point) => center + (point - center) * applePressedScale;
  return Rect.fromPoints(grow(rect.topLeft), grow(rect.bottomRight));
}

void main() {
  testWidgetsOnIos('a capture asked for during a press that answers after '
      'the release changes nothing', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    platformViews.answerSolid(_backdrop);
    await tester.pumpWidget(
      legibilityHost(
        GlassButton(onPressed: () {}, child: const Text('Search')),
      ),
    );
    for (int index = 0; index < 60; index++) {
      await tester.pump(sampleTimingStep);
    }
    final RenderGlassMember member = firstGlassMember(tester);
    final LegibilityPlan settled = member.legibilityState.plan;
    final Color settledLabel = labelColorOf(tester, 'Search')!;
    expect(settled.usesDarkForeground, isTrue);

    // Where the label's ink is while held: its rest box grown 14% around the
    // element's center, in layer coordinates.
    final RenderBox layerBox = firstGlassLayer(tester);
    final Rect restGlyph = member.glyphsIn(layerBox).single.rect;
    final Offset elementCenter = MatrixUtils.transformPoint(
      member.getTransformTo(layerBox),
      member.size.center(Offset.zero),
    );
    final Rect grownInk = _grownAround(restGlyph, elementCenter);

    // From now on the first capture answers late and shows the grown label;
    // later ones are plain again.
    int lateAnswers = 0;
    platformViews.sampleAnswer = (MethodCall call) {
      if (lateAnswers > 0) return solidNativeSample(call, _backdrop);
      lateAnswers += 1;
      return Future<Map<Object?, Object?>>.delayed(
        _captureLatency,
        () => _captureWithInk(call, grownInk),
      );
    };
    final int viewId = platformViews.createdViews.single['id']! as int;
    final int identifier = platformViews.lastShapes().single['id']! as int;
    final int samplesBefore = platformViews.sampleCount;

    await platformViews.sendFromNative(viewId, 'pressChanged', <String, Object>{
      'id': identifier,
      'pressed': true,
    });
    for (Duration t = Duration.zero; t < _hold; t += sampleTimingStep) {
      await tester.pump(sampleTimingStep);
    }
    expect(
      platformViews.sampleCount,
      greaterThan(samplesBefore),
      reason: 'a capture was asked for while held',
    );
    await platformViews.sendFromNative(viewId, 'pressChanged', <String, Object>{
      'id': identifier,
      'pressed': false,
    });
    // The spring settles (420 ms) before the late capture answers; then
    // watch every frame until well after it.
    for (
      Duration t = Duration.zero;
      t < _captureLatency * 2;
      t += sampleTimingStep
    ) {
      await tester.pump(sampleTimingStep);
      expect(
        labelColorOf(tester, 'Search'),
        settledLabel,
        reason: 'label at +${t.inMilliseconds} ms after the release',
      );
      expect(
        member.legibilityState.plan.overlayOpacity,
        settled.overlayOpacity,
        reason: 'overlay at +${t.inMilliseconds} ms after the release',
      );
    }
    expect(lateAnswers, 1);
  });
}
