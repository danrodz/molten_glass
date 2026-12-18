import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/rendering.dart';

import '../color_math.dart';
import '../legibility/legibility_sampler.dart' show labelBackingRadius;
import '../glass_member_geometry.dart';
import '../glass_look.dart';
import 'glass_imitation_appearance.dart';
import 'glass_merging.dart';
import 'kept_shapes.dart';
import 'rim_layer.dart';

// The rim is a stroke centered on the outline, clipped to the
// inside: twice the width shows the full width inside the glass.
const double _strokeWidthForInsideWidth = 2;

// Unions are taken two at a time.
const int _unionPair = 2;

// Enough unions for the bodies of a screen's groups, a few frames back.
const int _unionsKept = 256;

// A grid point a culled mesh hasn't given a vertex yet.
const int _noVertex = -1;

// Past this distance from a colored piece, a point inside a clear one gets
// nothing of its color: inside a piece a color weighs only where it is, the
// shared transition reaches half its width from the edges plus half again
// (12 points), and a lens is gone 9.3 points past both of its pieces.
const double _colorReach = 2 * _blendWidth;

/// Paints the Flutter imitation of Liquid Glass for a list of elements.
///
/// One filtered backdrop per material, then fill, tint, press and rim.
abstract final class GlassImitationPainter {
  /// Draw only requested adjustments around Apple's own material.
  static void paintAppleAdjustments(
    final PaintingContext context,
    final Offset offset,
    final List<GlassMemberGeometry> members,
    final double? spacing, {
    required final bool above,
  }) {
    if (!members.any(
      (final m) => m.look != null && m.look != GlassLook.forStyle(m.style),
    )) {
      return;
    }
    for (final cluster in buildGlassClusters(members, spacing)) {
      final pieces = [for (final index in cluster) members[index]];
      final shape = _ClusterShape.of(pieces, spacing);
      if (!above) _paintShadows(context.canvas, offset, shape);
      for (final entry in shape.regionsByStyle.entries) {
        final a = entry.key;
        final look = a.look;
        final base = GlassLook.forStyle(look.style);
        if (look == base) continue;
        if (!above) {
          final extra = base.copyWith(
            blur: math.sqrt(
              math.max(0, look.blur * look.blur - base.blur * base.blur),
            ),
            saturation: look.saturation / base.saturation,
            brightness: look.brightness - base.brightness,
            gain: look.gain,
            lift: look.lift,
          );
          if (extra.blur == 0 &&
              extra.gain == 1 &&
              extra.lift == 0 &&
              extra.saturation == 1 &&
              extra.brightness == 0) {
            continue;
          }
          context.pushClipPath(true, offset, shape.bodyBounds, entry.value, (
            final parent,
            final origin,
          ) {
            parent.pushLayer(
              BackdropFilterLayer(
                filter: GlassImitationAppearance.fromLook(extra).backdropFilter,
              ),
              _paintNothing,
              origin,
            );
          });
          continue;
        }
        final canvas = context.canvas;
        final body = shape.body.shift(offset);
        canvas.save();
        canvas.clipPath(entry.value.shift(offset));
        if (look.fill != base.fill) {
          canvas.drawPath(body, Paint()..color = look.fill);
        }
        if (look.rimWidth != base.rimWidth ||
            look.rimLight != base.rimLight ||
            look.rimShade != base.rimShade ||
            look.rimMiddle != base.rimMiddle ||
            look.rimFade != base.rimFade) {
          // Apple's glass draws its own reflected rim.
          _paintRim(canvas, body, body.getBounds(), a, true);
        }
        // The native press light travels inside the growing UIKit view.
        canvas.restore();
      }
    }
  }

  /// Draw the shared backing above UIKit and below Flutter content.
  static void paintNativeBackings(
    final Canvas canvas,
    final Offset offset,
    final List<GlassMemberGeometry> members,
    final double spacing,
    final Color Function(int) colorFor,
  ) {
    for (final indices in buildGlassClusters(members, spacing)) {
      final group = [for (final i in indices) members[i]];
      final colors = [for (final member in group) colorFor(member.identifier)];
      if (colors.every((final color) => color.a == 0)) continue;
      // UIKit owns the neck. There is no label between the visible outlines.
      final path = _buildBodyPath([
        for (final member in group)
          _clipToVisible(
            Path()..addRRect(member.displayedRoundedRectangle),
            member,
          ),
      ], const []).shift(offset);
      canvas.save();
      canvas.clipPath(path);
      _paintField(canvas, path, group, offset, colors, backing: true);
      canvas.restore();
    }
  }

  /// Paints every element in [members] at [offset]. Elements that merge (see
  /// [buildGlassClusters]) are painted as one piece of glass.
  static void paintLayer({
    final bool darkRim = false,
    required final PaintingContext context,
    required final Offset offset,
    required final List<GlassMemberGeometry> members,
    required final double? mergeSpacing,
    required final Color Function(int) overlayFor,
  }) {
    if (members.isEmpty) return;
    final List<List<int>> clusters = buildGlassClusters(members, mergeSpacing);
    for (final List<int> cluster in clusters) {
      _paintCluster(
        darkRim: darkRim,
        context: context,
        offset: offset,
        members: <GlassMemberGeometry>[
          for (final int index in cluster) members[index],
        ],
        mergeSpacing: mergeSpacing,
        overlayFor: overlayFor,
      );
    }
  }

  static void _paintCluster({
    required final bool darkRim,
    required final PaintingContext context,
    required final Offset offset,
    required final List<GlassMemberGeometry> members,
    required final double? mergeSpacing,
    required final Color Function(int) overlayFor,
  }) {
    final _ClusterShape shape = _ClusterShape.of(members, mergeSpacing);

    _paintShadows(context.canvas, offset, shape);
    final image = members.singleOrNull?.imageBackdrop;
    var reflectedRim = false;
    if (image == null) {
      final single = members.singleOrNull;
      final settings = single?.appearance.look;
      if (single != null &&
          settings != null &&
          (settings.backdropRim ||
              settings.bend > 0 &&
                  !settings.softBend &&
                  settings.bendWidth > 0)) {
        reflectedRim = true;
        context.addLayer(
          RimLayer(
            single.displayedRoundedRectangle.shift(offset),
            shape.body.shift(offset),
            single.appearance,
            dark: settings.rimBrightness == null
                ? darkRim
                : settings.rimBrightness == ui.Brightness.dark,
          ),
        );
      } else {
        _paintBackdrops(context, offset, shape);
      }
      if (!members.any((final member) => member.isPartlyClipped)) {
        _bend(context, offset, shape);
      }
    } else {
      final canvas = context.canvas;
      canvas.save();
      canvas.clipPath(shape.body.shift(offset));
      image.paint(
        canvas,
        members.single.displayedRoundedRectangle.shift(offset),
      );
      canvas.restore();
    }
    _paintSurface(
      canvas: context.canvas,
      body: shape.body.shift(offset),
      backingBody: shape.backingBody.shift(offset),
      necks: [
        for (final neck in shape.necks)
          (
            path: neck.path.shift(offset),
            first: neck.first,
            second: neck.second,
          ),
      ],
      regionsByStyle: <GlassImitationAppearance, Path>{
        for (final MapEntry<GlassImitationAppearance, Path> entry
            in shape.regionsByStyle.entries)
          entry.key: entry.value.shift(offset),
      },
      members: members,
      appearances: shape.appearances,
      offset: offset,
      clusterAppearance: shape.clusterAppearance,
      overlayFor: mergeSpacing == null ? null : overlayFor,
      reflectedRim: reflectedRim,
      shapeKey: shape.key,
    );
    _paintFrostedJoins(context.canvas, offset, shape, members);
  }

  /// With Reduce Transparency alone two frosted pieces still join, and
  /// Apple's glass fills their neck and notches with its frost, never with
  /// the pieces' own colors: a tinted pair's join would otherwise take the
  /// lens and the mixed backing, a gray between a black piece and a white
  /// one.
  ///
  /// Every frosted join pixel has one owner. All of them go in one layer,
  /// each replacing what is under it there instead of adding to it, so where
  /// two cross outside their pieces the frost lands once; then every visible
  /// piece of the group is erased from the layer, so a join never frosts a
  /// third piece. Where joins of two frost colors cross, the one joined to
  /// the piece written last owns the crossing, as that piece is on top.
  static void _paintFrostedJoins(
    final Canvas canvas,
    final Offset offset,
    final _ClusterShape shape,
    final List<GlassMemberGeometry> members,
  ) {
    final frosted = [
      for (final join in shape.joins)
        if (members[join.first].frost != null &&
            members[join.second].frost != null)
          join,
    ];
    if (frosted.isEmpty) return;
    int later(final _Neck join) => math.max(join.first, join.second);
    int earlier(final _Neck join) => math.min(join.first, join.second);
    frosted.sort((final a, final b) {
      final int byLater = later(a).compareTo(later(b));
      return byLater != 0 ? byLater : earlier(a).compareTo(earlier(b));
    });
    final Rect bounds = frosted
        .map((final join) => join.path.getBounds())
        .reduce((final a, final b) => a.expandToInclude(b))
        .shift(offset);
    canvas.saveLayer(bounds, Paint());
    canvas.save();
    canvas.clipPath(shape.body.shift(offset));
    for (final join in frosted) {
      canvas.drawPath(
        join.path.shift(offset),
        Paint()
          ..blendMode = BlendMode.src
          ..color = Color.lerp(
            members[join.first].frost,
            members[join.second].frost,
            _half,
          )!,
      );
    }
    canvas.restore();
    // One path for every piece, so where two pieces meet their antialiased
    // edges add up and no line of frost survives between them.
    Path outline(final int index) => _clipToVisible(
      Path()..addRRect(members[index].displayedRoundedRectangle),
      members[index],
    ).shift(offset);
    canvas.drawPath(
      _outlinesTogether(members, offset, outline, [
        for (int index = 0; index < members.length; index++) index,
      ]),
      Paint()..blendMode = BlendMode.dstOut,
    );
    canvas.restore();
  }

