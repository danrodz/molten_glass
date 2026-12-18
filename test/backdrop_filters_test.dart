import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';

// Every
// backdrop the imitation reads, the body and each edge band, goes through the
// same color treatment, applied last: saturation 0.9 and a lift of 10 for
// regular glass, 0.95 and 4 for clear. The numbers are written out on
// purpose. Reads the filters from the layer tree, so a band that builds its
// own treatment, or a body that drops it, is seen even where pixels are too
// thin to tell (calm_glass_test reads only the body's pixels).

// Rec. 709 luminance weights, as the saturation matrix keeps luminance.
const double _redWeight = 0.2126;
const double _greenWeight = 0.7152;
const double _blueWeight = 0.0722;

final RegExp _colorMatrix = RegExp(
  r'ColorFilter\.matrix\(\[([^\]]*)\]\) -> result\)$',
);
final RegExp _blur = RegExp(r'blur\(([\d.]+), ([\d.]+)');

List<double> _expectedMatrix(double saturation, double lift) {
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

List<String> _backdropFilters(WidgetTester tester) {
  final List<String> filters = <String>[];
  void walk(Layer layer) {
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
  const Map<GlassStyle, (double, double, double, double)> expected =
      <GlassStyle, (double, double, double, double)>{
        // saturation, lift, body blur, band blur
        GlassStyle.regular: (0.9, 10, 9, 3),
        GlassStyle.clear: (0.95, 4, 2, 0.8),
      };
  expected.forEach((
    GlassStyle style,
    (double, double, double, double) numbers,
  ) {
    final (double saturation, double lift, double bodyBlur, double bandBlur) =
        numbers;
    testWidgets('${style.name} glass: body and edge band share one color '
        'treatment, applied last', (WidgetTester tester) async {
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
                renderMode: GlassRenderMode.imitation,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      final List<String> filters = _backdropFilters(tester);
      expect(filters, hasLength(2), reason: 'one body, one edge band');
      final List<double> matrix = _expectedMatrix(saturation, lift);
      final List<double> blurs = <double>[];
      for (final String filter in filters) {
        final RegExpMatch? color = _colorMatrix.firstMatch(filter);
        expect(color, isNotNull, reason: 'color treatment last in $filter');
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
      expect(blurs.toSet(), <double>{bodyBlur, bandBlur});
    });
  });
}
