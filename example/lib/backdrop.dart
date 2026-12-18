import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'demo_style.dart';

// How many times the cards repeat, so the page is long enough to scroll.
const int _cardRepeatCount = 4;

// Room above the first card and below the last for the glass bars.
const EdgeInsets _pagePadding = EdgeInsets.fromLTRB(16, 100, 16, 140);
const double _cardSpacing = 16;

const double _cardCornerRadius = 28;
const double _cardMinimumHeight = 220;
const EdgeInsets _cardPadding = EdgeInsets.all(20);
const double _titleFontSize = 54;
const double _titleLetterSpacing = -1;
const double _titleToSubtitleSpacing = 6;
const double _subtitleFontSize = 16;

const double _stripeWidth = 14;
// The distance between stripes, in stripe widths.
const double _stripeSpacingFactor = 2.5;

const int _circleCount = 14;
const double _circleMinimumRadius = 12;
const double _circleRadiusRange = 40;
const double _circleAlpha = 0.85;
const double _dotMinimumRadius = 6;
const double _dotRadiusRange = 10;

const double _checkerCellSize = 28;

/// A long, loud, scrolling page for the glass to sit on: color fields,
/// stripes, big type and small type, so blur, tint and refraction all have
/// something to show.
class ColorfulScrollingBackdrop extends StatelessWidget {
  /// Creates the backdrop.
  const ColorfulScrollingBackdrop({super.key});

  static const List<_PosterCard> _cards = <_PosterCard>[
    _PosterCard(
      title: 'Citrus',
      subtitle: 'Orange, lime and grapefruit',
      colors: DemoGradients.citrus,
      pattern: _PosterPattern.stripes,
    ),
    _PosterCard(
      title: 'Ocean',
      subtitle: 'Deep blue to teal',
      colors: DemoGradients.ocean,
      pattern: _PosterPattern.circles,
    ),
    _PosterCard(
      title: 'Sunset',
      subtitle: 'Pink, purple, red',
      colors: DemoGradients.sunset,
      pattern: _PosterPattern.checkers,
    ),
    _PosterCard(
      title: 'Forest',
      subtitle: 'Moss and fern',
      colors: DemoGradients.forest,
      pattern: _PosterPattern.stripes,
    ),
    _PosterCard(
      title: 'Neon',
      subtitle: 'Electric night',
      colors: DemoGradients.neon,
      pattern: _PosterPattern.circles,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: DemoGradients.page,
        ),
      ),
      child: ListView.builder(
        padding: _pagePadding,
        itemCount: _cards.length * _cardRepeatCount,
        itemBuilder: (BuildContext context, int index) {
          return Padding(
            padding: const EdgeInsets.only(bottom: _cardSpacing),
            child: _cards[index % _cards.length],
          );
        },
      ),
    );
  }
}

enum _PosterPattern { stripes, circles, checkers }

class _PosterCard extends StatelessWidget {
  const _PosterCard({
    required this.title,
    required this.subtitle,
    required this.colors,
    required this.pattern,
  });

  final String title;
  final String subtitle;
  final List<Color> colors;
  final _PosterPattern pattern;

  @override
  Widget build(BuildContext context) {
    // One focusable element per card: its text is content a screen reader
    // must reach (Apple's audit flags visible text missing from the tree), and
    // a focusable element inside the scroll region is what keeps it keyboard
    // reachable on the web.
    return Semantics(
      container: true,
      focusable: true,
      label: '$title, $subtitle',
      excludeSemantics: true,
      child: _buildCard(),
    );
  }

  Widget _buildCard() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(_cardCornerRadius),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: _cardMinimumHeight),
        child: CustomPaint(
          painter: _PosterPainter(colors: colors, pattern: pattern),
          child: Padding(
            padding: _cardPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.end,
              children: <Widget>[
                Text(
                  title.toUpperCase(),
                  style: const TextStyle(
                    fontSize: _titleFontSize,
                    fontWeight: FontWeight.w900,
                    color: DemoColors.white,
                    height: 1,
                    letterSpacing: _titleLetterSpacing,
                  ),
                ),
                const SizedBox(height: _titleToSubtitleSpacing),
                Text(
                  subtitle,
                  style: const TextStyle(
                    fontSize: _subtitleFontSize,
                    fontWeight: FontWeight.w600,
                    color: DemoColors.posterSubtitle,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PosterPainter extends CustomPainter {
  const _PosterPainter({required this.colors, required this.pattern});

  final List<Color> colors;
  final _PosterPattern pattern;

  @override
  void paint(Canvas canvas, Size size) {
    final Rect bounds = Offset.zero & size;
    canvas.drawRect(
      bounds,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: colors,
        ).createShader(bounds),
    );
    switch (pattern) {
      case _PosterPattern.stripes:
        _paintStripes(canvas, size);
      case _PosterPattern.circles:
        _paintCircles(canvas, size);
      case _PosterPattern.checkers:
        _paintCheckers(canvas, size);
    }
  }

  void _paintStripes(Canvas canvas, Size size) {
    final Paint paint = Paint()
      ..color = DemoColors.posterStripe
      ..strokeWidth = _stripeWidth;
    const double stripeStep = _stripeWidth * _stripeSpacingFactor;
    for (double x = -size.height; x < size.width; x += stripeStep) {
      canvas.drawLine(
        Offset(x, size.height),
        Offset(x + size.height, 0),
        paint,
      );
    }
  }

  void _paintCircles(Canvas canvas, Size size) {
    // Seeded by the card's first color, so each card keeps its own circles.
    final math.Random random = math.Random(colors.first.toARGB32());
    for (int index = 0; index < _circleCount; index++) {
      final Offset center = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      canvas.drawCircle(
        center,
        _circleMinimumRadius + random.nextDouble() * _circleRadiusRange,
        Paint()
          ..color = colors[index % colors.length].withValues(
            alpha: _circleAlpha,
          ),
      );
      canvas.drawCircle(
        center,
        _dotMinimumRadius + random.nextDouble() * _dotRadiusRange,
        Paint()..color = DemoColors.posterDot,
      );
    }
  }

  void _paintCheckers(Canvas canvas, Size size) {
    final Paint paint = Paint()..color = DemoColors.posterChecker;
    for (double y = 0; y < size.height; y += _checkerCellSize) {
      for (double x = 0; x < size.width; x += _checkerCellSize) {
        final bool isDark = ((x + y) / _checkerCellSize).round().isEven;
        if (!isDark) continue;
        canvas.drawRect(
          Rect.fromLTWH(x, y, _checkerCellSize, _checkerCellSize),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_PosterPainter oldDelegate) {
    return oldDelegate.colors != colors || oldDelegate.pattern != pattern;
  }
}
