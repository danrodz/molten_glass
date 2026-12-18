import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import '../color_math.dart';
import '../glass_member_geometry.dart';
import 'glass_imitation_appearance.dart';
import 'glass_merging.dart';

// The rim and edge light are strokes centered on the outline, clipped to the
// inside: twice the width shows the full width inside the glass.
const double _strokeWidthForInsideWidth = 2;

// The edge band is at most a third of the element's shortest side, so small
// elements keep a body.
const double _maximumBandFractionOfShortestSide = 1 / 3;

// The top sheen fades out a little past the middle of the element.
const double _topSheenFadeEnd = 0.55;

// The press highlight: a radial glow reaching a bit past the element's long
// side, keeping about a third of its strength at the edge.
const double _pressHighlightRadiusFraction = 0.6;
const double _pressHighlightEdgeFactor = 0.35;

// The diagonal light along the rim: full at the lit corner, almost gone
// through the middle, rising again toward the shaded corner.
const double _diagonalLightMiddleFactor = 0.12;
const List<double> _diagonalLightStops = <double>[0, 0.35, 0.65, 1];

/// Paints the Flutter imitation of Liquid Glass for a list of elements.
///
/// The glass is built from layers, back to front: a soft shadow, the edge
/// band that bends the backdrop inward (refraction), the blurred and
/// brightened body, then tint, sheen, the soft edge light and the specular
/// rim.
abstract final class GlassImitationPainter {
  /// Paints every element in [members] at [offset]. Elements that merge (see
  /// [buildGlassClusters]) are painted as one piece of glass.
  static void paintLayer({
    required PaintingContext context,
    required Offset offset,
    required List<GlassMemberGeometry> members,
    required double? mergeSpacing,
  }) {
    if (members.isEmpty) return;
    final List<List<int>> clusters = buildGlassClusters(members, mergeSpacing);
    for (final List<int> cluster in clusters) {
      _paintCluster(
        context: context,
        offset: offset,
        members: <GlassMemberGeometry>[
          for (final int index in cluster) members[index],
        ],
        mergeSpacing: mergeSpacing,
      );
    }
  }

  static void _paintCluster({
    required PaintingContext context,
    required Offset offset,
    required List<GlassMemberGeometry> members,
    required double? mergeSpacing,
  }) {
    final _ClusterShape shape = _ClusterShape.of(members, mergeSpacing);
    _paintShadow(
      context.canvas,
      shape.body.shift(offset),
      shape.clusterAppearance,
    );
    _paintRefractionBands(context, offset, shape);
    final Map<GlassImitationAppearance, Path> regionsByStyle = _paintBackdrops(
      context,
      offset,
      shape,
    );
    _paintSurface(
      canvas: context.canvas,
      body: shape.body.shift(offset),
      regionsByStyle: <GlassImitationAppearance, Path>{
        for (final MapEntry<GlassImitationAppearance, Path> entry
            in regionsByStyle.entries)
          entry.key: entry.value.shift(offset),
      },
      tintRegions: <_TintKey, Path>{
        for (final MapEntry<_TintKey?, Path> entry in _unionByKey<_TintKey?>(
          shape.elementRegions,
          (int index) =>
              _TintKey.of(members[index].tint, shape.appearances[index]),
        ).entries)
          if (entry.key != null) entry.key!: entry.value.shift(offset),
      },
      members: members,
      appearances: shape.appearances,
      offset: offset,
      clusterAppearance: shape.clusterAppearance,
    );
  }

  // Each element's edge band refracts the backdrop squeezed toward its
  // center.
  static void _paintRefractionBands(
    PaintingContext context,
    Offset offset,
    _ClusterShape shape,
  ) {
    for (int index = 0; index < shape.outlines.length; index++) {
      final Path band = shape.refractionBands[index];
      context.pushClipPath(true, offset, shape.bodyBounds, band, (
        PaintingContext bandContext,
        Offset bandOffset,
      ) {
        bandContext.pushLayer(
          BackdropFilterLayer(
            filter: _refractionFilter(
              glassRefractionCenter(
                outline: shape.outlines[index],
                bandBounds: band.getBounds(),
                paintOffset: bandOffset,
              ),
              shape.outlines[index],
              shape.appearances[index],
            ),
          ),
          _paintNothing,
          bandOffset,
        );
      });
    }
  }

