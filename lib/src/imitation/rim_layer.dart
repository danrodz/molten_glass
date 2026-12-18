import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';

import 'glass_imitation_appearance.dart';

// A rim is drawn at no less than the screen's own density.
const double _leastDensity = 1;
// An inset deeper than the corner's radius leaves a square corner.
const double _squareCorner = 0;
// How much of a rim stop's light reaches a point, from none to all of it.
const double _unlit = 0;
const double _fullyLit = 1;
const _half = .5;
const _byte = 255;
const _white = Color(0xffffffff);
const _transparent = Color(0x00ffffff);
const _maximumTextureSide = 3072.0;
const _maxDensity = 4.0;
const _arcSteps = 40;
const _depthSteps = 36;
const _cornerCount = 4;
const _firstAngle = math.pi;
const _quarterTurn = math.pi * _half;
const _rimStops = [.92, .67, .42];
const _darkRimColor = <double>[
  2.6492,
  -1.1803,
  -.1189,
  0,
  .15 * _byte,
  -.3507,
  1.8199,
  -.1192,
  0,
  .15 * _byte,
  -.3509,
  -1.1799,
  2.8809,
  0,
  .15 * _byte,
  0,
  0,
  0,
  1,
  0,
];
const _diagonal = 0.7071067811865476;
const _rimColor = <double>[
  1.2024,
  -1.0014,
  -.1010,
  0,
  .9 * _byte,
  -.2976,
  .4987,
  -.1011,
  0,
  .9 * _byte,
  -.2977,
  -1.0012,
  1.3989,
  0,
  .9 * _byte,
  0,
  0,
  0,
  1,
  0,
];

/// Inward distance in logical pixels, continuous at the inside edge.
double rimShift(final double depth, final double strength, final double reach) {
  if (reach <= 0 || strength <= 0 || depth >= reach) return 0;
  final remaining = 1 - math.max(depth, 0) / reach;
  return strength * (1 - math.sqrt(1 - remaining * remaining));
}

// A pixel each side kept clear of the texture's edge.
const double _textureEdgeGuard = 2;

/// A current-frame texture of the portion of the Flutter scene preceding
/// this piece. No post-frame callback, readback to Dart or previous image.
class RimLayer extends ContainerLayer {
  /// [outline] includes any part hidden by [clip].
  RimLayer(this.outline, this.clip, this.material, {required this.dark});

  /// Which reflection palette to apply.
  final bool dark;

  /// Shape in paint coordinates.
  final RRect outline;

  /// Visible portion of the shape.
  final Path clip;

  /// Values shared with the contrast sampler.
  final GlassImitationAppearance material;
  ui.Picture? _drawn;

  @override
  bool get alwaysNeedsAddToScene => true;

  @override
  void dispose() {
    _drawn?.dispose();
    super.dispose();
  }

