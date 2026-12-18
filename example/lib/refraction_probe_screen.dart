import 'package:flutter/widgets.dart';
import 'package:molten_glass/molten_glass.dart';

/// Where the probe page puts things, in logical pixels. A measurement of the
/// probe's screenshot works from these numbers.
abstract final class RefractionProbeLayout {
  /// Hue at the left edge of the background, in degrees.
  static const double startHue = 0;

  /// Hue at the right edge of the background, in degrees. Below 360 so every
  /// x has its own hue (no wrap back to red).
  static const double endHue = 300;

  /// How far the page starts scrolled, so its glass sits inside a scroll
  /// view's repaint boundary at a non-zero offset.
  static const double scrollOffset = 200;

  /// Where the scroll view starts on screen. Off the screen origin on
  /// purpose: inside a repaint boundary that isn't at the origin, the
  /// painting offset and the global position differ, which is what tells the
  /// candidate coordinate spaces apart.
  static const Offset viewportOrigin = Offset(40, 150);

  /// The height of the scrollable gradient canvas.
  static const double pageHeight = 1600;

  /// The left edge of every row, from the page's left.
  static const double leftMargin = 24;

  /// The lone glass element's top edge.
  static const double loneTop = 420;

  /// The width and height of the lone element.
  static const Size loneSize = Size(150, 64);

  /// A group without merging whose last element sits far from its layer's
  /// origin.
  static const double groupTop = 560;

  /// How many elements the unmerged group contains.
  static const int groupCount = 3;

  /// The side length of each square group element.
  static const double groupElementSize = 64;

  /// The empty distance between elements in the unmerged group.
  static const double groupGap = 60;

  /// A merged pair with one continuous perimeter.
  static const double mergedTop = 700;

  /// How many elements form the merged pair.
  static const int mergedCount = 2;

  /// The layout gap between the merged elements.
  static const double mergedGap = 8;

  /// The merge distance that connects the pair.
  static const double mergedSpacing = 16;
}

const int _gradientStops = 13;

/// Hue encodes horizontal position. Compare cross sections through the
/// perimeter and neck with an unfiltered row in this scrolled viewport.
class RefractionProbeScreen extends StatelessWidget {
  /// Creates the probe page.
  const RefractionProbeScreen({required this.renderMode, super.key});

  /// The renderer the probe's glass uses.
  final GlassRenderMode renderMode;

  @override
  Widget build(final BuildContext context) {
    return Stack(
      children: <Widget>[
        Positioned(
          left: RefractionProbeLayout.viewportOrigin.dx,
          top: RefractionProbeLayout.viewportOrigin.dy,
          right: 0,
          bottom: 0,
          child: _buildScrolledPage(),
        ),
      ],
    );
  }

  Widget _buildScrolledPage() {
    return SingleChildScrollView(
      controller: ScrollController(
        initialScrollOffset: RefractionProbeLayout.scrollOffset,
      ),
      child: SizedBox(
        height: RefractionProbeLayout.pageHeight,
        child: Stack(
          children: <Widget>[
            const Positioned.fill(child: _HueByPositionBackground()),
            Positioned(
              left: RefractionProbeLayout.leftMargin,
              top: RefractionProbeLayout.loneTop,
              width: RefractionProbeLayout.loneSize.width,
              height: RefractionProbeLayout.loneSize.height,
              child: _buildProbeSurface(
                const GlassShape.roundedRectangle(
                  cornerRadius: defaultGlassSurfaceCornerRadius,
                ),
              ),
            ),
            Positioned(
              left: RefractionProbeLayout.leftMargin,
              top: RefractionProbeLayout.groupTop,
              child: GlassGroup(
                renderMode: renderMode,
                spacing: 0,
                gap: RefractionProbeLayout.groupGap,
                children: _buildCircles(RefractionProbeLayout.groupCount),
              ),
            ),
            Positioned(
              left: RefractionProbeLayout.leftMargin,
              top: RefractionProbeLayout.mergedTop,
              child: GlassGroup(
                renderMode: renderMode,
                spacing: RefractionProbeLayout.mergedSpacing,
                gap: RefractionProbeLayout.mergedGap,
                children: _buildCircles(RefractionProbeLayout.mergedCount),
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _buildCircles(final int count) {
    return <Widget>[
      for (int index = 0; index < count; index++)
        _buildProbeSurface(
          const GlassShape.circle(),
          child: const SizedBox.square(
            dimension: RefractionProbeLayout.groupElementSize,
          ),
        ),
    ];
  }

  Widget _buildProbeSurface(
    final GlassShape shape, {
    final Widget child = const SizedBox.expand(),
  }) {
    return GlassSurface(
      renderMode: renderMode,
      adaptiveLegibility: false,
      shape: shape,
      child: child,
    );
  }
}

class _HueByPositionBackground extends StatelessWidget {
  const _HueByPositionBackground();

  @override
  Widget build(final BuildContext context) {
    const double hueRange =
        RefractionProbeLayout.endHue - RefractionProbeLayout.startHue;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: <Color>[
            for (int stop = 0; stop < _gradientStops; stop++)
              HSVColor.fromAHSV(
                1,
                RefractionProbeLayout.startHue +
                    hueRange * stop / (_gradientStops - 1),
                1,
                1,
              ).toColor(),
          ],
        ),
      ),
    );
  }
}