  // Elements of the same style share one backdrop pass, so a merged piece
  // of one style has no internal seams; only a change of style draws one.
  // Returns the regions by style, for the surface paint.
  static Map<GlassImitationAppearance, Path> _paintBackdrops(
    PaintingContext context,
    Offset offset,
    _ClusterShape shape,
  ) {
    final Map<GlassImitationAppearance, Path> regionsByStyle =
        _unionByKey<GlassImitationAppearance>(
          shape.elementRegions,
          (int index) => shape.appearances[index],
        );
    regionsByStyle.forEach((GlassImitationAppearance appearance, Path region) {
      final Path backdropRegion = Path.combine(
        PathOperation.difference,
        region,
        shape.allBands,
      );
      context.pushClipPath(true, offset, shape.bodyBounds, backdropRegion, (
        PaintingContext bodyContext,
        Offset bodyOffset,
      ) {
        bodyContext.pushLayer(
          BackdropFilterLayer(filter: appearance.backdropFilter),
          _paintNothing,
          bodyOffset,
        );
      });
    });
    return regionsByStyle;
  }

  static Path _clipToVisible(Path outline, GlassMemberGeometry member) {
    final Rect? clip = member.visibleClip;
    if (clip == null) return outline;
    return Path.combine(
      PathOperation.intersect,
      outline,
      Path()..addRect(clip),
    );
  }

  static void _paintNothing(PaintingContext context, Offset offset) {}

  /// Bridges join fully visible neighbors only: a clipped element's neck
  /// would reach past its clip.
  static List<_Bridge> _buildBridges(
    List<GlassMemberGeometry> members,
    List<RRect> outlines,
    double? mergeSpacing,
  ) {
    if (mergeSpacing == null) return const <_Bridge>[];
    final List<_Bridge> bridges = <_Bridge>[];
    for (int first = 0; first < outlines.length; first++) {
      if (members[first].isPartlyClipped) continue;
      for (int second = first + 1; second < outlines.length; second++) {
        if (members[second].isPartlyClipped) continue;
        final Path? bridge = buildMergeBridge(
          outlines[first],
          outlines[second],
          mergeSpacing,
        );
        if (bridge == null) continue;
        bridges.add(_Bridge(path: bridge, ownerIndex: first));
      }
    }
    return bridges;
  }

  static Path _buildBodyPath(List<Path> outlinePaths, List<_Bridge> bridges) {
    Path body = outlinePaths.first;
    for (final Path outline in outlinePaths.skip(1)) {
      body = Path.combine(PathOperation.union, body, outline);
    }
    for (final _Bridge bridge in bridges) {
      body = Path.combine(PathOperation.union, body, bridge.path);
    }
    return body;
  }

  /// One ring per outline, along its edge. Where a neighbor or a bridge sits
  /// close, the ring is cut away, so merged glass reads as one piece instead
  /// of showing each element's rim inside the blob.
  static List<Path> _buildRefractionBands(
    List<GlassMemberGeometry> members,
    List<RRect> outlines,
    List<_Bridge> bridges,
    List<GlassImitationAppearance> appearances,
  ) {
    final List<Path> bands = <Path>[];
    for (int index = 0; index < outlines.length; index++) {
      final RRect outline = outlines[index];
      final double width = math.min(
        appearances[index].refractionBandWidth,
        outline.shortestSide * _maximumBandFractionOfShortestSide,
      );
      Path band = Path.combine(
        PathOperation.difference,
        Path()..addRRect(outline),
        Path()..addRRect(outline.deflate(width)),
      );
      for (int other = 0; other < outlines.length; other++) {
        if (other == index) continue;
        band = Path.combine(
          PathOperation.difference,
          band,
          Path()..addRRect(outlines[other].inflate(width)),
        );
      }
      for (final _Bridge bridge in bridges) {
        band = Path.combine(PathOperation.difference, band, bridge.path);
      }
      bands.add(_clipToVisible(band, members[index]));
    }
    return bands;
  }

