import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass_example/calm_screen.dart';
import 'package:molten_glass_example/demo_tab_bar.dart';
import 'package:molten_glass_example/main.dart';

import 'support/phone.dart';

// The package's two label colors, spelled out rather than imported: the test
// is about what the icons are drawn with, and a change to either color
// should be seen here too. A soft near-black and an off-white; never flat
// black, which is what an icon theme that replaces the glass's own falls back
// to.
const Set<int> _glassLabelColors = <int>{0xC21C1C1E, 0xF0FEFEFE};
const int _flatBlack = 0xFF000000;

Future<void> _pumpOnPhone(WidgetTester tester, Widget app) async {
  tester.view.physicalSize = phoneLogicalSize * phonePixelRatio;
  tester.view.devicePixelRatio = phonePixelRatio;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
  await tester.runAsync(GlassLegibilityTesting.sampleNow);
  await tester.pump();
}

/// The color every icon of the tab bar is drawn with.
List<int> _tabBarIconColors(WidgetTester tester) {
  final Iterable<RichText> icons = tester.widgetList<RichText>(
    find.descendant(
      of: find.byType(DemoTabBar),
      matching: find.descendant(
        of: find.byType(Icon),
        matching: find.byType(RichText),
      ),
    ),
  );
  return <int>[
    for (final RichText icon in icons) icon.text.style!.color!.toARGB32(),
  ];
}

void _expectGlassLabelColors(List<int> colors) {
  expect(colors, hasLength(5), reason: 'four tabs and the search button');
  for (final int color in colors) {
    expect(color, isNot(_flatBlack));
    expect(
      _glassLabelColors,
      contains(color),
      reason: 'icon drawn with 0x${color.toRadixString(16)}',
    );
  }
}

void main() {
  testWidgets('the tab bar icons take the glass label color (busy page)', (
    WidgetTester tester,
  ) async {
    await _pumpOnPhone(tester, const MoltenGlassExampleApp());
    _expectGlassLabelColors(_tabBarIconColors(tester));
  });

  testWidgets('the tab bar icons take the glass label color (calm sky)', (
    WidgetTester tester,
  ) async {
    await _pumpOnPhone(
      tester,
      WidgetsApp(
        color: const Color(0xFFFFFFFF),
        builder: (BuildContext context, Widget? child) =>
            const CalmScreen(renderMode: GlassRenderMode.imitation),
      ),
    );
    _expectGlassLabelColors(_tabBarIconColors(tester));
  });
}
