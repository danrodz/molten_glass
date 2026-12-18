import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/legibility/legibility_math.dart';

import 'support/legibility_harness.dart';

// Labels close to the edge of their glass, sampled over time with nothing
// moving: the label must settle and stay. The capture includes what lies
// around the glass, and the glass's outermost pixels mix that with a
// partly covered overlay; read as if fully covered, they argued for the
// other side every sample and the label flipped forever.

const Duration _sampleStep = Duration(milliseconds: 100);
const Duration _readBack = Duration(milliseconds: 30);
const int _warmUpSteps = 20;
const int _watchedSteps = 30;

// Mid greys, where the light and the dark label cost about the same.
const List<int> _greys = <int>[0x60, 0x70, 0x80, 0x90];

const Map<String, EdgeInsets> _paddings = <String, EdgeInsets>{
  'touching the edge': EdgeInsets.zero,
  '2 pt': EdgeInsets.all(2),
  '3 pt': EdgeInsets.all(3),
  '6 pt': EdgeInsets.all(6),
  'a 10 x 4 pill': EdgeInsets.symmetric(horizontal: 10, vertical: 4),
};

Widget _tightLabel(Color backdrop, EdgeInsets padding) {
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Stack(
      children: <Widget>[
        Positioned.fill(child: ColoredBox(color: backdrop)),
        Center(
          child: GlassSurface(
            renderMode: GlassRenderMode.imitation,
            padding: padding,
            child: const Text('Tight label'),
          ),
        ),
      ],
    ),
  );
}

Future<void> _advance(WidgetTester tester) async {
  await tester.pump(_sampleStep);
  await tester.runAsync(() => Future<void>.delayed(_readBack));
  await tester.pump();
}

/// How many times the label changed color while nothing moved.
Future<int> _changesAtRest(WidgetTester tester) async {
  for (int step = 0; step < _warmUpSteps; step++) {
    await _advance(tester);
  }
  Color previous = labelColorOf(tester, 'Tight label')!;
  int changes = 0;
  for (int step = 0; step < _watchedSteps; step++) {
    await _advance(tester);
    final Color now = labelColorOf(tester, 'Tight label')!;
    if (now != previous) changes++;
    previous = now;
  }
  return changes;
}

void main() {
  for (final MapEntry<String, EdgeInsets> padding in _paddings.entries) {
    testWidgets('a label ${padding.key} from the edge settles and stays', (
      WidgetTester tester,
    ) async {
      final Map<int, int> changesByGrey = <int, int>{};
      for (final int grey in _greys) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(
          _tightLabel(Color.fromARGB(255, grey, grey, grey), padding.value),
        );
        changesByGrey[grey] = await _changesAtRest(tester);
      }
      expect(changesByGrey.values, everyElement(0), reason: '$changesByGrey');
    });
  }

  testWidgets('a label touching the edge is still planned', (
    WidgetTester tester,
  ) async {
    // Light glass: left unplanned, the default light label would vanish.
    const Color lightBackdrop = Color(0xFFC0C0C0);
    await tester.pumpWidget(_tightLabel(lightBackdrop, EdgeInsets.zero));
    await _changesAtRest(tester);
    expect(labelColorOf(tester, 'Tight label'), darkForeground);
  });
}