  static void _paintShadows(
    final Canvas canvas,
    final Offset offset,
    final _ClusterShape shape,
  ) {
    for (final entry in shape.regionsByStyle.entries) {
      final shadow = entry.key.look.shadow;
      if (shadow.color.a == 0) continue;
      final body = shape.body.shift(offset);
      final cast = entry.value.shift(offset + shadow.offset);
      // A recording tile's clip is not a stable exterior silhouette.
      // Cover the full blur support even when the body spans many tiles.
      final extent = cast
          .getBounds()
          .inflate(_blurSupportSigmas * shadow.blurSigma)
          .expandToInclude(body.getBounds());
      canvas.saveLayer(extent, Paint());
      final sigma = shadow.blurSigma;
      if (sigma > 0) {
        canvas.saveLayer(
          extent,
          Paint()
            ..imageFilter = ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        );
      }
      canvas.drawPath(cast, Paint()..color = shadow.color);
      if (sigma > 0) canvas.restore();
      canvas.drawPath(body, Paint()..blendMode = BlendMode.dstOut);
      canvas.restore();
    }
  }

  // Read the current composited body, never an asynchronously captured
  // frame. The mask belongs to the filter saveLayer. Its transparent
  // center reveals the untouched first pass. Only the outer contour
  // contributes, so a material boundary cannot become a second lens.
  static void _bend(
    final PaintingContext context,
    final Offset offset,
    final _ClusterShape shape,
  ) {
    for (final entry in shape.regionsByStyle.entries) {
      final look = entry.key.look;
      if (!look.softBend || look.bend <= 0 || look.bendWidth <= 0) continue;
      final bounds = shape.bodyBounds;
      const halves = 2;
      const maxRatio = .2;
      final width = math.min(look.bendWidth, bounds.shortestSide / halves);
      final amount = math.min(look.bend, width * maxRatio);
      if (amount <= 0) continue;
      context.pushClipPath(true, offset, bounds, entry.value, (
        final context,
        final origin,
      ) {
        final center = bendCenter(
          bounds,
          entry.value.getBounds(),
          origin,
          impeller: ui.ImageFilter.isShaderFilterSupported,
        );
        final scaleX = 1 / (1 - amount * halves / bounds.width);
        final scaleY = 1 / (1 - amount * halves / bounds.height);
        final matrix = Matrix4.diagonal3Values(scaleX, scaleY, 1)
          ..setTranslationRaw(
            center.dx * (1 - scaleX),
            center.dy * (1 - scaleY),
            0,
          );
        context.pushLayer(
          BackdropFilterLayer(
            filter: ui.ImageFilter.matrix(
              matrix.storage,
              filterQuality: FilterQuality.low,
            ),
          ),
          (final context, final offset) {
            final canvas = context.canvas;
            final body = shape.body.shift(offset);
            canvas.saveLayer(
              bounds.shift(offset),
              Paint()..blendMode = BlendMode.dstIn,
            );
            const steps = 16;
            const peak = 4;
            for (var index = steps; index > 0; index--) {
              final depth = (index - _half) / steps;
              final bump = peak * depth * (1 - depth);
              canvas.drawPath(
                body,
                Paint()
                  ..blendMode = BlendMode.src
                  ..style = PaintingStyle.stroke
                  ..strokeWidth = width * halves * index / steps
                  ..color = opaqueWhite.withValues(alpha: bump * bump),
              );
            }
            canvas.restore();
          },
          origin,
        );
      });
    }
  }

  /// Impeller locates a backdrop matrix inside its filter bounds, while
  /// CanvasKit locates it in the painting coordinate system.
  static Offset bendCenter(
    final Rect body,
    final Rect clip,
    final Offset offset, {
    required final bool impeller,
  }) {
    if (impeller) return body.center - clip.topLeft;
    return body.center + offset;
  }

  static void _paintBackdrops(
    final PaintingContext context,
    final Offset offset,
    final _ClusterShape shape,
  ) {
    shape.regionsByStyle.forEach((
      final GlassImitationAppearance appearance,
      final Path region,
    ) {
      if (region.getBounds().isEmpty) return;
      if (appearance.backdropBlurSigma == 0 &&
          appearance.look.gain == 1 &&
          appearance.backdropSaturation == 1 &&
          appearance.backdropBrightnessOffset == 0) {
        return;
      }
      context.pushClipPath(true, offset, shape.bodyBounds, region, (
        final PaintingContext bodyContext,
        final Offset bodyOffset,
      ) {
        bodyContext.pushLayer(
          BackdropFilterLayer(filter: appearance.backdropFilter),
          _paintNothing,
          bodyOffset,
        );
      });
    });
  }

  static Path _clipToVisible(
    final Path outline,
    final GlassMemberGeometry member,
  ) {
    final Rect? clip = member.visibleClip;
    if (clip == null) return outline;
    return Path.combine(
      PathOperation.intersect,
      outline,
      Path()..addRect(clip),
    );
  }

  static void _paintNothing(
    final PaintingContext context,
    final Offset offset,
  ) {}

  /// Bridges join fully visible neighbors only: a clipped element's neck
  /// would reach past its clip.
  static List<_Bridge> _buildBridges(
    final List<GlassMemberGeometry> members,
    final List<RRect> outlines,
    final double? mergeSpacing,
  ) {
    if (mergeSpacing == null) return const <_Bridge>[];
    final List<_Bridge> bridges = <_Bridge>[];
    for (int first = 0; first < outlines.length; first++) {
      if (members[first].isPartlyClipped) continue;
      for (int second = first + 1; second < outlines.length; second++) {
        if (members[second].isPartlyClipped) continue;
        // With Increase Contrast two solid pieces don't join:
        // no neck across a gap, no contact neck and no filled notch. All
        // three, because they are one curve as the pieces slide from apart to
        // overlapping, and keeping any of them would leave a step where it
        // ends.
        if (members[first].apart && members[second].apart) continue;
        // Pieces that overlap have no neck to build: their notches fill
        // instead, so the two read as one outline.
        // With Reduce Transparency alone two frosted pieces join: a neck of
        // their own, filled notches from contact on, and no contact neck between them.
        final bool frosted =
            members[first].frost != null && members[second].frost != null;
        final Path? neck = buildMergeBridge(
          outlines[first],
          outlines[second],
          mergeSpacing,
          frosted: frosted,
        );
        if (neck != null) {
          bridges.add(
            _Bridge(
              path: neck,
              ownerIndex: first,
              partnerIndex: second,
              frosted: frosted,
            ),
          );
          continue;
        }
        final Path? contact = frosted
            ? null
            : buildContactNeck(outlines[first], outlines[second], mergeSpacing);
        if (contact != null) {
          bridges.add(
            _Bridge(
              path: contact,
              ownerIndex: first,
              partnerIndex: second,
              frosted: frosted,
            ),
          );
        }
        final Path? notches = buildOverlapFillet(
          outlines[first],
          outlines[second],
          mergeSpacing,
          frosted: frosted,
        );
        if (notches == null) continue;
        bridges.add(
          _Bridge(
            path: notches,
            ownerIndex: first,
            partnerIndex: second,
            fillsNotches: true,
            frosted: frosted,
          ),
        );
      }
    }
    return bridges;
  }

  static Path _buildBodyPath(
    final List<Path> outlinePaths,
    final List<_Bridge> bridges, {
    final List<Object>? partKeys,
  }) {
    // Neighbors first, in pairs, then the pairs: each union is between two
    // small shapes instead of one piece onto the whole body built so far,
    // which would make the work grow with every piece. Ordered by where each part
    // starts, so a piece meets its own necks and notches first.
    final List<Path> parts = <Path>[
      ...outlinePaths,
      for (final _Bridge bridge in bridges) bridge.path,
    ];
    final List<double> lefts = <double>[
      for (final Path part in parts) part.getBounds().left,
    ];
    final List<int> order = <int>[for (int i = 0; i < parts.length; i++) i]
      ..sort((final a, final b) {
        final int byLeft = lefts[a].compareTo(lefts[b]);
        return byLeft != 0 ? byLeft : a.compareTo(b);
      });
    List<Path> level = <Path>[for (final int i in order) parts[i]];
    // What each part is made of, when the caller says: a union of the same
    // two is the union it was, so a piece dragged across the others only
    // rebuilds the unions it's part of.
    List<Object?> keys = <Object?>[for (final int i in order) partKeys?[i]];
    while (level.length > 1) {
      final List<Path> next = <Path>[];
      final List<Object?> nextKeys = <Object?>[];
      for (int i = 0; i < level.length; i += _unionPair) {
        if (i + 1 >= level.length) {
          next.add(level[i]);
          nextKeys.add(keys[i]);
          continue;
        }
        final Object? left = keys[i];
        final Object? right = keys[i + 1];
        final (Object, Object)? key = left == null || right == null
            ? null
            : (left, right);
        Path? joined = key == null ? null : _keptUnions.remove(key);
        joined ??= Path.combine(PathOperation.union, level[i], level[i + 1]);
        if (key != null) {
          _keptUnions[key] = joined;
          if (_keptUnions.length > _unionsKept) {
            _keptUnions.remove(_keptUnions.keys.first);
          }
        }
        next.add(joined);
        nextKeys.add(key);
      }
      level = next;
      keys = nextKeys;
    }
    return level.single;
  }

  // The last unions of the body, by what their two sides are made of.
  static final LinkedHashMap<(Object, Object), Path> _keptUnions =
      LinkedHashMap<(Object, Object), Path>();

