import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
// The test fakes the package's per-view channel, so it uses the package's own
// name for it rather than retyping it.
// ignore: implementation_imports
import 'package:molten_glass/src/platform/glass_channel_protocol.dart';
import 'package:molten_glass_example/backdrop.dart';
import 'package:molten_glass_example/calm_screen.dart';
import 'package:molten_glass_example/checks_screen.dart';
import 'package:molten_glass_example/launch_environment.dart';
import 'package:molten_glass_example/main.dart';
import 'package:molten_glass_example/refraction_probe_screen.dart';

import 'support/phone.dart';

/// A point inside the demo's scrolling body (which ends 16 points from the
/// edge), beside the glass rows, clear of every glass element.
const Offset _pointBesideTheGlass = Offset(375, 330);
const Offset _upwardDrag = Offset(0, -200);

/// Every screen of the example: the launch value that opens it (the demo
/// opens without one) and the widget that shows it.
enum _Screen {
  demo(null, GlassDemoScreen),
  checks(LaunchVariable.checksScreen, GlassChecksScreen),
  calm(LaunchVariable.calmScreen, CalmScreen),
  refractionProbe(LaunchVariable.refractionProbeScreen, RefractionProbeScreen);

  const _Screen(this.startScreen, this.widgetType);

  final String? startScreen;
  final Type widgetType;
}

/// Gives the native path a platform view to talk to in tests. The package's
/// own fake (its test/support) isn't part of the published package, so the
/// example keeps this minimal copy: create, and a silent per-view channel.
void _fakeIosPlatformViews() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform_views, (
        MethodCall call,
      ) async {
        if (call.method != 'create') return null;
        final int viewId =
            (call.arguments as Map<Object?, Object?>)['id']! as int;
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
              MethodChannel(moltenGlassViewChannelName(viewId)),
              (MethodCall _) async => null,
            );
        return null;
      });
}

/// Loads [variables] as the example's launch environment through the
/// channel the iOS runner answers, the one route into it a test can feed.
/// The example reads that channel only on iOS, so the platform is iOS while
/// it loads.
Future<void> _loadLaunchEnvironment(Map<String, String> variables) async {
  const MethodChannel channel = MethodChannel(LaunchEnvironmentChannel.name);
  final TestDefaultBinaryMessenger messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(channel, (MethodCall _) async {
    return variables;
  });
  final TargetPlatform? platformBefore = debugDefaultTargetPlatformOverride;
  debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  try {
    await LaunchEnvironment.load();
  } finally {
    debugDefaultTargetPlatformOverride = platformBefore;
    messenger.setMockMethodCallHandler(channel, null);
  }
}

/// Opens [screen] the way a script does, by the launch environment, so no
/// tap that might not land decides which screen gets checked.
Future<void> _pumpExample(
  WidgetTester tester,
  _Screen screen, {
  double textScale = 1,
}) async {
  await _loadLaunchEnvironment(<String, String>{
    LaunchVariable.startScreen: ?screen.startScreen,
  });
  addTearDown(() => _loadLaunchEnvironment(const <String, String>{}));
  tester.view.physicalSize = phoneLogicalSize * phonePixelRatio;
  tester.view.devicePixelRatio = phonePixelRatio;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(const MoltenGlassExampleApp());
  await tester.pumpAndSettle();
  _expectShowing(screen);
}

/// Fails unless [expected] is the screen on display. The demo screen is the
/// app's home and stays mounted under the others, so it shows when none of
/// them does.
void _expectShowing(_Screen expected) {
  for (final _Screen screen in _Screen.values) {
    if (screen == _Screen.demo) continue;
    expect(
      find.byType(screen.widgetType),
      screen == expected ? findsOneWidget : findsNothing,
      reason: 'expected the ${expected.name} screen',
    );
  }
  expect(find.byType(GlassDemoScreen), findsOneWidget);
}

/// Lets the legibility layer sample what is on screen (it can't on its own
/// under fake time) and apply its label colors and overlays.
Future<void> _settleLegibility(WidgetTester tester) async {
  await tester.runAsync(GlassLegibilityTesting.sampleNow);
  await tester.pump();
}

Future<void> _expectGuidelines(
  WidgetTester tester,
  String screen, {
  bool checkTextContrast = true,
}) async {
  final SemanticsHandle handle = tester.ensureSemantics();
  await _settleLegibility(tester);
  await expectLater(
    tester,
    meetsGuideline(iOSTapTargetGuideline),
    reason: '$screen: iOS tap targets',
  );
  // 48 dp is Android's rule; on iOS the rule is Apple's 44 pt, checked above.
  if (defaultTargetPlatform != TargetPlatform.iOS) {
    await expectLater(
      tester,
      meetsGuideline(androidTapTargetGuideline),
      reason: '$screen: Android tap targets',
    );
  }
  await expectLater(
    tester,
    meetsGuideline(labeledTapTargetGuideline),
    reason: '$screen: labeled tap targets',
  );
  if (checkTextContrast) {
    await expectLater(
      tester,
      meetsGuideline(textContrastGuideline),
      reason: '$screen: text contrast',
    );
  }
  handle.dispose();
}

void main() {
  // A tap that lands on nothing fails the test instead of printing a warning.
  setUpAll(() => WidgetController.hitTestWarningShouldBeFatal = true);
  tearDown(() => MoltenGlassSupport.debugIsAvailableOverride = null);

  for (final _Screen screen in _Screen.values) {
    testWidgets('${screen.name} screen meets the guidelines (imitation)', (
      WidgetTester tester,
    ) async {
      await _pumpExample(tester, screen);
      await _expectGuidelines(tester, '${screen.name}/imitation');
    });

    testWidgets('${screen.name} screen meets the guidelines (native path)', (
      WidgetTester tester,
    ) async {
      MoltenGlassSupport.debugIsAvailableOverride = true;
      _fakeIosPlatformViews();
      await _pumpExample(tester, screen);
      // Without a real native view there is no glass under the labels in a
      // widget test, so text contrast on the native path is measured on the
      // simulator instead (the measurement from screenshots, Apple's audit).
      await _expectGuidelines(
        tester,
        '${screen.name}/native',
        checkTextContrast: false,
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('${screen.name} screen at 2x text: nothing overflows and the '
        'guidelines hold', (WidgetTester tester) async {
      await _pumpExample(tester, screen, textScale: 2);
      expect(tester.takeException(), isNull, reason: '${screen.name} at 2x');
      // Flutter's text-contrast check judges a label by its unscaled size: at
      // 2x a 15-point label is drawn at 30 points, which WCAG counts as large
      // text (3:1), and the package plans it that way. Text contrast at large
      // sizes is measured from the drawn pixels instead.
      await _expectGuidelines(
        tester,
        '${screen.name}/imitation at 2x',
        checkTextContrast: false,
      );
    });
  }

  testWidgets(
    'a drag between the glass scrolls the page behind it',
    (WidgetTester tester) async {
      await _pumpExample(tester, _Screen.demo);
      final ScrollableState backdrop = tester.state<ScrollableState>(
        find.descendant(
          of: find.byType(ColorfulScrollingBackdrop),
          matching: find.byType(Scrollable),
        ),
      );
      final double before = backdrop.position.pixels;
      await tester.dragFrom(_pointBesideTheGlass, _upwardDrag);
      await tester.pumpAndSettle();
      expect(backdrop.position.pixels, greaterThan(before));
    },
    variant: TargetPlatformVariant(<TargetPlatform>{
      TargetPlatform.iOS,
      TargetPlatform.android,
    }),
  );
}