  /// Splits the body into one region per element, so each element keeps its
  /// own style and tint inside a merged piece. Outlines are claimed first
  /// (the earlier element owns an overlap); then each bridge adds only the
  /// gap it fills to the first of the two elements it joins.
  static List<Path> _buildElementRegions(
    List<Path> outlinePaths,
    List<_Bridge> bridges,
  ) {
    final List<Path> regions = <Path>[];
    Path claimed = Path();
    for (final Path outline in outlinePaths) {
      final Path region = Path.combine(
        PathOperation.difference,
        outline,
        claimed,
      );
      claimed = Path.combine(PathOperation.union, claimed, region);
      regions.add(region);
    }
    for (final _Bridge bridge in bridges) {
      final Path gap = Path.combine(
        PathOperation.difference,
        bridge.path,
        claimed,
      );
      claimed = Path.combine(PathOperation.union, claimed, gap);
      regions[bridge.ownerIndex] = Path.combine(
        PathOperation.union,
        regions[bridge.ownerIndex],
        gap,
      );
    }
    return regions;
  }

  /// Unions the regions whose elements share a key, in first-seen order.
  static Map<K, Path> _unionByKey<K>(
    List<Path> regions,
    K Function(int index) keyOf,
  ) {
    final Map<K, Path> merged = <K, Path>{};
    for (int index = 0; index < regions.length; index++) {
      final K key = keyOf(index);
      final Path? existing = merged[key];
      if (existing == null) {
        merged[key] = regions[index];
        continue;
      }
      merged[key] = Path.combine(PathOperation.union, existing, regions[index]);
    }
    return merged;
  }

  /// Shrinks the backdrop toward the element's center so the edge band shows
  /// content from just outside the glass, squeezed in, the way a thick lens
  /// bends light at its rim.
  static ui.ImageFilter _refractionFilter(
    Offset center,
    RRect outline,
    GlassImitationAppearance appearance,
  ) {
    final double horizontalScale = appearance.refractionScaleFor(
      outline.width / 2,
    );
    final double verticalScale = appearance.refractionScaleFor(
      outline.height / 2,
    );
    final Float64List scaleAroundCenter = Float64List.fromList(<double>[
      horizontalScale, 0, 0, 0, //
      0, verticalScale, 0, 0, //
      0, 0, 1, 0, //
      center.dx - horizontalScale * center.dx,
      center.dy - verticalScale * center.dy,
      0,
      1, //
    ]);
    return ui.ImageFilter.compose(
      outer: ui.ImageFilter.compose(
        outer: appearance.backdropColorFilter,
        inner: ui.ImageFilter.blur(
          sigmaX: appearance.refractionBlurSigma,
          sigmaY: appearance.refractionBlurSigma,
        ),
      ),
      inner: ui.ImageFilter.matrix(scaleAroundCenter),
    );
  }

  static void _paintShadow(
    Canvas canvas,
    Path body,
    GlassImitationAppearance appearance,
  ) {
    canvas.drawPath(
      body,
      Paint()
        ..color = opaqueBlack.withValues(alpha: appearance.shadowOpacity)
        ..maskFilter = MaskFilter.blur(
          BlurStyle.outer,
          appearance.shadowBlurSigma,
        ),
    );
  }

  static void _paintSurface({
    required Canvas canvas,
    required Path body,
    required Map<GlassImitationAppearance, Path> regionsByStyle,
    required Map<_TintKey, Path> tintRegions,
    required List<GlassMemberGeometry> members,
    required List<GlassImitationAppearance> appearances,
    required Offset offset,
    required GlassImitationAppearance clusterAppearance,
  }) {
    final Rect bounds = body.getBounds();
    canvas.save();
    canvas.clipPath(body);
    _paintFills(canvas, regionsByStyle, tintRegions, bounds);
    _paintPressHighlights(canvas, members, appearances, offset);
    _paintEdgeGlow(canvas, body, bounds, clusterAppearance);
    _paintRim(canvas, body, bounds, clusterAppearance);
    canvas.restore();
  }

