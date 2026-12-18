import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass_example/accessibility_dump.dart';

const Color _white = Color(0xFFFFFFFF);
const Color _red = Color(0xFFFF0000);
const double _fadedOpacity = 0.45;

Future<Map<String, Object?>> _describeOnly(
  WidgetTester tester,
  Widget label,
) async {
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: label),
    ),
  );
  final RenderParagraph paragraph = tester.renderObject<RenderParagraph>(
    find.byType(RichText),
  );
  final Map<String, Object?>? item = AccessibilityDumper.describe(paragraph);
  expect(item, isNotNull);
  return item!;
}

void main() {
  testWidgets('a label in one color: that color, counted once', (
    WidgetTester tester,
  ) async {
    final Map<String, Object?> item = await _describeOnly(
      tester,
      const Text('One', style: TextStyle(color: _white)),
    );
    expect(item[AccessibilityDumpKey.color], _white.toARGB32());
    expect(item[AccessibilityDumpKey.colorCount], 1);
  });

  testWidgets('rich text in two colors: no single color, both counted', (
    WidgetTester tester,
  ) async {
    final Map<String, Object?> item = await _describeOnly(
      tester,
      const Text.rich(
        TextSpan(
          style: TextStyle(color: _white),
          children: <InlineSpan>[
            TextSpan(text: 'white '),
            TextSpan(
              text: 'red',
              style: TextStyle(color: _red),
            ),
          ],
        ),
      ),
    );
    expect(item[AccessibilityDumpKey.color], isNull);
    expect(item[AccessibilityDumpKey.colorCount], 2);
  });

  testWidgets('a label with no color declared is dumped, with none', (
    WidgetTester tester,
  ) async {
    final Map<String, Object?> item = await _describeOnly(
      tester,
      const Text('No color'),
    );
    expect(item[AccessibilityDumpKey.color], isNull);
    expect(item[AccessibilityDumpKey.colorCount], 0);
  });

  testWidgets('a faded label is not a disabled one', (
    WidgetTester tester,
  ) async {
    final Map<String, Object?> item = await _describeOnly(
      tester,
      const Opacity(
        opacity: _fadedOpacity,
        child: Text('Faded', style: TextStyle(color: _white)),
      ),
    );
    expect(item[AccessibilityDumpKey.opacity], _fadedOpacity);
    expect(item[AccessibilityDumpKey.disabled], isFalse);
  });

  testWidgets('a label inside a control marked disabled is disabled', (
    WidgetTester tester,
  ) async {
    final Map<String, Object?> item = await _describeOnly(
      tester,
      Semantics(
        enabled: false,
        child: const Text('Off', style: TextStyle(color: _white)),
      ),
    );
    expect(item[AccessibilityDumpKey.disabled], isTrue);
  });

  testWidgets('the nearest control that says enabled or not decides', (
    WidgetTester tester,
  ) async {
    final Map<String, Object?> item = await _describeOnly(
      tester,
      Semantics(
        enabled: false,
        child: Semantics(
          enabled: true,
          child: const Text('On', style: TextStyle(color: _white)),
        ),
      ),
    );
    expect(item[AccessibilityDumpKey.disabled], isFalse);
  });
}