  static List<Path> _buildElementRegions(
    final List<Path> outlinePaths,
    final List<_Bridge> bridges,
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
      final Path owner = regions[bridge.ownerIndex];
      // The neck minus the other pieces only: it still reaches into its
      // owner, so the union shares no edge with the owner's own arc. Cut to
      // that arc, the union of two paths with one coincident edge can come
      // back without the neck, which then has no glass.
      // Only the pieces that reach the neck can take anything from it.
      final Rect neckBounds = bridge.path.getBounds();
      Path others = Path();
      for (int index = 0; index < regions.length; index++) {
        if (index == bridge.ownerIndex) continue;
        if (!regions[index].getBounds().overlaps(neckBounds)) continue;
        others = Path.combine(PathOperation.union, others, regions[index]);
      }
      // Path operations on near tangent shapes can also come back as
      // something else entirely, so each result is checked against what it
      // can be: the owner, grown by at most the neck. The cut to the arc stays
      // as the second try, and the owner without its neck as the last.
      final List<Path Function()> attempts = <Path Function()>[
        () => Path.combine(
          PathOperation.union,
          owner,
          Path.combine(PathOperation.difference, bridge.path, others),
        ),
        () => Path.combine(
          PathOperation.union,
          owner,
          Path.combine(PathOperation.difference, bridge.path, claimed),
        ),
      ];
      for (final Path Function() attempt in attempts) {
        final Path grown = attempt();
        if (_growsByAtMost(owner, grown, bridge.path)) {
          regions[bridge.ownerIndex] = grown;
          break;
        }
      }
      claimed = Path.combine(PathOperation.union, claimed, bridge.path);
    }
    return regions;
  }

  /// Whether [grown] still covers [owner]'s bounds and reaches no further
  /// than [owner] and [piece] together, give or take [_pathResultSlack].
  static bool _growsByAtMost(
    final Path owner,
    final Path grown,
    final Path piece,
  ) {
    final Rect ownerBounds = owner.getBounds();
    final Rect grownBounds = grown.getBounds();
    final Rect reach = ownerBounds
        .expandToInclude(piece.getBounds())
        .inflate(_pathResultSlack);
    final Rect least = ownerBounds.deflate(_pathResultSlack);
    return _encloses(reach, grownBounds) && _encloses(grownBounds, least);
  }

  /// [outer] holds [inner], edges included.
  static bool _encloses(final Rect outer, final Rect inner) =>
      inner.left >= outer.left &&
      inner.top >= outer.top &&
      inner.right <= outer.right &&
      inner.bottom <= outer.bottom;

  /// Joins the regions whose elements share a key, in first-seen order.
  ///
  /// The regions don't overlap, so their contours are put in one path under
  /// the even-odd rule and nothing is computed: a path union here can come
  /// back as another shape, and whole pieces lose their glass.
  static Map<K, Path> _unionByKey<K>(
    final List<Path> regions,
    final K Function(int index) keyOf,
  ) {
    final Map<K, Path> merged = <K, Path>{};
    for (int index = 0; index < regions.length; index++) {
      (merged[keyOf(index)] ??= Path()..fillType = PathFillType.evenOdd)
          .addPath(regions[index], Offset.zero);
    }
    return merged;
  }

  static void _paintSurface({
    required final Canvas canvas,
    required final Path body,
    required final Path backingBody,
    required final List<_Neck> necks,
    required final Map<GlassImitationAppearance, Path> regionsByStyle,
    required final List<GlassMemberGeometry> members,
    required final List<GlassImitationAppearance> appearances,
    required final Offset offset,
    required final GlassImitationAppearance clusterAppearance,
    required final Color Function(int)? overlayFor,
    required final bool reflectedRim,
    required final MovedShapeKey shapeKey,
  }) {
    final Rect bounds = body.getBounds();
    canvas.save();
    canvas.clipPath(body);
    _paintFills(canvas, regionsByStyle);
    _paintTint(canvas, body, members, appearances, offset, shapeKey);
    _paintPressHighlights(canvas, members, appearances, offset);
    // One rim goes around the whole piece when every material draws the same
    // rim, whatever presets they came from.
    if (regionsByStyle.keys.every(
      (final a) => _sameRim(a, clusterAppearance),
    )) {
      _paintRim(canvas, body, bounds, clusterAppearance, reflectedRim);
    } else {
      for (final entry in regionsByStyle.entries) {
        canvas.save();
        canvas.clipPath(entry.value);
        _paintRim(canvas, body, bounds, entry.key, reflectedRim);
        canvas.restore();
      }
    }
    if (overlayFor != null) {
      _paintField(
        canvas,
        backingBody,
        members,
        offset,
        <Color>[
          for (final GlassMemberGeometry member in members)
            overlayFor(member.identifier),
        ],
        backing: true,
        necks: necks,
      );
    }
    canvas.restore();
  }

  // Different materials retain their own filter and milky base.
  static void _paintFills(
    final Canvas canvas,
    final Map<GlassImitationAppearance, Path> regionsByStyle,
  ) {
    regionsByStyle.forEach((
      final GlassImitationAppearance appearance,
      final Path region,
    ) {
      canvas.drawPath(region, Paint()..color = appearance.baseFillColor);
    });
  }

  static bool _sameRim(
    final GlassImitationAppearance a,
    final GlassImitationAppearance b,
  ) =>
      a.rimWidth == b.rimWidth &&
      a.rimLightOpacity == b.rimLightOpacity &&
      a.rimShadeOpacity == b.rimShadeOpacity &&
      a.look.rimMiddle == b.look.rimMiddle &&
      a.look.rimFade == b.look.rimFade &&
      a.look.backdropRim == b.look.backdropRim;

  // A reflected rim is drawn by the rim layer of a single piece. A joined
  // piece has none, so its outline, neck included, gets the drawn rim.
  static void _paintRim(
    final Canvas canvas,
    final Path body,
    final Rect bounds,
    final GlassImitationAppearance appearance,
    final bool reflectedRim,
  ) {
    if (appearance.rimWidth == 0) return;
    if (appearance.look.backdropRim && reflectedRim) return;
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = appearance.rimWidth * _strokeWidthForInsideWidth
        ..shader = _diagonalLight(
          bounds,
          lightOpacity: appearance.rimLightOpacity,
          shadeOpacity: appearance.rimShadeOpacity,
          middle: appearance.look.rimMiddle,
          fade: appearance.look.rimFade,
        ),
    );
  }

  static void _paintPressHighlights(
    final Canvas canvas,
    final List<GlassMemberGeometry> members,
    final List<GlassImitationAppearance> appearances,
    final Offset offset,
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
            outline.longestSide * appearances[index].look.glowRadius,
            <Color>[
              opaqueWhite.withValues(alpha: peakOpacity),
              opaqueWhite.withValues(
                alpha: peakOpacity * appearances[index].look.glowEdge,
              ),
            ],
          ),
      );
    }
  }

  static Shader _diagonalLight(
    final Rect bounds, {
    required final double lightOpacity,
    required final double shadeOpacity,
    required final double middle,
    required final double fade,
  }) {
    return ui.Gradient.linear(
      bounds.topLeft,
      bounds.bottomRight,
      <Color>[
        opaqueWhite.withValues(alpha: lightOpacity),
        opaqueWhite.withValues(alpha: lightOpacity * middle),
        opaqueWhite.withValues(alpha: shadeOpacity * middle),
        opaqueWhite.withValues(alpha: shadeOpacity),
      ],
      [0, fade, 1 - fade, 1],
    );
  }
}

/// A liquid neck between two elements, owned by the first of the two.
typedef _Neck = ({Path path, int first, int second});

/// A neck's piece index for a closed hole, which belongs to every piece around
/// it rather than to a pair.
const int _everyPiece = -1;

class _Bridge {
  const _Bridge({
    required this.path,
    required this.ownerIndex,
    required this.partnerIndex,
    this.fillsNotches = false,
    this.frosted = false,
  });

  final Path path;
  final int ownerIndex;

  /// The other piece it joins.
  final int partnerIndex;

  /// The rounded notches of two overlapping pieces, not a neck.
  final bool fillsNotches;

  /// Built for two frosted pieces (Reduce Transparency alone), whose neck and
  /// notches have Apple's frosted shape. The same two outlines make another
  /// path in the normal look, so what keeps a union keys it too.
  final bool frosted;
}

// A single field covers the union. A transparent contributor still owns
// its share of the transition, but contributes no RGB energy.
const double _blendWidth = 12;
const double _half = 0.5;

/// Points sampled along a contour to tell which way it runs, by the sign of
/// its area, and the outline from the holes, by its size.
const int _holeAreaSamples = 64;

/// Closes the small holes that joined pieces leave between them. The rule
/// is this renderer's own. A
/// hole narrower than half the spacing is gone; from half to the whole
/// spacing it shrinks less and less, so a piece that slides never makes a
/// hole pop open or shut. Holes as wide as the spacing or wider stay. An
/// opening left on purpose closes the same way. The outline is
/// rebuilt from its own contours, with no path operation that could fail;
/// what each hole gave up comes back as a fill.
({Path body, List<Path> fills}) _closeSmallHoles(
  final Path body,
  final double spacing,
) {
  final unchanged = (body: body, fills: const <Path>[]);
  if (spacing <= 0) return unchanged;
  final contours = <({Path path, Rect bounds, double area})>[
    for (final metric in body.computeMetrics())
      if (metric.extractPath(0, metric.length) case final path)
        (path: path, bounds: path.getBounds(), area: _signedArea(metric)),
  ];
  // One contour is one outline with nothing inside it.
  if (contours.length <= 1) return unchanged;
  final outline = contours.reduce(
    (final a, final b) => a.area.abs() >= b.area.abs() ? a : b,
  );
  final fills = <Path>[];
  final closed = Path()..fillType = body.fillType;
  for (final contour in contours) {
    // Inside the outline, a contour cuts a hole under the even-odd rule
    // whatever its direction, and under the nonzero rule when it runs the
    // other way.
    final isHole =
        !identical(contour, outline) &&
        (body.fillType == PathFillType.evenOdd ||
            contour.area.sign != outline.area.sign) &&
        GlassImitationPainter._encloses(outline.bounds, contour.bounds);
    if (!isHole) {
      closed.addPath(contour.path, Offset.zero);
      continue;
    }
    final Rect hole = contour.bounds;
    final double narrower = math.min(hole.width, hole.height);
    if (narrower >= spacing) {
      closed.addPath(contour.path, Offset.zero);
      continue;
    }
    final fill = Path()
      ..fillType = PathFillType.evenOdd
      ..addPath(contour.path, Offset.zero);
    fills.add(fill);
    final double closing = narrower <= spacing * _half
        ? narrower
        : narrower * (spacing - narrower) / (spacing * _half);
    final double width = hole.width - closing;
    final double height = hole.height - closing;
    if (width <= 0 || height <= 0) continue;
    final double scaleX = width / hole.width;
    final double scaleY = height / hole.height;
    final Matrix4 toward = Matrix4.diagonal3Values(scaleX, scaleY, 1)
      ..setTranslationRaw(
        hole.center.dx * (1 - scaleX),
        hole.center.dy * (1 - scaleY),
        0,
      );
    final Path rest = contour.path.transform(toward.storage);
    closed.addPath(rest, Offset.zero);
    fill.addPath(rest, Offset.zero);
  }
  return fills.isEmpty ? unchanged : (body: closed, fills: fills);
}

