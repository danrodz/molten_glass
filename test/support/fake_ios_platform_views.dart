import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/platform/glass_channel_protocol.dart';
import 'test_values.dart';

/// Stands in for the iOS engine: records platform view creations and every
/// message sent to the per-view channels.
class FakeIosPlatformViews {
  /// What the native view answers to `sample`; null answers nothing (as
  /// before a view is in a window).
  Object? Function(MethodCall call)? sampleAnswer;

  /// How long the engine takes to create a view (on a device it is async).
  Duration createDelay = Duration.zero;

  final List<Map<Object?, Object?>> createdViews = <Map<Object?, Object?>>[];
  final List<MethodCall> viewCalls = <MethodCall>[];
  final Set<int> listenedViewIds = <int>{};

  TestDefaultBinaryMessenger get _messenger =>
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void install() {
    _messenger.setMockMethodCallHandler(SystemChannels.platform_views, (
      MethodCall call,
    ) async {
      if (call.method != 'create') return null;
      if (createDelay > Duration.zero) await Future<void>.delayed(createDelay);
      final Map<Object?, Object?> arguments =
          call.arguments as Map<Object?, Object?>;
      final int viewId = arguments['id']! as int;
      createdViews.add(arguments);
      _listenTo(viewId);
      return null;
    });
  }

  void _listenTo(int viewId) {
    if (!listenedViewIds.add(viewId)) return;
    _messenger.setMockMethodCallHandler(
      MethodChannel(moltenGlassViewChannelName(viewId)),
      (MethodCall call) async {
        viewCalls.add(call);
        if (call.method == GlassChannelMethod.sample) {
          return sampleAnswer?.call(call);
        }
        return null;
      },
    );
  }

  Map<Object?, Object?> decodedCreationParams(int index) {
    final Uint8List bytes = createdViews[index]['params']! as Uint8List;
    return const StandardMessageCodec().decodeMessage(
          ByteData.sublistView(bytes),
        )
        as Map<Object?, Object?>;
  }

  List<Map<Object?, Object?>> lastShapes() {
    final MethodCall update = viewCalls.lastWhere(
      (MethodCall call) => call.method == 'update',
    );
    final Map<Object?, Object?> payload =
        update.arguments as Map<Object?, Object?>;
    return <Map<Object?, Object?>>[
      for (final Object? shape in payload['shapes']! as List<Object?>)
        shape! as Map<Object?, Object?>,
    ];
  }

  Future<void> sendFromNative(int viewId, String method, Object? arguments) {
    final ByteData message = const StandardMethodCodec().encodeMethodCall(
      MethodCall(method, arguments),
    );
    return _messenger.handlePlatformMessage(
      moltenGlassViewChannelName(viewId),
      message,
      (ByteData? _) {},
    );
  }

  /// Answers every capture with plain [color].
  void answerSolid(Color color) {
    sampleAnswer = (MethodCall call) => solidNativeSample(call, color);
  }

  /// How many times the layer asked the native view for pixels.
  int get sampleCount => viewCalls
      .where((MethodCall call) => call.method == GlassChannelMethod.sample)
      .length;

  void uninstall() {
    _messenger.setMockMethodCallHandler(SystemChannels.platform_views, null);
    for (final int viewId in listenedViewIds) {
      _messenger.setMockMethodCallHandler(
        MethodChannel(moltenGlassViewChannelName(viewId)),
        null,
      );
    }
  }
}

/// Runs [body] as a widget test on iOS with Apple's glass reported available
/// and the platform views faked by [FakeIosPlatformViews].
void testWidgetsOnIos(
  String description,
  Future<void> Function(WidgetTester tester, FakeIosPlatformViews platformViews)
  body,
) {
  testWidgets(description, (WidgetTester tester) async {
    MoltenGlassSupport.debugIsAvailableOverride = true;
    final FakeIosPlatformViews platformViews = FakeIosPlatformViews()
      ..install();
    try {
      await body(tester, platformViews);
    } finally {
      platformViews.uninstall();
      MoltenGlassSupport.debugIsAvailableOverride = null;
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}

/// Pumps [duration] in [sampleTimingStep]s and returns the time (from the
/// start of the call) of every new sample request.
Future<List<Duration>> sampleTimesOver(
  WidgetTester tester,
  FakeIosPlatformViews platformViews,
  Duration duration,
) async {
  final List<Duration> times = <Duration>[];
  int seen = platformViews.sampleCount;
  for (
    Duration elapsed = sampleTimingStep;
    elapsed <= duration;
    elapsed += sampleTimingStep
  ) {
    await tester.pump(sampleTimingStep);
    final int now = platformViews.sampleCount;
    for (int index = seen; index < now; index++) {
      times.add(elapsed);
    }
    seen = now;
  }
  return times;
}

/// Pumps in [sampleTimingStep]s until a new sample is requested (at most
/// 3 s).
Future<void> untilNextSample(
  WidgetTester tester,
  FakeIosPlatformViews platformViews,
) async {
  const Duration limit = Duration(seconds: 3);
  final int seen = platformViews.sampleCount;
  for (
    Duration elapsed = Duration.zero;
    elapsed < limit;
    elapsed += sampleTimingStep
  ) {
    await tester.pump(sampleTimingStep);
    if (platformViews.sampleCount > seen) return;
  }
  fail('no sample within $limit');
}

/// Centers [child] with a text direction, the minimum a glass widget needs.
Widget hostForTest(Widget child) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Center(child: child),
  );
}

/// A native `sample` answer: the requested area at the requested scale,
/// every pixel [color].
Map<Object?, Object?> solidNativeSample(MethodCall call, Color color) {
  final Map<Object?, Object?> arguments =
      call.arguments! as Map<Object?, Object?>;
  final double scale = (arguments[GlassChannelKey.scale]! as num).toDouble();
  final Map<Object?, Object?> area =
      arguments[GlassChannelKey.area]! as Map<Object?, Object?>;
  final int width = ((area[GlassChannelKey.width]! as num) * scale).ceil();
  final int height = ((area[GlassChannelKey.height]! as num) * scale).ceil();
  final Uint8List pixels = solidRgba(width, height, color);
  return <Object?, Object?>{
    GlassChannelKey.width: width,
    GlassChannelKey.height: height,
    GlassChannelKey.scale: scale,
    GlassChannelKey.pixels: pixels,
  };
}
