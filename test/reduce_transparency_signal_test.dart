import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/platform/glass_channel_protocol.dart';

void main() {
  const MethodChannel plugin = MethodChannel(moltenGlassPluginChannelName);

  setUp(MoltenGlassAccessibility.debugReset);
  tearDown(() {
    MoltenGlassAccessibility.debugReset();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(plugin, null);
  });

  testWidgets(
    'iOS: the setting is read from the plugin and follows its changes',
    (WidgetTester tester) async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(plugin, (MethodCall call) async {
            if (call.method != GlassChannelMethod.accessibilitySettings) {
              return null;
            }
            return <String, Object?>{GlassChannelKey.reduceTransparency: true};
          });
      expect(MoltenGlassAccessibility.reduceTransparency.value, isFalse);
      await tester.pump();
      expect(MoltenGlassAccessibility.reduceTransparency.value, isTrue);

      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .handlePlatformMessage(
            moltenGlassPluginChannelName,
            const StandardMethodCodec().encodeMethodCall(
              const MethodCall(
                GlassChannelMethod.accessibilityChanged,
                <String, Object?>{GlassChannelKey.reduceTransparency: false},
              ),
            ),
            (ByteData? _) {},
          );
      expect(MoltenGlassAccessibility.reduceTransparency.value, isFalse);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets('elsewhere there is no such setting to read', (
    WidgetTester tester,
  ) async {
    bool asked = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(plugin, (MethodCall call) async {
          asked = true;
          return null;
        });
    expect(MoltenGlassAccessibility.reduceTransparency.value, isFalse);
    await tester.pump();
    expect(asked, isFalse);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