  @override
  void addToScene(final ui.SceneBuilder builder) {
    _drawn?.dispose();
    _drawn = null;
    final frame = outline.outerRect;
    if (frame.isEmpty) return;
    final support = frame.inflate(material.backdropReachOutside);
    final ancestors = <Layer>[this];
    while (ancestors.last.parent != null) {
      ancestors.add(ancestors.last.parent!);
    }
    final transform = Matrix4.identity();
    for (final child in ancestors.reversed.skip(1)) {
      child.parent!.applyTransform(child, transform);
    }
    final ratio = math.min(
      transform.getMaxScaleOnAxis().clamp(_leastDensity, _maxDensity),
      (_maximumTextureSide - _textureEdgeGuard) / support.longestSide,
    );
    if (!ratio.isFinite || ratio <= 0) return;
    // Rasterize on whole texels before the non-linear channel clamp.
    // Otherwise a fractional blur margin first mixes a hard edge into
    // one texel, so part of that edge clips after it has been averaged.
    final bounds = Rect.fromLTRB(
      (support.left * ratio).floor() / ratio,
      (support.top * ratio).floor() / ratio,
      (support.right * ratio).ceil() / ratio,
      (support.bottom * ratio).ceil() / ratio,
    );
    final image = _backdrop(ancestors, bounds, ratio);
    if (image == null) {
      builder.pushClipPath(clip);
      builder.pushBackdropFilter(material.backdropFilter);
      builder.pop();
      builder.pop();
      return;
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..clipPath(clip);
    final mesh = _Contours(outline, bounds.topLeft, ratio, material);
    mesh.paint(canvas, image, dark);
    image.dispose();
    _drawn = recorder.endRecording();
    builder.addPicture(Offset.zero, _drawn!);
  }

  ui.Image? _backdrop(
    final List<Layer> ancestors,
    final Rect bounds,
    final double ratio,
  ) {
    final source = ui.SceneBuilder();
    final scale = Matrix4.diagonal3Values(ratio, ratio, 1)
      ..setTranslationRaw(-bounds.left * ratio, -bounds.top * ratio, 0);
    source.pushTransform(scale.storage);
    source.pushImageFilter(material.backdropFilter);
    var valid = true;
    // Replay each preceding sibling once in this piece's local space.
    // Never submit an old or retained engine layer into a second tree.
    final levels = <Matrix4>[];
    var transform = Matrix4.identity();
    for (final child in ancestors.take(ancestors.length - 1)) {
      // Siblings are already in their parent's space. Undoing its
      // transform as well would shrink a full page by the root density.
      levels.add(transform);
      final step = Matrix4.identity();
      child.parent!.applyTransform(child, step);
      transform = step..multiply(transform);
    }
    for (var i = levels.length - 1; i >= 0; i--) {
      final inverse = Matrix4.tryInvert(levels[i]);
      if (inverse == null) {
        valid = false;
        break;
      }
      source.pushTransform(inverse.storage);
      final stop = ancestors[i];
      for (
        Layer? layer = stop.parent!.firstChild;
        layer != null && layer != stop;
        layer = layer.nextSibling
      ) {
        if (!_replay(
          source,
          layer,
          MatrixUtils.transformRect(levels[i], bounds),
        )) {
          valid = false;
          break;
        }
      }
      source.pop();
      if (!valid) break;
    }
    source.pop();
    source.pop();
    final scene = source.build();
    try {
      if (!valid) return null;
      return scene.toImageSync(
        (bounds.width * ratio).ceil(),
        (bounds.height * ratio).ceil(),
      );
    } finally {
      scene.dispose();
    }
  }

  // Draw the current display lists. External video and embedded views
  // can advance independently of Dart, so they retain live system blur.
  static bool _replay(
    final ui.SceneBuilder builder,
    final Layer layer,
    final Rect bounds,
  ) {
    if (layer is PictureLayer) {
      final picture = layer.picture;
      if (picture != null) {
        builder.addPicture(Offset.zero, picture);
      }
      return true;
    }
    if (layer is RimLayer) {
      if (!layer.outline.outerRect.overlaps(bounds)) return true;
      if (layer._drawn == null) return false;
      builder.addPicture(Offset.zero, layer._drawn!);
      return true;
    }
    if (layer is PlatformViewLayer) return !layer.rect.overlaps(bounds);
    if (layer is TextureLayer) return !layer.rect.overlaps(bounds);
    if (layer is! ContainerLayer) return false;
    final child = layer.firstChild;
    final transform = Matrix4.identity();
    if (child != null) layer.applyTransform(child, transform);
    final inverse = Matrix4.tryInvert(transform);
    if (inverse == null) return true;
    final local = MatrixUtils.transformRect(inverse, bounds);
    var pushed = true;
    if (layer is ClipRectLayer) {
      if (!layer.clipRect!.overlaps(bounds)) return true;
      builder.pushClipRect(layer.clipRect!, clipBehavior: layer.clipBehavior);
    } else if (layer is ClipRRectLayer) {
      if (!layer.clipRRect!.outerRect.overlaps(bounds)) return true;
      builder.pushClipRRect(layer.clipRRect!, clipBehavior: layer.clipBehavior);
    } else if (layer is ClipPathLayer) {
      if (!layer.clipPath!.getBounds().overlaps(bounds)) return true;
      builder.pushClipPath(layer.clipPath!, clipBehavior: layer.clipBehavior);
    } else if (layer is OpacityLayer) {
      if (layer.alpha == 0) return true;
      builder.pushOpacity(layer.alpha!, offset: layer.offset);
    } else if (layer is BackdropFilterLayer) {
      builder.pushBackdropFilter(layer.filter!, blendMode: layer.blendMode);
    } else if (layer is ImageFilterLayer) {
      builder.pushImageFilter(layer.imageFilter!, offset: layer.offset);
    } else if (layer is ColorFilterLayer) {
      builder.pushColorFilter(layer.colorFilter!);
    } else if (layer is ShaderMaskLayer) {
      builder.pushShaderMask(layer.shader!, layer.maskRect!, layer.blendMode!);
    } else if (!transform.isIdentity()) {
      builder.pushTransform(transform.storage);
    } else {
      pushed = false;
    }
    try {
      for (
        Layer? current = child;
        current != null;
        current = current.nextSibling
      ) {
        if (!_replay(builder, current, local)) return false;
      }
      return true;
    } finally {
      if (pushed) builder.pop();
    }
  }
}

class _Contours {
  _Contours(this.outline, this.origin, this.ratio, this.material);
  final RRect outline;
  final Offset origin;
  final double ratio;
  final GlassImitationAppearance material;
  final _points = <Offset>[];
  final _coordinates = <Offset>[];
  final _colors = <Color>[];
  final _indices = <int>[];