/// The union of [paths], empty when there are none.
Path _union(final List<Path> paths) => paths.fold(
  Path(),
  (final union, final path) => Path.combine(PathOperation.union, union, path),
);

/// The indices of the two members whose outlines come closest to [point].
(int, int)? _nearestTwo(
  final List<GlassMemberGeometry> members,
  final Offset point,
) {
  if (members.length <= 1) return null;
  double distanceTo(final int index) {
    final Rect box = members[index].displayedRoundedRectangle.outerRect;
    final double dx = math.max(
      0,
      math.max(box.left - point.dx, point.dx - box.right),
    );
    final double dy = math.max(
      0,
      math.max(box.top - point.dy, point.dy - box.bottom),
    );
    return math.sqrt(dx * dx + dy * dy);
  }

  final indices = [for (int i = 0; i < members.length; i++) i]
    ..sort((final a, final b) => distanceTo(a).compareTo(distanceTo(b)));
  return (indices.first, indices[1]);
}

/// Twice the signed area of a contour, from points along it.
double _signedArea(final ui.PathMetric metric) {
  double sum = 0;
  Offset? previous;
  Offset? first;
  for (int step = 0; step <= _holeAreaSamples; step++) {
    final tangent = metric.getTangentForOffset(
      metric.length * step / _holeAreaSamples,
    );
    if (tangent == null) continue;
    final point = tangent.position;
    first ??= point;
    if (previous != null) {
      sum += previous.dx * point.dy - point.dx * previous.dy;
    }
    previous = point;
  }
  if (previous != null && first != null) {
    sum += previous.dx * first.dy - first.dx * previous.dy;
  }
  return sum;
}

/// How far a path operation's bounds may stray from the shapes it combined
/// before the result is taken for a failed operation, in logical points.
const double _pathResultSlack = _half;
const int _smoothSlope = 2;
const int _cubicFactor = 3;
const double _gridPitch = 2;

// A blur reaches about three sigmas past what it blurs.
const double _blurSupportSigmas = 3;
const double _finestGridPitch = .5;
const double _smallAreaCells = 40;
const int _gridLimit = 220;
const Color _transparent = Color(0x00000000);

double _smooth(final double fraction) {
  final double t = fraction.clamp(0, 1);
  return t * t * (_cubicFactor - _smoothSlope * t);
}

Color _mixture(final List<Color> colors, final List<double> weights) {
  double alpha = 0, red = 0, green = 0, blue = 0, sum = 0;
  for (int i = 0; i < colors.length; i++) {
    final Color color = colors[i];
    final double contribution = weights[i] * color.a;
    alpha += contribution;
    sum += weights[i];
    red += color.r * contribution;
    green += color.g * contribution;
    blue += color.b * contribution;
  }
  if (alpha == 0) return _transparent;
  return Color.from(
    alpha: alpha / sum,
    red: red / alpha,
    green: green / alpha,
    blue: blue / alpha,
  );
}

// Negative inside. The radius is uniform on all supported shapes.
class _Outline {
  _Outline(final RRect shape, this.clip, {this.small = false})
    : center = shape.center,
      radius = shape.tlRadiusX,
      innerWidth = shape.width * _half - shape.tlRadiusX,
      innerHeight = shape.height * _half - shape.tlRadiusX;

  final Rect? clip;

  /// Much smaller than the biggest piece beside it, a badge on a tab: it
  /// keeps its color inside its own outline.
  final bool small;
  final Offset center;
  final double radius;
  final double innerWidth;
  final double innerHeight;

  double distance(final Offset point) {
    final double x = (point.dx - center.dx).abs() - innerWidth;
    final double y = (point.dy - center.dy).abs() - innerHeight;
    final double edge =
        (x > 0 && y > 0 ? math.sqrt(x * x + y * y) : math.max(x, y)) - radius;
    final Rect? visible = clip;
    if (visible == null) return edge;
    final double horizontal = math.max(
      visible.left - point.dx,
      point.dx - visible.right,
    );
    final double vertical = math.max(
      visible.top - point.dy,
      point.dy - visible.bottom,
    );
    return math.max(edge, math.max(horizontal, vertical));
  }
}

// Below this a point's two nearest edges face the same way.
const double _sameWayCosine = .5;
const double _gradientStep = .5;

Offset _outward(final _Outline outline, final Offset point) {
  const dx = Offset(_gradientStep, 0);
  const dy = Offset(0, _gradientStep);
  final gradient = Offset(
    outline.distance(point + dx) - outline.distance(point - dx),
    outline.distance(point + dy) - outline.distance(point - dy),
  );
  final length = gradient.distance;
  return length == 0 ? Offset.zero : gradient / length;
}

/// 1 where the two nearest edges face each other, 0 where they run the
/// same way, eased in between.
double _facing(
  final Offset point,
  final List<_Outline> outlines,
  final List<double> distances,
  final double nearest,
  final double second,
) {
  final first = distances.indexOf(nearest);
  var other = -1;
  for (int i = 0; i < distances.length; i++) {
    if (i != first && distances[i] == second) other = i;
  }
  if (other < 0) return 1;
  final a = _outward(outlines[first], point);
  final b = _outward(outlines[other], point);
  final cosine = a.dx * b.dx + a.dy * b.dy;
  return _smooth((_sameWayCosine - cosine) * _half / _sameWayCosine);
}

// A small piece's color doesn't soften into the big one around it.
bool _besideSmall(
  final List<_Outline> outlines,
  final List<double> distances,
  final double nearest,
  final double second,
) {
  final first = distances.indexOf(nearest);
  for (int i = 0; i < distances.length; i++) {
    if ((i == first || distances[i] == second) && outlines[i].small) {
      return true;
    }
  }
  return false;
}

Color _depthColor(
  final Offset point,
  final List<_Outline> outlines,
  final List<Color> colors, [
  final List<_Stack> stacks = const <_Stack>[],
  final _LensEdge lensEdge = _LensEdge.blended,
]) {
  final distances = [for (final outline in outlines) outline.distance(point)];
  final double nearest = distances.reduce(math.min);
  // Exact depth becomes a step when both depths vanish at tangency.
  // Near two boundaries only, ease into a narrow shared transition.
  const double reach = _blendWidth * _half;
  double second = double.infinity;
  bool skipped = false;
  for (final d in distances) {
    if (!skipped && d == nearest) {
      skipped = true;
      continue;
    }
    second = math.min(second, d);
  }
  final double proximity = math.max(nearest.abs(), second.abs());
  // Far from any shared strip there is no color mixing to perform.
  // Deep inside one piece and far from the others there is nothing to
  // mix and no lens to reach.
  if (nearest <= 0 &&
      second >= 0 &&
      proximity >= _blendWidth &&
      (stacks.isEmpty || second >= _lensHold + _lensFade)) {
    final color = colors[distances.indexOf(nearest)];
    return color.a == 0 ? _transparent : color;
  }
  final weights = <double>[];
  final bool beside = outlines.any((final outline) => !outline.small);
  for (int i = 0; i < distances.length; i++) {
    final distance = distances[i];
    if (nearest < 0) {
      weights.add(math.max(0, -distance));
    } else if (nearest == 0) {
      weights.add(distance == 0 ? 1 : 0);
    } else if (outlines[i].small && beside) {
      // Outside every outline, in a neck or a notch: not a small piece's.
      weights.add(0);
    } else {
      weights.add(nearest / distance);
    }
  }
  if (weights.every((final weight) => weight == 0)) {
    weights[distances.indexOf(nearest)] = 1;
  }
  if (proximity < _blendWidth) {
    // The shared transition belongs where one piece runs under the other,
    // across edges that face each other. Along an outline the two pieces
    // share, both edges face the same way: there each keeps its own clean
    // edge, or a dark piece's color shades the light one beside it.
    final double blend =
        _smooth((_blendWidth - proximity) / reach) *
        _facing(point, outlines, distances, nearest, second) *
        (1 - _stackShare(stacks, distances, nearest, second)) *
        (_besideSmall(outlines, distances, nearest, second) ? 0 : 1);
    final double sum = weights.reduce((final a, final b) => a + b);
    final soft = [
      for (final d in distances)
        _smooth(_half + ((nearest + second) * _half - d) / _blendWidth),
    ];
    final double total = soft.reduce((final a, final b) => a + b);
    for (int i = 0; i < weights.length; i++) {
      weights[i] = weights[i] / sum * (1 - blend) + soft[i] / total * blend;
    }
  }
  final base = _mixture(colors, weights);
  if (lensEdge == _LensEdge.outside) return base;
  return _throughLens(base, stacks, distances, lensEdge, outlines);
}

// Two tinted pieces that overlap are stacked, the way two real pieces of
// colored glass are. The later one is on top in its
// own color. Where they overlap the light went through both, so the top's
// hue comes out deeper, by how dark the one under it is. Nothing
// deepens over a clear piece, and a pale piece barely darkens a dark one.
const double _lensValueLoss = 0.725;
const int _lensSaturationPower = 8;
const int _lensDarknessPower = 2;

// The lens holds its color 1.3 points past the overlap and fades into the
// top piece's own color by 9.3. It ends at the top piece's own edge, a
// point wide, so the dark of a dark piece on top never reaches past it.
const double _lensHold = 1.3;
const double _lensFade = 8;
// How far past both of its pieces a lens still shows.
const double _lensReach = _lensHold + _lensFade;
const double _lensEdgeWidth = 1;
const double _lensNotchFade = 2;

// Under this much saturation a color has no hue to deepen: white over a
// dark piece stays white, not red.
const double _lensChromaFloor = .15;

// The lens grows from nothing as two pieces start to overlap, and the soft
// join they had while apart goes away at the same pace, so a drag never
// steps. This is depth inside both.
const double _lensGrowth = 3;

typedef _Stack = ({int bottom, int top, double share, Color lens});

/// How a field treats the top piece's own edge: in the vertex colors, or
/// left to a path clip (inside it the lens, outside it none).
enum _LensEdge { blended, clipped, outside }