  // The milky base, the tints and the top sheen, each per style region.
  static void _paintFills(
    Canvas canvas,
    Map<GlassImitationAppearance, Path> regionsByStyle,
    Map<_TintKey, Path> tintRegions,
    Rect bounds,
  ) {
    regionsByStyle.forEach((GlassImitationAppearance appearance, Path region) {
      canvas.drawPath(region, Paint()..color = appearance.baseFillColor);
    });
    tintRegions.forEach((_TintKey key, Path region) {
      canvas.drawPath(
        region,
        Paint()..color = key.appearance.tintColor(key.tint),
      );
    });
    regionsByStyle.forEach((GlassImitationAppearance appearance, Path region) {
      canvas.drawPath(
        region,
        Paint()
          ..shader = ui.Gradient.linear(
            bounds.topCenter,
            bounds.bottomCenter,
            <Color>[
              opaqueWhite.withValues(alpha: appearance.topSheenOpacity),
              opaqueWhite.withValues(alpha: 0),
            ],
            <double>[0, _topSheenFadeEnd],
          ),
      );
    });
  }

  // A soft light just inside the edge, brighter top-left than bottom-right.
  static void _paintEdgeGlow(
    Canvas canvas,
    Path body,
    Rect bounds,
    GlassImitationAppearance appearance,
  ) {
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = appearance.edgeGlowWidth * _strokeWidthForInsideWidth
        ..maskFilter = MaskFilter.blur(
          BlurStyle.normal,
          appearance.edgeGlowBlurSigma,
        )
        ..shader = _diagonalLight(
          bounds,
          lightOpacity: appearance.edgeGlowOpacity,
          shadeOpacity: appearance.edgeGlowShadeOpacity,
        ),
    );
  }

  // The thin specular rim on the edge.
  static void _paintRim(
    Canvas canvas,
    Path body,
    Rect bounds,
    GlassImitationAppearance appearance,
  ) {
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = appearance.rimWidth * _strokeWidthForInsideWidth
        ..shader = _diagonalLight(
          bounds,
          lightOpacity: appearance.rimLightOpacity,
          shadeOpacity: appearance.rimShadeOpacity,
        ),
    );
  }

  static void _paintPressHighlights(
    Canvas canvas,
    List<GlassMemberGeometry> members,
    List<GlassImitationAppearance> appearances,
    Offset offset,
  ) {
    for (int index = 0; index < members.length; index++) {
      final GlassMemberGeometry member = members[index];
      if (member.pressProgress <= 0) continue;
      final double peakOpacity =
          appearances[index].pressHighlightOpacity * member.pressProgress;
      final RRect outline = member.displayedRoundedRectangle.shift(offset);
      canvas.drawRRect(
        outline,
        Paint()
          ..shader = ui.Gradient.radial(
            outline.center,
            outline.longestSide * _pressHighlightRadiusFraction,
            <Color>[
              opaqueWhite.withValues(alpha: peakOpacity),
              opaqueWhite.withValues(
                alpha: peakOpacity * _pressHighlightEdgeFactor,
              ),
            ],
          ),
      );
    }
  }

  static Shader _diagonalLight(
    Rect bounds, {
    required double lightOpacity,
    required double shadeOpacity,
  }) {
    return ui.Gradient.linear(bounds.topLeft, bounds.bottomRight, <Color>[
      opaqueWhite.withValues(alpha: lightOpacity),
      opaqueWhite.withValues(alpha: lightOpacity * _diagonalLightMiddleFactor),
      opaqueWhite.withValues(alpha: shadeOpacity * _diagonalLightMiddleFactor),
      opaqueWhite.withValues(alpha: shadeOpacity),
    ], _diagonalLightStops);
  }
}

/// A liquid neck between two elements, owned by the first of the two.
class _Bridge {
  const _Bridge({required this.path, required this.ownerIndex});

  final Path path;
  final int ownerIndex;
}

/// Elements whose tint is painted the same way share one tint pass.
@immutable
class _TintKey {
  const _TintKey(this.tint, this.appearance);

  /// The key for an element, or null when it is untinted.
  static _TintKey? of(Color? tint, GlassImitationAppearance appearance) {
    if (tint == null) return null;
    return _TintKey(tint, appearance);
  }

  final Color tint;
  final GlassImitationAppearance appearance;

