import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

// The backdrop goes through one color treatment, saturation 0.9 and a lift of
// 10, and then the blur. The numbers are written out on purpose.

// Rec. 709 luminance weights, as the saturation matrix keeps luminance.
const double _redWeight = 0.2126;
const double _greenWeight = 0.7152;
const double _blueWeight = 0.0722;

final RegExp _colorMatrix = RegExp(
  r'ColorFilter\.matrix\(\[([^\]]*)\]\) -> (?:ImageFilter\.)?blur\(',
);
final RegExp _blur = RegExp(r'blur\(([\d.]+), ([\d.]+)');

List<double> _expectedMatrix(final double saturation, final double lift) {
  final double inverse = 1 - saturation;
  return <double>[
    inverse * _redWeight + saturation, inverse * _greenWeight,
    inverse * _blueWeight, 0, lift, //
    inverse * _redWeight, inverse * _greenWeight + saturation,
    inverse * _blueWeight, 0, lift, //
    inverse * _redWeight, inverse * _greenWeight,
    inverse * _blueWeight + saturation, 0, lift, //
    0, 0, 0, 1, 0, //
  ];
}

List<String> _backdropFilters(final WidgetTester tester) {
  final List<String> filters = <String>[];
  void walk(final Layer layer) {
    if (layer is BackdropFilterLayer) filters.add('${layer.filter}');
    if (layer is! ContainerLayer) return;
    Layer? child = layer.firstChild;
    while (child != null) {
      walk(child);
      child = child.nextSibling;
    }
  }

  walk(tester.binding.renderViews.first.debugLayer!);
  return filters;
}

void main() {
  const Map<GlassStyle, (double, double, double)> expected =
      <GlassStyle, (double, double, double)>{
        // saturation, lift, body blur
        GlassStyle.regular: (0.9, 10, 9),
      };
  expected.forEach((
    final GlassStyle style,
    final (double, double, double) numbers,
  ) {
    final (double saturation, double lift, double bodyBlur) = numbers;
    testWidgets('${style.name} glass: body and perimeter share one color '
        'treatment before the blur', (final WidgetTester tester) async {
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: Center(
            child: SizedBox(
              width: 200,
              height: 100,
              child: GlassSurface(
                style: style,
                adaptiveLegibility: false,
                renderMode: GlassRenderMode.flutter,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      final List<String> filters = _backdropFilters(tester);
      expect(filters, hasLength(1), reason: 'one continuous filter');
      final List<double> matrix = _expectedMatrix(saturation, lift);
      final List<double> blurs = <double>[];
      for (final String filter in filters) {
        final RegExpMatch? color = _colorMatrix.firstMatch(filter);
        expect(color, isNotNull, reason: 'blur must be last in $filter');
        final List<double> actual = <double>[
          for (final String value in color!.group(1)!.split(','))
            double.parse(value.trim()),
        ];
        expect(actual, hasLength(matrix.length));
        for (int index = 0; index < matrix.length; index++) {
          expect(actual[index], closeTo(matrix[index], 1e-9), reason: filter);
        }
        final RegExpMatch blur = _blur.firstMatch(filter)!;
        blurs.add(double.parse(blur.group(1)!));
      }
      expect(blurs.toSet(), <double>{bodyBlur});
    });
  });
}