/// The color where [top] lies over [bottom], each as painted, from the
/// declared tints [topTint] and [bottomTint].
@visibleForTesting
Color stackedTintColor({
  required final Color top,
  required final Color bottom,
  required final Color topTint,
  required final Color bottomTint,
}) {
  if (bottom.a == 0) return top;
  // A clear piece on top shows what's under it.
  if (top.a == 0) return bottom;
  final double darkness =
      math
          .pow(
            1 - bottomTint.withValues(alpha: 1).computeLuminance(),
            _lensDarknessPower,
          )
          .toDouble() *
      bottomTint.a;
  final HSVColor hsv = HSVColor.fromColor(top.withValues(alpha: 1));
  final double saturation =
      1 -
      (1 - hsv.saturation) *
          (1 - darkness * _smooth(hsv.saturation / _lensChromaFloor));
  final double value =
      hsv.value *
      (1 -
          _lensValueLoss *
              darkness *
              math.pow(hsv.saturation, _lensSaturationPower));
  return hsv
      .withSaturation(saturation.clamp(0, 1))
      .withValue(value.clamp(0, 1))
      .toColor()
      .withValues(alpha: top.a + (1 - top.a) * bottom.a * darkness);
}

List<_Stack> _stacks(
  final List<GlassMemberGeometry> members,
  final List<Color> colors,
  final List<_Nesting> nested,
) {
  final stacks = <_Stack>[];
  for (int top = 1; top < members.length; top++) {
    for (int bottom = 0; bottom < top; bottom++) {
      if (colors[bottom].a == 0 && colors[top].a == 0) continue;
      final first = members[bottom].displayedRoundedRectangle;
      final second = members[top].displayedRoundedRectangle;
      if (!first.outerRect.overlaps(second.outerRect)) continue;
      final depth = deepestCommonPoint(first, second).depth;
      if (depth <= 0) continue;
      // A piece really inside another already hands over its color there.
      double inside = 0;
      for (final pair in nested) {
        if (pair.first == bottom && pair.last == top) inside = pair.share;
      }
      final share = _smooth(depth / _lensGrowth) * (1 - inside);
      if (share == 0) continue;
      stacks.add((
        bottom: bottom,
        top: top,
        share: share,
        lens: stackedTintColor(
          top: colors[top],
          bottom: colors[bottom],
          topTint: members[top].tint ?? _transparent,
          bottomTint: members[bottom].tint ?? _transparent,
        ),
      ));
    }
  }
  return stacks;
}

double _stackShare(
  final List<_Stack> stacks,
  final List<double> distances,
  final double nearest,
  final double second,
) {
  if (stacks.isEmpty) return 0;
  final first = distances.indexOf(nearest);
  for (final stack in stacks) {
    final pair = [stack.bottom, stack.top];
    if (!pair.contains(first)) continue;
    final other = stack.bottom == first ? stack.top : stack.bottom;
    if (distances[other] == second) return stack.share;
  }
  return 0;
}

Color _throughLens(
  final Color base,
  final List<_Stack> stacks,
  final List<double> distances,
  final _LensEdge lensEdge,
  final List<_Outline> outlines,
) {
  _Stack? strongest;
  double weight = 0;
  for (final stack in stacks) {
    final double past = math.max(distances[stack.bottom], distances[stack.top]);
    double candidate =
        stack.share * (1 - _smooth((past - _lensHold) / _lensFade));
    if (lensEdge == _LensEdge.blended) {
      candidate *= _smooth(_half - distances[stack.top] / _lensEdgeWidth);
    }
    // In a filled notch, outside both, the lens is gone by the bottom
    // piece's edge, which has none beside it: no line along that edge.
    if (distances[stack.bottom] > 0 && distances[stack.top] > 0) {
      if (outlines[stack.top].small) continue;
      candidate *= _smooth(distances[stack.bottom] / _lensNotchFade);
    }
    // The later pair is on top of an earlier one at the same strength.
    if (candidate >= weight && candidate > 0) {
      strongest = stack;
      weight = candidate;
    }
  }
  if (strongest == null) return base;
  return _mixture([base, strongest.lens], [1 - weight, weight]);
}

// A group that only moved paints the tint it had, moved: under colors that
// stack, the field is a mesh over the whole piece and several path
// operations, and every frame of a scroll would build it again.
const int _tintsKept = 16;
final KeptShapes<ui.Picture> _keptTints = KeptShapes<ui.Picture>(
  _tintsKept,
  forget: (final ui.Picture picture) => picture.dispose(),
);

void _paintTint(
  final Canvas canvas,
  final Path body,
  final List<GlassMemberGeometry> members,
  final List<GlassImitationAppearance> appearances,
  final Offset offset,
  final MovedShapeKey shapeKey,
) {
  final List<Color> colors = <Color>[
    for (int i = 0; i < members.length; i++)
      appearances[i].tintColor(members[i].tint ?? _transparent),
  ];
  void paint(final Canvas onto) => _paintField(
    onto,
    body,
    members,
    offset,
    colors,
    stacks: _stacks(members, colors, _nesting(members)),
  );
  // One color all over is one fill, cheaper than anything kept.
  if (colors.every((final color) => color == colors.first)) {
    paint(canvas);
    return;
  }
  final Offset origin =
      members.first.displayedRoundedRectangle.outerRect.topLeft + offset;
  final key = MovedShapeKey(
    origin: Offset.zero,
    rectangles: const <RRect>[],
    others: <Object?>[
      shapeKey,
      ...colors,
      for (final member in members) member.tint,
    ],
  );
  final kept = _keptTints.find(key);
  if (kept != null) {
    canvas.save();
    canvas.translate(origin.dx - kept.$2.dx, origin.dy - kept.$2.dy);
    canvas.drawPicture(kept.$1);
    canvas.restore();
    return;
  }
  final recorder = ui.PictureRecorder();
  paint(Canvas(recorder));
  final ui.Picture picture = recorder.endRecording();
  canvas.drawPicture(picture);
  _keptTints.keep(key, picture, origin);
}

// The flat center covers the ink and its entire sampling ring. Fade into
// the common material outside it. Resolve competing margins by proximity,
// with the last painted member winning under coincident letters.
Color _backingAt(
  final Offset point,
  final List<GlassMemberGeometry> members,
  final List<Color> colors,
  final Color shared,
) {
  const double feather = 28;
  final distances = List<double>.filled(members.length, double.infinity);
  int owner = -1;
  double nearest = double.infinity;
  for (int i = 0; i < members.length; i++) {
    if (members[i].evenOpeningBacking) continue;
    for (final rect in members[i].labelBounds) {
      final double x = math.max(
        0,
        math.max(rect.left - point.dx, point.dx - rect.right),
      );
      final double y = math.max(
        0,
        math.max(rect.top - point.dy, point.dy - rect.bottom),
      );
      final double squared = x * x + y * y;
      distances[i] = math.min(distances[i], squared);
      if (squared <= nearest) {
        owner = i;
        nearest = squared;
      }
    }
  }
  if (owner < 0) return shared;
  final double distance = math.sqrt(nearest);
  if (distance <= labelBackingRadius) return colors[owner];
  if (distance >= labelBackingRadius + feather) return shared;
  // Weight each skirt separately so their meeting line cannot become
  // a second hard edge between two widely separated labels.
  final weights = <double>[];
  double remainder = 1;
  for (final squared in distances) {
    final t = _smooth((math.sqrt(squared) - labelBackingRadius) / feather);
    weights.add((1 - t) / t);
    remainder *= t;
  }
  final double total = weights.reduce((final a, final b) => a + b);
  if (total == 0) return shared;
  return _mixture(
    [...colors, shared],
    [for (final w in weights) w * (1 - remainder) / total, remainder],
  );
}

// A vertex-color mask alone leaks across a curved edge. Split the backing
// into disjoint coverage regions so only actual owners can contribute.
// The tint and the shape of the glass still use the continuous field.
typedef _Coverage = ({Path path, List<int> owners});

List<_Coverage> _coverage(
  final List<GlassMemberGeometry> members,
  final Offset offset,
) {
  final regions = <_Coverage>[];
  for (int i = 0; i < members.length; i++) {
    final member = members[i];
    Path remaining = GlassImitationPainter._clipToVisible(
      Path()..addRRect(member.displayedRoundedRectangle),
      member,
    ).shift(offset);
    final count = regions.length;
    for (int j = 0; j < count; j++) {
      final earlier = regions[j];
      if (!earlier.path.getBounds().overlaps(remaining.getBounds())) continue;
      final overlap = Path.combine(
        PathOperation.intersect,
        earlier.path,
        remaining,
      );
      if (overlap.getBounds().isEmpty) continue;
      regions[j] = (
        path: Path.combine(PathOperation.difference, earlier.path, overlap),
        owners: earlier.owners,
      );
      regions.add((path: overlap, owners: [...earlier.owners, i]));
      remaining = Path.combine(PathOperation.difference, remaining, overlap);
    }
    if (!remaining.getBounds().isEmpty) {
      regions.add((path: remaining, owners: [i]));
    }
  }
  return regions;
}

