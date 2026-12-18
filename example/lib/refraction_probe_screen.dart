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

  static const double pageHeight = 1600;

  /// The left edge of every row, from the page's left.
  static const double leftMargin = 24;

  static const double loneTop = 420;
  static const Size loneSize = Size(150, 64);

  /// A group without merging whose last element sits far from its layer's
  /// origin.
  static const double groupTop = 560;
  static const int groupCount = 3;
  static const double groupElementSize = 64;
  static const double groupGap = 60;

  /// A merged pair: the second element's band is cut on its left by the
  /// bridge, so its band's bounds start right of its outline.
  static const double mergedTop = 700;
  static const int mergedCount = 2;
  static const double mergedGap = 8;
  static const double mergedSpacing = 16;
}

const int _gradientStops = 13;

/// A page for checking that the imitation's edge band refracts what is
/// really next to the glass, on whatever backend renders it.
///
/// The background's hue encodes x, so the hue inside an element's left and
/// right edge bands tells which x the band sampled. It holds a lone element,
/// a group and a merged pair, all inside a scroll view that starts
/// scrolled. Its screenshot is measured against [RefractionProbeLayout].
class RefractionProbeScreen extends StatelessWidget {
  /// Creates the probe page.
  const RefractionProbeScreen({required this.renderMode, super.key});

  /// The renderer the probe's glass uses.
  final GlassRenderMode renderMode;

  @override
  Widget build(BuildContext context) {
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

  List<Widget> _buildCircles(int count) {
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
    GlassShape shape, {
    Widget child = const SizedBox.expand(),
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
  Widget build(BuildContext context) {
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