  @override
  bool operator ==(Object other) {
    return other is _TintKey &&
        other.tint == tint &&
        identical(other.appearance, appearance);
  }

  @override
  int get hashCode => Object.hash(tint, identityHashCode(appearance));
}

/// The point the edge band's backdrop is scaled around (the center of
/// [outline]), in the coordinates the rendering backend reads a backdrop
/// filter's matrix in: [refractionCenterForImpeller] when Impeller renders
/// ([ui.ImageFilter.isShaderFilterSupported] is true exactly then),
/// [refractionCenterForSkia] otherwise. Measured with the example's
/// refraction probe; using the wrong one shows content from tens to hundreds
/// of points away inside the band.
Offset glassRefractionCenter({
  required RRect outline,
  required Rect bandBounds,
  required Offset paintOffset,
}) {
  if (ui.ImageFilter.isShaderFilterSupported) {
    return refractionCenterForImpeller(
      outline: outline,
      bandBounds: bandBounds,
    );
  }
  return refractionCenterForSkia(outline: outline, paintOffset: paintOffset);
}

/// Skia and CanvasKit read a backdrop filter's matrix in the painting
/// coordinates: the center of [outline] plus [paintOffset].
Offset refractionCenterForSkia({
  required RRect outline,
  required Offset paintOffset,
}) {
  return outline.center + paintOffset;
}

/// Impeller reads it in the coordinates of the backdrop's own bounds, which
/// are the bounds of the band's clip ([bandBounds]; a merged neighbor can
/// cut the band short, which moves them).
Offset refractionCenterForImpeller({
  required RRect outline,
  required Rect bandBounds,
}) {
  return outline.center - bandBounds.topLeft;
}

/// The paths of one merged piece of glass, computed once per paint.
class _ClusterShape {
  _ClusterShape._({
    required this.appearances,
    required this.outlines,
    required this.body,
    required this.refractionBands,
    required this.elementRegions,
    required this.allBands,
  }) : bodyBounds = body.getBounds();

  factory _ClusterShape.of(
    List<GlassMemberGeometry> members,
    double? mergeSpacing,
  ) {
    final List<GlassImitationAppearance> appearances =
        <GlassImitationAppearance>[
          for (final GlassMemberGeometry member in members)
            GlassImitationAppearance.forStyle(member.style),
        ];
    final List<RRect> outlines = <RRect>[
      for (final GlassMemberGeometry member in members)
        member.displayedRoundedRectangle,
    ];
    final List<Path> outlinePaths = <Path>[
      for (int index = 0; index < members.length; index++)
        GlassImitationPainter._clipToVisible(
          Path()..addRRect(outlines[index]),
          members[index],
        ),
    ];
    final List<_Bridge> bridges = GlassImitationPainter._buildBridges(
      members,
      outlines,
      mergeSpacing,
    );
    final List<Path> refractionBands =
        GlassImitationPainter._buildRefractionBands(
          members,
          outlines,
          bridges,
          appearances,
        );
    Path allBands = Path();
    for (final Path band in refractionBands) {
      allBands = Path.combine(PathOperation.union, allBands, band);
    }
    return _ClusterShape._(
      appearances: appearances,
      outlines: outlines,
      body: GlassImitationPainter._buildBodyPath(outlinePaths, bridges),
      refractionBands: refractionBands,
      elementRegions: GlassImitationPainter._buildElementRegions(
        outlinePaths,
        bridges,
      ),
      allBands: allBands,
    );
  }

  /// Each element's look, by its style.
  final List<GlassImitationAppearance> appearances;

  /// Each element's outline, as displayed (press growth included).
  final List<RRect> outlines;

  /// The whole piece: outlines and merge bridges.
  final Path body;

  /// Each element's edge band.
  final List<Path> refractionBands;

  /// Each element's share of the body.
  final List<Path> elementRegions;

  /// Every edge band together.
  final Path allBands;

  /// The body's bounds.
  final Rect bodyBounds;

  /// The rim, edge light and shadow of a merged piece follow its first
  /// element; the body (backdrop, fill, tint, sheen) follows each element.
  GlassImitationAppearance get clusterAppearance => appearances.first;
}