void _paintRegions(
  final Canvas canvas,
  final Path body,
  final List<GlassMemberGeometry> members,
  final Offset offset,
  final List<Color> colors,
  final List<_Nesting> nested,
  final bool labels, {
  final List<_Stack> stacks = const <_Stack>[],
  final List<_Neck>? necks,
}) {
  // Adjacent antialiased paths contribute complementary coverage.
  // Sum it on transparent pixels before compositing once over the glass.
  canvas.saveLayer(body.getBounds(), Paint());
  // What no piece covers, the necks and rounded notches, in one difference:
  // cutting the regions out one by one can leave a whole piece behind once
  // a notch's fill is part of the body, depending on the order.
  Path covered = Path();
  for (final member in members) {
    covered = Path.combine(
      PathOperation.union,
      covered,
      GlassImitationPainter._clipToVisible(
        Path()..addRRect(member.displayedRoundedRectangle),
        member,
      ).shift(offset),
    );
  }
  final bridge = Path.combine(PathOperation.difference, body, covered);
  double areaOf(final GlassMemberGeometry member) =>
      member.displayedRoundedRectangle.outerRect.size.width *
      member.displayedRoundedRectangle.outerRect.size.height;
  final biggest = members.map(areaOf).reduce(math.max);
  bool smallPiece(final int index) =>
      areaOf(members[index]) < biggest * _smallPieceShare;
  final coverage = _coverage(members, offset);
  for (final region in coverage) {
    if (region.path.getBounds().isEmpty) continue;
    final indices = region.owners;
    if (labels && indices.length == 1 && members[indices.single].localBacking) {
      continue;
    }
    final local = [for (final i in indices) colors[i]];
    // A small piece on top, a badge over a tab, is its own color all the
    // way to its edge: another piece's words don't feather into it.
    final top = indices.last;
    if (labels && indices.length > 1 && smallPiece(top)) {
      final color = colors[top];
      if (color.a > 0) {
        canvas.save();
        canvas.clipPath(region.path);
        canvas.drawColor(color, BlendMode.plus);
        canvas.restore();
      }
      continue;
    }
    if (labels &&
        indices.length > 1 &&
        indices.every((final i) => members[i].evenOpeningBacking)) {
      // Assign the complete intersection to one piece. A word can decide
      // which piece owns it, but never cuts a mask into the opening coat.
      final intersection = region.path.getBounds().shift(-offset);
      final owner = indices.reversed.firstWhere(
        (final i) => members[i].labelBounds.any(intersection.overlaps),
        orElse: () => indices.last,
      );
      final color = colors[owner];
      if (color.a > 0) {
        canvas.save();
        canvas.clipPath(region.path);
        canvas.drawColor(color, BlendMode.plus);
        canvas.restore();
      }
      continue;
    }
    // Resolve from front to back so three nested pieces pass the
    // frontmost color through the entire stack, within this region only.
    for (final pair in nested.reversed) {
      final first = indices.indexOf(pair.first);
      final last = indices.indexOf(pair.last);
      if (first < 0 || last < 0) continue;
      local[first] = _mixture(
        [local[last], local[first]],
        [pair.share, 1 - pair.share],
      );
    }
    // A lens reaches past the overlap into each piece's own region.
    if (stacks.isEmpty && local.every((final c) => c == local.first)) {
      final color = local.first;
      if (color.a > 0) {
        canvas.save();
        canvas.clipPath(region.path);
        canvas.drawColor(color, BlendMode.plus);
        canvas.restore();
      }
      continue;
    }
    canvas.save();
    canvas.clipPath(region.path);
    _paintMesh(
      canvas,
      region.path,
      stacks.isEmpty ? [for (final i in indices) members[i]] : members,
      offset,
      stacks.isEmpty ? local : _withRegionColors(colors, indices, local),
      labels,
      blendMode: BlendMode.plus,
      stacks: stacks,
    );
    canvas.restore();
  }
  if (!bridge.getBounds().isEmpty) {
    if (necks != null) {
      _paintNecks(canvas, bridge, body, members, offset, colors, necks, [
        for (final region in coverage) region.path,
      ]);
    } else {
      canvas.save();
      canvas.clipPath(bridge);
      _paintMesh(
        canvas,
        bridge,
        members,
        offset,
        colors,
        false,
        blendMode: BlendMode.plus,
        stacks: stacks,
      );
      canvas.restore();
    }
  }
  canvas.restore();
}

// A neck belongs to the two pieces it joins: a small piece nearby, a badge
// on one of them, keeps its color inside its own outline.
void _paintNecks(
  final Canvas canvas,
  final Path uncovered,
  final Path body,
  final List<GlassMemberGeometry> members,
  final Offset offset,
  final List<Color> colors,
  final List<_Neck> necks,
  final List<Path> covered,
) {
  final byPair = <(int, int), Path>{};
  for (final neck in necks) {
    final pair = neck.first < neck.second
        ? (neck.first, neck.second)
        : (neck.second, neck.first);
    final existing = byPair[pair];
    byPair[pair] = existing == null
        ? neck.path
        : Path.combine(PathOperation.union, existing, neck.path);
  }
  // The pieces' own outlines are taken out of the necks' paint afterwards,
  // pixel by pixel, and not with a path operation: next to a badge on a tab,
  // the outlines' union can come back missing the tab's end, and the neck's
  // backing would cover it as a dark wedge.
  if (uncovered.getBounds().isEmpty || byPair.isEmpty) return;
  final Rect necksBounds = byPair.values
      .map((final path) => path.getBounds())
      .reduce((final a, final b) => a.expandToInclude(b));
  canvas.saveLayer(necksBounds, Paint()..blendMode = BlendMode.plus);
  // Every neck, notch and closed hole in one field of the big pieces'
  // backing: painted pair by pair, their regions would meet along cut edges
  // that don't add up, and a closed hole would show as a ring. A small piece, a badge
  // on a tab, gives none of it its own color. A small piece that only
  // stands beside a big one, a circular button beside a bar, is one of the two
  // pieces the neck joins, and its color fades through it.
  final Set<int> badges = _badges(members);
  final around = [
    for (int i = 0; i < members.length; i++)
      if (!badges.contains(i)) i,
  ];
  final Path necksPath = Path.combine(
    PathOperation.intersect,
    body,
    byPair.values.reduce(
      (final a, final b) => Path.combine(PathOperation.union, a, b),
    ),
  );
  canvas.save();
  canvas.clipPath(necksPath);
  _paintMesh(
    canvas,
    necksPath,
    [for (final i in around) members[i]],
    offset,
    [for (final i in around) colors[i]],
    false,
    blendMode: BlendMode.plus,
  );
  canvas.restore();
  // Erased with the very paths the pieces' own backing is clipped to, so
  // the two antialiased edges add up to one and leave no line between them.
  // All of them as one path, so where two of them meet inside a piece their
  // edges add up too, and no seam of neck paint survives along it.
  final Path pieces = Path();
  for (final Path region in covered) {
    pieces.addPath(region, Offset.zero);
  }
  canvas.drawPath(pieces, Paint()..blendMode = BlendMode.dstOut);
  canvas.restore();
}

const double _smallPieceShare = .25;

/// The pieces that sit on a much bigger one, as a badge sits on its tab:
/// under a quarter of its area, and overlapping it. They keep their color
/// inside their own outline. A small piece that only stands beside a big
/// one, joined by a neck, is a piece like any other.
Set<int> _badges(final List<GlassMemberGeometry> members) {
  double area(final int index) =>
      members[index].displayedRoundedRectangle.outerRect.size.width *
      members[index].displayedRoundedRectangle.outerRect.size.height;
  final Set<int> badges = <int>{};
  for (int small = 0; small < members.length; small++) {
    for (int big = 0; big < members.length; big++) {
      if (area(small) >= area(big) * _smallPieceShare) continue;
      final RRect smallShape = members[small].displayedRoundedRectangle;
      final RRect bigShape = members[big].displayedRoundedRectangle;
      if (!smallShape.outerRect.overlaps(bigShape.outerRect)) continue;
      if (deepestCommonPoint(smallShape, bigShape).depth <= 0) continue;
      badges.add(small);
      break;
    }
  }
  return badges;
}

// Every piece's color, with this region's own resolution in place, so a
// lens can be painted from the whole stack.
List<Color> _withRegionColors(
  final List<Color> colors,
  final List<int> indices,
  final List<Color> local,
) {
  final full = [...colors];
  for (int k = 0; k < indices.length; k++) {
    full[indices[k]] = local[k];
  }
  return full;
}

// A uniform rounded rectangle is the convex hull of its four corner
// disks. Every disk must fit, even when the boxes share an edge.
double _clearance(final RRect outer, final RRect inner) {
  if (outer.outerRect.intersect(inner.outerRect) != inner.outerRect) {
    return 0;
  }
  final outline = _Outline(outer, null);
  final radius = inner.tlRadiusX;
  final centers = inner.outerRect.deflate(radius);
  final nearestEdge = math.max(
    math.max(
      outline.distance(centers.topLeft),
      outline.distance(centers.topRight),
    ),
    math.max(
      outline.distance(centers.bottomLeft),
      outline.distance(centers.bottomRight),
    ),
  );
  return -nearestEdge - radius;
}

// Internal tangency still has the ordinary depth mix. Hand ownership to
// the last piece only as the inner edge moves clear of the outer one.
const double _nestedTransition = 3;

typedef _Nesting = ({int first, int last, double share});

// A viewport limits coverage, not the clearance between the actual shapes.
List<_Nesting> _nesting(final List<GlassMemberGeometry> members) {
  final pairs = <_Nesting>[];
  final shapes = [
    for (final member in members) member.displayedRoundedRectangle,
  ];
  for (int last = 1; last < shapes.length; last++) {
    for (int first = 0; first < last; first++) {
      final clearance = math.max(
        _clearance(shapes[first], shapes[last]),
        _clearance(shapes[last], shapes[first]),
      );
      if (clearance <= 0) continue;
      pairs.add((
        first: first,
        last: last,
        share: (clearance / _nestedTransition).clamp(0, 1),
      ));
    }
  }
  return pairs;
}

void _paintField(
  final Canvas canvas,
  final Path body,
  final List<GlassMemberGeometry> members,
  final Offset offset,
  final List<Color> colors, {
  final bool backing = false,
  final List<_Stack> stacks = const <_Stack>[],
  final List<_Neck>? necks,
}) {
  if (backing && members.any((final member) => member.localBacking)) {
    // Keep shared intersections and necks here. The exclusive bodies
    // paint their plate immediately below the real label.
    if (members.length > 1 && colors.any((final color) => color.a > 0)) {
      _paintRegions(
        canvas,
        body,
        members,
        offset,
        colors,
        _nesting(members),
        true,
        necks: necks,
      );
    }
    return;
  }
  if (stacks.isEmpty && colors.every((final color) => color == colors.first)) {
    if (colors.first.a > 0) {
      canvas.drawPath(body, Paint()..color = colors.first);
    }
    return;
  }
  final labels = backing && members.any((final m) => m.labelBounds.isNotEmpty);
  final nested = _nesting(members);
  if (stacks.isNotEmpty && !labels && nested.isEmpty) {
    _paintStacked(canvas, body, members, offset, colors, stacks);
    return;
  }
  if (labels || nested.isNotEmpty) {
    _paintRegions(
      canvas,
      body,
      members,
      offset,
      colors,
      nested,
      labels,
      stacks: stacks,
      necks: necks,
    );
    return;
  }
  _paintMesh(canvas, body, members, offset, colors, backing, stacks: stacks);
}

