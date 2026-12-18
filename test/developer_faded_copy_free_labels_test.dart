// A developer's faded copy of the layer's soft dark on text is the
// developer's color, so it doesn't make the free labels beside it (drawn at
// full strength) be planned as faded: the free labels are planned the same
// as beside a developer color one step off the layer's.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

import 'support/legibility_harness.dart';

class _Case {
  const _Case(this.fadedCopy, this.notACopy, this.other, this.backdrop);
  final Color fadedCopy;
  final Color notACopy;
  final Color other;
  final Color backdrop;
}

const List<_Case> _cases = <_Case>[
  _Case(
    Color(0x801C1C1E),
    Color(0x801C1C1F),
    Color(0xFFE8E1D7),
    Color(0xFFCD5FE6),
  ),
  _Case(
    Color(0x4E1C1C1E),
    Color(0x4E1C1C1F),
    Color(0xFFD2F0C6),
    Color(0xFF137611),
  ),
];

Future<Color> _freeLabelColor(
  WidgetTester tester,
  Color developer,
  Color other,
  Color backdrop,
) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    legibilityHost(
      GlassButton(
        onPressed: () {},
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Text('Free'),
            Text('Dev', style: TextStyle(color: developer)),
            Text('Other', style: TextStyle(color: other)),
          ],
        ),
      ),
    ),
  );
  await applySolidSample(tester, backdrop);
  return labelColorOf(tester, 'Free')!;
}

void main() {
  for (final _Case c in _cases) {
    testWidgets("a developer's faded copy of the layer color doesn't fade the "
        'free labels (${c.fadedCopy.toARGB32().toRadixString(16)})', (
      WidgetTester tester,
    ) async {
      final Color withCopy = await _freeLabelColor(
        tester,
        c.fadedCopy,
        c.other,
        c.backdrop,
      );
      final Color withoutCopy = await _freeLabelColor(
        tester,
        c.notACopy,
        c.other,
        c.backdrop,
      );
      expect(withCopy, withoutCopy);
    });
  }
}
