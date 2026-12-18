import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_element.dart';
import 'package:molten_glass/src/glass_layer.dart';
import 'support/test_values.dart';
import 'support/legibility_harness.dart';

const Duration _settleBeforePress = Duration(seconds: 4);
const Duration _hold = Duration(seconds: 2);
const Duration _afterRelease = Duration(seconds: 2);
const Duration _shortTap = Duration(milliseconds: 150);

Widget _screen(Color background, String label) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      children: <Widget>[
        Positioned.fill(child: ColoredBox(color: background)),
        Center(
          child: GlassButton(
            renderMode: GlassRenderMode.imitation,
            onPressed: () {},
            child: Text(label),
          ),
        ),
      ],
    ),
  );
}

/// Advances the test clock by [duration] in sampling-sized steps, letting
/// each pixel read-back finish, and returns every label color seen.
Future<Set<int>> _colorsOver(
  WidgetTester tester,
  String label,
  Duration duration,
) async {
  final Set<int> seen = <int>{};
  for (
    Duration elapsed = Duration.zero;
    elapsed < duration;
    elapsed += sampleTimingStep
  ) {
    await tester.pump(sampleTimingStep);
    await tester.runAsync(() => Future<void>.delayed(readBackTime));
    await tester.pump();
    seen.add(labelColorOf(tester, label)!.toARGB32());
  }
  return seen;
}

Future<int> _settledColor(WidgetTester tester, Color background) async {
  await tester.pumpWidget(_screen(background, 'Search'));
  await _colorsOver(tester, 'Search', _settleBeforePress);
  return labelColorOf(tester, 'Search')!.toARGB32();
}

void main() {
  // Mid greys, where the light and the dark label cost about the same: the
  // ones where a label covering its own sample ring flipped every second.
  for (final int grey in <int>[0x50, 0x7F, 0x98]) {
    final Color background = Color.fromARGB(255, grey, grey, grey);

    testWidgets('a held press keeps the label color (grey $grey)', (
      WidgetTester tester,
    ) async {
      final int atRest = await _settledColor(tester, background);
      final TestGesture press = await tester.startGesture(
        tester.getCenter(find.text('Search')),
      );
      final Set<int> whileHeld = await _colorsOver(tester, 'Search', _hold);
      await press.up();
      final Set<int> afterRelease = await _colorsOver(
        tester,
        'Search',
        _afterRelease,
      );
      expect(whileHeld, <int>{atRest});
      expect(afterRelease, <int>{atRest});
    });

    testWidgets('a short tap keeps the label color (grey $grey)', (
      WidgetTester tester,
    ) async {
      final int atRest = await _settledColor(tester, background);
      final TestGesture press = await tester.startGesture(
        tester.getCenter(find.text('Search')),
      );
      final Set<int> seen = await _colorsOver(tester, 'Search', _shortTap);
      await press.up();
      seen.addAll(await _colorsOver(tester, 'Search', _afterRelease));
      expect(seen, <int>{atRest});
    });
  }

  testWidgets('a pressed label is measured where it is drawn', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_screen(const Color(0xFF808080), 'Search'));
    final Rect atRest = tester.getRect(find.text('Search'));
    final TestGesture press = await tester.startGesture(atRest.center);
    await tester.pumpAndSettle();
    final Rect pressed = tester.getRect(find.text('Search'));
    expect(pressed.width / atRest.width, closeTo(applePressedScale, 0.001));
    expect(pressed.center, offsetMoreOrLessEquals(atRest.center));

    final RenderGlassMember member = tester.renderObject<RenderGlassMember>(
      find.byType(GlassMemberRenderWidget),
    );
    final RenderGlassLayer layer = tester.renderObject<RenderGlassLayer>(
      findGlassLayerRenderWidget(),
    );
    final Rect glyph = member.glyphsIn(layer).single.rect;
    final Rect paragraph = MatrixUtils.transformRect(
      tester
          .renderObject<RenderParagraph>(
            find.descendant(
              of: find.text('Search'),
              matching: find.byType(RichText),
            ),
          )
          .getTransformTo(null),
      Offset.zero & tester.getSize(find.text('Search')),
    );
    expect(glyph.width, closeTo(paragraph.width, 0.001));
    expect(paragraph.width / atRest.width, closeTo(applePressedScale, 0.001));
    await press.up();
    await tester.pumpAndSettle();
  });
}