// The top piece's edge through the one under it is a real edge: a path
// draws it, the mesh can't at its pitch. The field without the lens goes
// over the whole piece, then the top pieces are drawn again with it, as a
// replacement: the antialiased clip mixes the two by coverage, and a clip
// that comes out wrong can only move the lens, never paint anything twice.
/// The outlines of [indices] as one area. Whole outlines all turn the same
/// way, so one path that holds them all fills their union, which the next
/// path operation reads as such: no union is computed. A clipped outline
/// comes out of a path operation turning either way, and those are joined
/// one by one.
Path _outlinesTogether(
  final List<GlassMemberGeometry> members,
  final Offset offset,
  final Path Function(int) outline,
  final List<int> indices,
) {
  if (indices.every((final i) => !members[i].isPartlyClipped)) {
    final Path together = Path();
    for (final i in indices) {
      together.addRRect(members[i].displayedRoundedRectangle.shift(offset));
    }
    return together;
  }
  Path together = Path();
  for (final i in indices) {
    together = Path.combine(PathOperation.union, together, outline(i));
  }
  return together;
}

void _paintStacked(
  final Canvas canvas,
  final Path body,
  final List<GlassMemberGeometry> members,
  final Offset offset,
  final List<Color> colors,
  final List<_Stack> stacks,
) {
  Path outline(final int index) => GlassImitationPainter._clipToVisible(
    Path()..addRRect(members[index].displayedRoundedRectangle),
    members[index],
  ).shift(offset);
  final Path pieces = _outlinesTogether(members, offset, outline, [
    for (int i = 0; i < members.length; i++) i,
  ]);
  final Path tops = _outlinesTogether(members, offset, outline, [
    ...{for (final stack in stacks) stack.top},
  ]);
  // The rounded notches sit against the lens and take it, rather than an even mix of the two colors. Not beside a small piece on
  // a big one, a badge on a tab: its color stays inside its own outline, and
  // its notches and the necks next to it take the tab's.
  double area(final int index) =>
      members[index].displayedRoundedRectangle.outerRect.size.width *
      members[index].displayedRoundedRectangle.outerRect.size.height;
  final bool smallTopOnly = stacks.every(
    (final stack) => area(stack.top) < area(stack.bottom) * _smallPieceShare,
  );
  canvas.saveLayer(body.getBounds(), Paint());
  _paintMesh(
    canvas,
    body,
    members,
    offset,
    colors,
    false,
    stacks: stacks,
    lensEdge: _LensEdge.outside,
  );
  if (smallTopOnly) {
    final Path topsInBody = Path.combine(PathOperation.intersect, body, tops);
    canvas.save();
    canvas.clipPath(topsInBody);
    _paintMesh(
      canvas,
      tops,
      members,
      offset,
      colors,
      false,
      blendMode: BlendMode.src,
      stacks: stacks,
      lensEdge: _LensEdge.clipped,
    );
    canvas.restore();
    canvas.restore();
    return;
  }
  // The lens only reaches [_lensReach] past both pieces of its pair, and
  // elsewhere the two fields are the same on the same grid: the tops and
  // their notches are drawn again only around each pair's overlap, where
  // the second field is the one with the lens.
  final List<Rect> nearPairs = [
    for (final stack in stacks)
      _outerRectOf(members[stack.top], offset)
          .inflate(_lensReach)
          .intersect(
            _outerRectOf(members[stack.bottom], offset).inflate(_lensReach),
          ),
  ];
  final Path near = Path();
  for (final Rect rect in nearPairs) {
    near.addRect(rect);
  }
  final Path notchesNear = Path.combine(
    PathOperation.difference,
    Path.combine(PathOperation.intersect, body, near),
    pieces,
  );
  canvas.save();
  canvas.clipPath(Path.combine(PathOperation.union, tops, notchesNear));
  _paintMesh(
    canvas,
    body,
    members,
    offset,
    colors,
    false,
    blendMode: BlendMode.src,
    stacks: stacks,
    lensEdge: _LensEdge.clipped,
    shownIn: nearPairs,
  );
  canvas.restore();
  canvas.restore();
}

Rect _outerRectOf(final GlassMemberGeometry member, final Offset offset) =>
    member.displayedRoundedRectangle.outerRect.shift(offset);

/// Where a color field can show anything: around each piece with a color or
/// a lens, out to [_colorReach]. Null when that's every piece.
///
/// A point inside a clear piece and farther than [_colorReach] from every
/// piece with a color or a lens takes none of their color. A field
/// drawn without its lens passes no [stacks]: there a stack's pieces carry
/// only their own colors.
List<Rect>? _colorZone(
  final List<GlassMemberGeometry> members,
  final Offset offset,
  final List<Color> colors,
  final List<_Stack> stacks,
) {
  final Set<int> colored = <int>{
    for (int i = 0; i < colors.length; i++)
      if (colors[i].a > 0) i,
    for (final stack in stacks) ...[stack.bottom, stack.top],
  };
  if (colored.length == members.length) return null;
  return <Rect>[
    for (final int i in colored)
      members[i].displayedRoundedRectangle.outerRect
          .shift(offset)
          .inflate(_colorReach),
  ];
}

void _paintMesh(
  final Canvas canvas,
  final Path body,
  final List<GlassMemberGeometry> members,
  final Offset offset,
  final List<Color> colors,
  final bool backing, {
  final BlendMode blendMode = BlendMode.srcOver,
  final List<_Stack> stacks = const <_Stack>[],
  final _LensEdge lensEdge = _LensEdge.blended,
  final List<Rect>? shownIn,
}) {
  final Set<int> badges = _badges(members);
  final outlines = [
    for (int i = 0; i < members.length; i++)
      _Outline(
        members[i].displayedRoundedRectangle.shift(offset),
        members[i].visibleClip?.shift(offset),
        small: badges.contains(i),
      ),
  ];
  final Rect area = body.getBounds();
  // A small piece, a badge, gets a finer mesh: at 2 points a color that
  // changes across its 20 shows as steps.
  final double pitch = math.min(
    _gridPitch,
    math.max(_finestGridPitch, area.longestSide / _smallAreaCells),
  );
  final int columns = (area.width / pitch).ceil().clamp(1, _gridLimit);
  final int rows = (area.height / pitch).ceil().clamp(1, _gridLimit);
  final List<Offset> points = <Offset>[];
  final List<Color> values = <Color>[];
  final List<int> indices = <int>[];
  Offset gridPoint(final int x, final int y) =>
      area.topLeft + Offset(area.width * x / columns, area.height * y / rows);
  Color colorAt(final Offset point) {
    final shared = _depthColor(point, outlines, colors, stacks, lensEdge);
    if (!backing) return shared;
    return _backingAt(point - offset, members, colors, shared);
  }

  void addCell(
    final int topLeft,
    final int topRight,
    final int bottomRight,
    final int bottomLeft,
  ) {
    indices
      ..add(topLeft)
      ..add(topRight)
      ..add(bottomRight)
      ..add(bottomRight)
      ..add(bottomLeft)
      ..add(topLeft);
  }

  // A color field is drawn only where some color reaches: around its colored
  // pieces. A mesh already cut to where its clip shows keeps its own cut.
  final List<Rect>? shown =
      shownIn ??
      (backing
          ? null
          : _colorZone(
              members,
              offset,
              colors,
              lensEdge == _LensEdge.outside ? const <_Stack>[] : stacks,
            ));
  if (shown == null) {
    for (int y = 0; y <= rows; y++) {
      for (int x = 0; x <= columns; x++) {
        final Offset point = gridPoint(x, y);
        final int index = points.length;
        points.add(point);
        values.add(colorAt(point));
        if (x == 0 || y == 0) continue;
        final int above = index - columns - 1;
        addCell(above - 1, above, index, index - 1);
      }
    }
  } else {
    // The same grid, with only the cells the clip shows and that have some
    // color: each of their points gets its color once, the first time a
    // cell uses it.
    final int gridPoints = (rows + 1) * (columns + 1);

    // The cells each shown rectangle reaches, marked once; every cell when
    // nothing clips the mesh.
    final Uint8List shownCells = Uint8List(rows * columns);
    final double cellWidth = area.width / columns;
    final double cellHeight = area.height / rows;
    for (final Rect rect in shown) {
      final int left = ((rect.left - area.left) / cellWidth).floor().clamp(
        0,
        columns - 1,
      );
      final int right = ((rect.right - area.left) / cellWidth).floor().clamp(
        0,
        columns - 1,
      );
      final int top = ((rect.top - area.top) / cellHeight).floor().clamp(
        0,
        rows - 1,
      );
      final int bottom = ((rect.bottom - area.top) / cellHeight).floor().clamp(
        0,
        rows - 1,
      );
      for (int y = top; y <= bottom; y++) {
        shownCells.fillRange(y * columns + left, y * columns + right + 1, 1);
      }
    }
    final Int32List vertexOf = Int32List(gridPoints)
      ..fillRange(0, gridPoints, _noVertex);
    int vertex(final int x, final int y) {
      final int at = y * (columns + 1) + x;
      if (vertexOf[at] == _noVertex) {
        final Offset point = gridPoint(x, y);
        points.add(point);
        values.add(colorAt(point));
        vertexOf[at] = points.length - 1;
      }
      return vertexOf[at];
    }

    for (int y = 1; y <= rows; y++) {
      for (int x = 1; x <= columns; x++) {
        if (shownCells[(y - 1) * columns + x - 1] == 0) {
          continue;
        }
        addCell(
          vertex(x - 1, y - 1),
          vertex(x, y - 1),
          vertex(x, y),
          vertex(x - 1, y),
        );
      }
    }
  }
  if (indices.isEmpty) return;
  final ui.Vertices mesh = ui.Vertices(
    ui.VertexMode.triangles,
    points,
    colors: values,
    indices: indices,
  );
  canvas.drawVertices(mesh, BlendMode.dst, Paint()..blendMode = blendMode);
  mesh.dispose();
}

