import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

import 'support/legibility_harness.dart';
import 'support/test_values.dart';

void main() {
  testWidgets('turning interactive off mid-press ends the press', (
    WidgetTester tester,
  ) async {
    Widget button({required bool interactive}) => legibilityHost(
      GlassButton(
        interactive: interactive,
        renderMode: GlassRenderMode.imitation,
        onPressed: () {},
        child: const Text('Hold'),
      ),
    );
    await tester.pumpWidget(button(interactive: true));
    final TestGesture press = await tester.startGesture(
      tester.getCenter(find.text('Hold')),
    );
    await tester.pumpAndSettle();
    expect(
      firstGlassMember(tester).pressProgress,
      greaterThan(pressSettledProgress),
    );

    await tester.pumpWidget(button(interactive: false));
    await tester.pumpAndSettle();
    expect(firstGlassMember(tester).pressProgress, 0);
    await press.up();
    await tester.pumpAndSettle();
    expect(firstGlassMember(tester).pressProgress, 0);
  });
}
