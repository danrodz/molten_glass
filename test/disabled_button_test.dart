import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

import 'support/fake_ios_platform_views.dart';

Widget _disabledButtonOverBackground(
  VoidCallback onBackgroundTap, {
  GlassRenderMode mode = GlassRenderMode.automatic,
}) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onBackgroundTap,
      child: Center(
        child: GlassButton(
          renderMode: mode,
          onPressed: null,
          child: const Text('Off'),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('a disabled button takes the tap instead of what is behind it', (
    WidgetTester tester,
  ) async {
    int backgroundTaps = 0;
    await tester.pumpWidget(
      _disabledButtonOverBackground(() => backgroundTaps += 1),
    );
    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    expect(backgroundTaps, 0);

    await tester.tapAt(const Offset(5, 5));
    expect(backgroundTaps, 1);
  });

  testWidgetsOnIos('a disabled button takes the tap on iOS 26 too', (
    WidgetTester tester,
    FakeIosPlatformViews platformViews,
  ) async {
    int backgroundTaps = 0;
    await tester.pumpWidget(
      _disabledButtonOverBackground(() => backgroundTaps += 1),
    );
    await tester.pump();
    expect(platformViews.lastShapes().single['tappable'], false);
    await tester.tap(find.text('Off'));
    await tester.pumpAndSettle();
    expect(backgroundTaps, 0);
  });

  testWidgets('a disabled button is announced as a disabled button', (
    WidgetTester tester,
  ) async {
    final SemanticsHandle handle = tester.ensureSemantics();
    await tester.pumpWidget(_disabledButtonOverBackground(() {}));
    final SemanticsNode node = tester.getSemantics(find.text('Off'));
    expect(node.flagsCollection.isButton, isTrue);
    expect(node.flagsCollection.isEnabled, Tristate.isFalse);
    handle.dispose();
  });
}