/// Each piece's own region, in material order, with every closed hole given
/// to the bigger of the two pieces nearest to it, for its tint and its
/// material, as a neck belongs to its owner.
List<Path> _regionsWithHoles(
  final List<GlassMemberGeometry> materialOrder,
  final List<Path> outlinePaths,
  final List<_Bridge> bridges,
  final List<Path> holeFills,
) {
  final List<Path> elementRegions = GlassImitationPainter._buildElementRegions(
    outlinePaths,
    bridges,
  );
  double area(final int index) =>
      materialOrder[index].displayedRoundedRectangle.outerRect.size.width *
      materialOrder[index].displayedRoundedRectangle.outerRect.size.height;
  for (final fill in holeFills) {
    final nearest = _nearestTwo(materialOrder, fill.getBounds().center);
    if (nearest == null) continue;
    final owner = area(nearest.$1) >= area(nearest.$2)
        ? nearest.$1
        : nearest.$2;
    final grown = Path.combine(
      PathOperation.union,
      elementRegions[owner],
      fill,
    );
    if (GlassImitationPainter._growsByAtMost(
      elementRegions[owner],
      grown,
      fill,
    )) {
      elementRegions[owner] = grown;
    }
  }
  return elementRegions;
}

// Enough for every group on a screen, with room for a few that come and go.
const int _shapesKept = 32;

class _ClusterShape {
  _ClusterShape._({
    required this.key,
    required this.appearances,
    required this.body,
    required this.backingBody,
    required this.necks,
    required this.joins,
    required this.regionsByStyle,
  }) : bodyBounds = body.getBounds();

  /// The shape of [members] joined at [mergeSpacing]. A group that only
  /// moved since it was last painted gets the shape it had, moved: building
  /// it is most of what a paint costs.
  factory _ClusterShape.of(
    final List<GlassMemberGeometry> members,
    final double? mergeSpacing,
  ) {
    final Offset origin =
        members.first.displayedRoundedRectangle.outerRect.topLeft;
    final key = MovedShapeKey(
      origin: origin,
      rectangles: [
        for (final member in members) member.displayedRoundedRectangle,
      ],
      clips: [for (final member in members) member.visibleClip],
      others: <Object?>[
        mergeSpacing,
        for (final member in members) ...[
          member.style,
          member.appearance,
          member.apart,
          member.frost,
        ],
      ],
    );
    final kept = _keptShapes.find(key);
    if (kept != null) return kept.$1.shifted(origin - kept.$2);
    final shape = _ClusterShape._build(members, mergeSpacing, key);
    _keptShapes.keep(key, shape, origin);
    return shape;
  }

  factory _ClusterShape._build(
    final List<GlassMemberGeometry> members,
    final double? mergeSpacing,
    final MovedShapeKey key,
  ) {
    final List<GlassImitationAppearance> appearances =
        <GlassImitationAppearance>[
          for (final GlassMemberGeometry member in members) member.appearance,
        ];
    // Use a stable base material in the overlap. Keep the original
    // member order for tint, label precedence and input handling.
    final order = [
      for (int i = 0; i < appearances.length; i++)
        if (members[i].style == GlassImitationAppearance.regular.look.style) i,
      for (int i = 0; i < appearances.length; i++)
        if (members[i].style != GlassImitationAppearance.regular.look.style) i,
    ];
    final materialOrder = [for (final i in order) members[i]];
    final List<RRect> outlines = <RRect>[
      for (final member in materialOrder) member.displayedRoundedRectangle,
    ];
    final List<Path> outlinePaths = <Path>[
      for (int index = 0; index < members.length; index++)
        GlassImitationPainter._clipToVisible(
          Path()..addRRect(outlines[index]),
          materialOrder[index],
        ),
    ];
    var bridges = GlassImitationPainter._buildBridges(
      materialOrder,
      outlines,
      mergeSpacing,
    );
    // Each part by its own geometry, where it is: an outline by its shape and
    // its clip, a bridge by the two outlines it joins and what it is.
    final List<Object> partKeys = <Object>[
      for (int index = 0; index < outlines.length; index++)
        MovedShapeKey(
          origin: Offset.zero,
          rectangles: [outlines[index]],
          clips: [materialOrder[index].visibleClip],
        ),
      for (final bridge in bridges)
        MovedShapeKey(
          origin: Offset.zero,
          rectangles: [
            outlines[bridge.ownerIndex],
            outlines[bridge.partnerIndex],
          ],
          others: <Object?>[mergeSpacing, bridge.fillsNotches, bridge.frosted],
        ),
    ];
    var body = GlassImitationPainter._buildBodyPath(
      outlinePaths,
      bridges,
      partKeys: partKeys,
    );
    // At an exactly tangent cubic, path union can silently drop an
    // entire contour. Only retry a join that lost an unclipped center.
    if (bridges.isNotEmpty &&
        materialOrder.any(
          (final member) =>
              !member.isPartlyClipped &&
              !body.contains(member.displayedRoundedRectangle.center),
        )) {
      const nudge = Offset(0.001, 0.001);
      bridges = [
        for (final bridge in bridges)
          _Bridge(
            path: bridge.path.shift(nudge),
            ownerIndex: bridge.ownerIndex,
            partnerIndex: bridge.partnerIndex,
            fillsNotches: bridge.fillsNotches,
            frosted: bridge.frosted,
          ),
      ];
      body = GlassImitationPainter._buildBodyPath(outlinePaths, bridges);
    }
    var holeFills = const <Path>[];
    // Solid pieces that stay apart (Increase Contrast) don't pull together
    // either: an opening they surround is the page, like the gaps between
    // them.
    final bool allApart = materialOrder.every((final member) => member.apart);
    if (mergeSpacing != null && !allApart) {
      final closed = _closeSmallHoles(body, mergeSpacing);
      body = closed.body;
      holeFills = closed.fills;
    }
    // One material is one piece of glass: the whole body, necks and filled
    // notches included, blurs and bends what's behind it. Only several looks
    // need each piece's own region, and building them is most of the cost of
    // a group's shape, so one look doesn't.
    final Map<GlassImitationAppearance, Path> regionsByStyle =
        appearances.every((final a) => a == appearances.first)
        ? <GlassImitationAppearance, Path>{appearances.first: body}
        : GlassImitationPainter._unionByKey<GlassImitationAppearance>(
            _regionsWithHoles(materialOrder, outlinePaths, bridges, holeFills),
            (final int index) => appearances[order[index]],
          );
    // No label sits in a notch, so no backing does either: the dark that
    // keeps one piece's words readable stays inside that piece's outline.
    // Except a badge's notches on its tab: there the tab's own backing goes
    // to the badge's edge, as in a neck, or the notch is a pale spot in it.
    double area(final int index) =>
        materialOrder[index].displayedRoundedRectangle.outerRect.size.width *
        materialOrder[index].displayedRoundedRectangle.outerRect.size.height;
    // A join of two frosted pieces takes the frost alone, painted once over
    // the glass like the pieces themselves (_paintFrostedJoins), not the
    // pieces' backing on top of it.
    bool frostedJoin(final _Bridge bridge) =>
        materialOrder[bridge.ownerIndex].frost != null &&
        materialOrder[bridge.partnerIndex].frost != null;
    bool backed(final _Bridge bridge) =>
        !frostedJoin(bridge) &&
        (!bridge.fillsNotches ||
            area(bridge.ownerIndex) <
                area(bridge.partnerIndex) * _smallPieceShare ||
            area(bridge.partnerIndex) <
                area(bridge.ownerIndex) * _smallPieceShare);
    final backingBody = bridges.every(backed)
        ? body
        : Path.combine(
            PathOperation.union,
            GlassImitationPainter._buildBodyPath(outlinePaths, [
              for (final bridge in bridges)
                if (backed(bridge)) bridge,
            ]),
            _union(holeFills),
          );
    return _ClusterShape._(
      key: key,
      appearances: appearances,
      body: body,
      backingBody: backingBody,
      necks: [
        for (final bridge in bridges)
          if (backed(bridge))
            (
              path: bridge.path,
              first: order[bridge.ownerIndex],
              second: order[bridge.partnerIndex],
            ),
        // A closed hole takes the backing of every piece around it, in the
        // same field their own backing ends in, so it has no edge of its own.
        for (final fill in holeFills)
          (path: fill, first: _everyPiece, second: _everyPiece),
      ],
      joins: [
        for (final bridge in bridges)
          (
            path: bridge.path,
            first: order[bridge.ownerIndex],
            second: order[bridge.partnerIndex],
          ),
      ],
      regionsByStyle: regionsByStyle,
    );
  }

  static final KeptShapes<_ClusterShape> _keptShapes =
      KeptShapes<_ClusterShape>(_shapesKept);

  /// The same shape, moved by [delta].
  _ClusterShape shifted(final Offset delta) {
    if (delta == Offset.zero) return this;
    return _ClusterShape._(
      key: key,
      appearances: appearances,
      body: body.shift(delta),
      backingBody: backingBody.shift(delta),
      necks: [
        for (final neck in necks)
          (
            path: neck.path.shift(delta),
            first: neck.first,
            second: neck.second,
          ),
      ],
      joins: [
        for (final join in joins)
          (
            path: join.path.shift(delta),
            first: join.first,
            second: join.second,
          ),
      ],
      regionsByStyle: <GlassImitationAppearance, Path>{
        for (final entry in regionsByStyle.entries)
          entry.key: entry.value.shift(delta),
      },
    );
  }

  /// What the shape is made of, measured from its first piece.
  final MovedShapeKey key;

  /// Each element's look, by its style.
  final List<GlassImitationAppearance> appearances;

  /// The whole piece: outlines and merge bridges.
  final Path body;

  /// Where label backing may go: the body without the filled notches.
  final Path backingBody;

  /// Each neck with the two pieces it joins, in member order.
  final List<_Neck> necks;

  /// Every neck and filled notch with the two pieces it joins, by their
  /// index in the cluster's members.
  final List<_Neck> joins;

  /// The full footprint of each material.
  final Map<GlassImitationAppearance, Path> regionsByStyle;

  /// The body's bounds.
  final Rect bodyBounds;

  GlassImitationAppearance get clusterAppearance => regionsByStyle.keys.first;
}