  void paint(final Canvas canvas, final ui.Image image, final bool dark) {
    final look = material.look;
    final bounds = outline.outerRect;
    final lens = look.lensFor(bounds.shortestSide);
    final reach = math.min(lens.reach, bounds.shortestSide * _half);
    final width = math.min(look.rimWidth, bounds.shortestSide * _half);
    final support = math.max(reach, width);
    // Extend coverage past the clip without resetting displacement to zero.
    _ring(-_half / ratio, rimShift(0, lens.strength, reach), width);
    // Denser near the rim, where the displacement changes fastest.
    for (var step = 0; step <= _depthSteps; step++) {
      final fraction = step / _depthSteps;
      final depth = support * fraction * fraction;
      _ring(depth, rimShift(depth, lens.strength, reach), width);
    }
    final center = _points.length;
    _points.add(bounds.center);
    _coordinates.add((bounds.center - origin) * ratio);
    _colors.add(_transparent);
    for (var i = 0; i < _count; i++) {
      _indices.addAll([
        center,
        center - _count + i,
        center - _count + (i + 1) % _count,
      ]);
    }
    final shader = ui.ImageShader(
      image,
      TileMode.clamp,
      TileMode.clamp,
      Matrix4.identity().storage,
      filterQuality: FilterQuality.low,
    );
    final paint = Paint()..shader = shader;
    final body = ui.Vertices(
      ui.VertexMode.triangles,
      _points,
      textureCoordinates: _coordinates,
      indices: _indices,
    );
    canvas.drawVertices(body, BlendMode.src, paint);
    body.dispose();
    if (look.backdropRim && width > 0) {
      final edge = ui.Vertices(
        ui.VertexMode.triangles,
        _points,
        textureCoordinates: _coordinates,
        colors: _colors,
        indices: _indices,
      );
      // Some Impeller versions ignore a color filter on drawVertices.
      // Transform the source image before binding it to the mesh.
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawImage(
        image,
        Offset.zero,
        Paint()
          ..colorFilter = ColorFilter.matrix(dark ? _darkRimColor : _rimColor),
      );
      final picture = recorder.endRecording();
      final reflected = picture.toImageSync(image.width, image.height);
      picture.dispose();
      final light = ui.ImageShader(
        reflected,
        TileMode.clamp,
        TileMode.clamp,
        Matrix4.identity().storage,
        filterQuality: FilterQuality.low,
      );
      paint.shader = light;
      canvas.drawVertices(edge, BlendMode.modulate, paint);
      light.dispose();
      reflected.dispose();
      edge.dispose();
    }
    shader.dispose();
  }

  static const _count = (_arcSteps + 1) * _cornerCount;

  void _ring(final double depth, final double shift, final double width) {
    final bounds = outline.outerRect;
    final radius = math.max(_squareCorner, outline.tlRadiusX - depth);
    final core = bounds.deflate(radius + depth);
    final start = _points.length;
    final centers = [
      core.topLeft,
      core.topRight,
      core.bottomRight,
      core.bottomLeft,
    ];
    for (final (corner, center) in centers.indexed) {
      for (var i = 0; i <= _arcSteps; i++) {
        final angle = _firstAngle + _quarterTurn * (corner + i / _arcSteps);
        final normal = Offset(math.cos(angle), math.sin(angle));
        final point = center + normal * radius;
        _points.add(point);
        _coordinates.add((point - normal * shift - origin) * ratio);
        final intensity = width <= 0 || depth >= width
            ? _unlit
            : _rimStops[(depth / width * _rimStops.length).floor().clamp(
                0,
                _rimStops.length - 1,
              )];
        final alpha = (intensity * ((normal.dx + normal.dy) * _diagonal).abs())
            .clamp(_unlit, _fullyLit);
        _colors.add(_white.withValues(alpha: alpha));
        if (start == 0) continue;
        final index = _points.length - 1;
        final next = start + (index - start + 1) % _count;
        _indices.addAll([
          index - _count,
          next - _count,
          index,
          index,
          next - _count,
          next,
        ]);
      }
    }
  }
}
