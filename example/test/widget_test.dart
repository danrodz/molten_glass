import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass_example/main.dart';

void main() {
  testWidgets('the demo screen builds with every kind of glass', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const MoltenGlassExampleApp());
    expect(find.byType(GlassButton), findsWidgets);
    expect(find.byType(GlassGroup), findsWidgets);
    expect(find.byType(GlassSurface), findsWidgets);
  });
}
