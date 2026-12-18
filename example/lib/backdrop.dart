import 'dart:math' as math;
import 'package:flutter/widgets.dart';

/// A scrolling coastal map that extends behind every control.
class ColorfulScrollingBackdrop extends StatelessWidget {
  /// Creates the backdrop.
  const ColorfulScrollingBackdrop({this.keepMapScale = false, super.key});

  /// Keep streets square in the short settings preview.
  final bool keepMapScale;

  @override
  Widget build(final BuildContext context) {
    final bool dark =
        MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    return LayoutBuilder(
      builder: (final context, final constraints) {
        return SingleChildScrollView(
          physics: const ClampingScrollPhysics(),
          child: Semantics(
            label: 'Coastal trail from the harbor to the headland',
            image: true,
            focusable: true,
            child: CustomPaint(
              key: const ValueKey<String>('coast'),
              size: Size(
                constraints.maxWidth,
                keepMapScale
                    ? math.max(
                        constraints.maxHeight * 2,
                        constraints.maxWidth * 1688 / 390,
                      )
                    : constraints.maxHeight * 2,
              ),
              painter: Coast(dark),
            ),
          ),
        );
      },
    );
  }
}

/// The same map can be painted into a fixed comparison window.
class Coast extends CustomPainter {
  /// Select the light or dark map.
  const Coast(this.dark);

  /// Whether the sky is dark.
  final bool dark;
  static const double _width = 390;
  static const double _height = 844;
  static const double _block = 38;
  static const Color _foam = Color(0x60FFFFFF);
  static const Color _paper = Color(0xFFFFFAEC);
  static const Color _pin = Color(0xFFFF6544);
  static const Color _deep = Color(0xFF174475);

  @override
  void paint(final Canvas canvas, final Size size) {
    canvas.save();
    canvas.scale(size.width / _width, size.height / (_height * 2));
    const Rect area = Rect.fromLTWH(0, 0, _width, _height * 2);
    final Path shoreline = Path()
      ..moveTo(270, 0)
      ..cubicTo(350, 135, 80, 110, 118, 258)
      ..cubicTo(145, 362, 320, 310, 290, 480)
      ..cubicTo(256, 630, 14, 565, 120, 752)
      ..cubicTo(213, 898, 395, 816, 240, 1080)
      ..cubicTo(131, 1270, 35, 1210, 98, 1420)
      ..cubicTo(149, 1570, 360, 1512, 270, _height * 2);
    final Path land = Path.from(shoreline)
      ..lineTo(0, _height * 2)
      ..lineTo(0, 0)
      ..close();
    final sea = dark
        ? const <Color>[Color(0xff193355), Color(0xff086675)]
        : const <Color>[Color(0xff4fa6dd), Color(0xff70d8cb)];
    canvas.drawRect(
      area,
      Paint()..shader = LinearGradient(colors: sea).createShader(area),
    );
    for (final distance in <double>[
      10,
      24,
      42,
      64,
      90,
      120,
      154,
      192,
      234,
      280,
    ]) {
      canvas.drawPath(
        shoreline.shift(Offset(distance, 0)),
        Paint()
          ..color = _foam
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    }
    canvas.drawPath(
      land,
      Paint()
        ..color = (dark ? const Color(0xff304e47) : const Color(0xfff8dfa8)),
    );
    canvas.save();
    canvas.clipPath(land);
    canvas.rotate(-math.pi / 9);
    final street = Paint()
      ..color = (dark ? const Color(0x306fd7c8) : _paper)
      ..strokeWidth = 4;
    for (double x = -640; x < _width; x += _block) {
      canvas.drawLine(Offset(x, 0), Offset(x, 1800), street);
    }
    for (double y = 0; y < 1800; y += _block * 1.5) {
      canvas.drawLine(Offset(-640, y), Offset(_width, y), street);
    }
    final park = Paint()
      ..color = (dark ? const Color(0xff20745d) : const Color(0xff91cd91));
    for (final center in const <Offset>[
      Offset(76, 57),
      Offset(-76, 228),
      Offset(38, 456),
      Offset(-228, 741),
      Offset(-114, 1026),
      Offset(-456, 1311),
    ]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: center, width: 72, height: 110),
          const Radius.circular(8),
        ),
        park,
      );
    }
    canvas.restore();
    final trail = Path()
      ..moveTo(186, 0)
      ..cubicTo(238, 124, 38, 134, 86, 270)
      ..cubicTo(123, 377, 285, 361, 254, 479)
      ..cubicTo(225, 592, -14, 567, 74, 758)
      ..cubicTo(110, 841, 349, 918, 188, 1050)
      ..cubicTo(10, 1230, 23, 1472, 190, 1688);
    for (final width in <double>[9, 5]) {
      canvas.drawPath(
        trail,
        Paint()
          ..color = (width == 9 ? _paper : _deep)
          ..style = PaintingStyle.stroke
          ..strokeWidth = width,
      );
    }
    for (final point in const <Offset>[
      Offset(86, 270),
      Offset(254, 479),
      Offset(74, 758),
      Offset(188, 1050),
    ]) {
      canvas.drawCircle(point, 13, Paint()..color = _paper);
      canvas.drawCircle(point, 9, Paint()..color = _pin);
    }
    if (dark) canvas.drawRect(area, Paint()..color = const Color(0x66021529));
    canvas.restore();
  }

  @override
  bool shouldRepaint(final Coast oldDelegate) => dark != oldDelegate.dark;
}
