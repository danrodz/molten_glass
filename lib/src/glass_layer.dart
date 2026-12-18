import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'glass_layer_controller.dart';
import 'glass_member_geometry.dart';
import 'glass_style.dart';
import 'legibility/legibility_sampler.dart';
import 'legibility/word_film.dart';
import 'imitation/glass_imitation_appearance.dart';
import 'imitation/glass_imitation_painter.dart';
import 'render_box_on_screen.dart';
import 'platform/molten_glass_support.dart';
import 'platform/glass_presentation.dart';
import 'platform/glass_channel_protocol.dart';

// A blur reaches about three sigmas past what it blurs.
const double _blurSupportSigmas = 3;

/// Hosts glass elements that render together. [GlassGroup] is one; a
/// [GlassSurface] or [GlassButton] outside a group makes its own.
///
/// On the native path this puts one platform view behind [child] and keeps it
/// in sync with every element's position. On the imitation path it paints the
/// glass behind [child].
class GlassLayer extends StatefulWidget {
  /// Creates a glass layer.
  const GlassLayer({
    required this.child,
    this.containerSpacing,
    this.imageBackdrop,
    this.renderMode = GlassRenderMode.automatic,
    super.key,
  });

  /// The content, containing the glass elements.
  final Widget child;

  /// Distance at which elements start merging, as in
  /// `UIGlassContainerEffect.spacing`. Null keeps them independent.
  final double? containerSpacing;

  /// An explicit image source for one isolated Flutter element.
  final GlassImageBackdrop? imageBackdrop;

  /// Which renderer to use.
  final GlassRenderMode renderMode;

  @override
  State<GlassLayer> createState() => _GlassLayerState();
}

class _GlassLayerState extends State<GlassLayer> with WidgetsBindingObserver {
  late final GlassLayerController _controller = GlassLayerController(
    renderPath: MoltenGlassSupport.resolveRenderPath(widget.renderMode),
    containerSpacing: widget.containerSpacing,
  )..imageBackdrop = widget.imageBackdrop;
  bool _isTickerModeOn = true;
  ModalRoute<Object?>? _route;
  List<ModalRoute<Object?>> _watchedRoutes = const <ModalRoute<Object?>>[];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.seenAsItIsCheck = () => mounted && _isSeenAsItIs;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.darkRim =
        MediaQuery.maybePlatformBrightnessOf(context) == ui.Brightness.dark;
    // Both register dependencies, so this runs again when either changes.
    // TickerMode.valuesOf replaces TickerMode.of from Flutter 3.35; the
    // package supports 3.32, where valuesOf doesn't exist yet.
    // ignore: deprecated_member_use
    _isTickerModeOn = TickerMode.of(context);
    _route = ModalRoute.of(context);
    _watchRoutes(_routesAroundTheGlass());
    _updateSamplingAllowed();
  }

  @override
  void didChangeAppLifecycleState(final AppLifecycleState state) {
    _updateSamplingAllowed();
  }

  // Any of these routes moving in or being covered changes whether the glass
  // is seen as it is; without a listener on an outer route, a transition
  // that ends there would leave sampling off for good.
  void _watchRoutes(final List<ModalRoute<Object?>> routes) {
    for (final ModalRoute<Object?> route in _watchedRoutes) {
      route.animation?.removeStatusListener(_onRouteAnimationStatus);
      route.secondaryAnimation?.removeStatusListener(_onRouteAnimationStatus);
    }
    _watchedRoutes = routes;
    for (final ModalRoute<Object?> route in routes) {
      route.animation?.addStatusListener(_onRouteAnimationStatus);
      route.secondaryAnimation?.addStatusListener(_onRouteAnimationStatus);
    }
  }

  void _onRouteAnimationStatus(AnimationStatus _) => _updateSamplingAllowed();

  void _updateSamplingAllowed() {
    _controller.isSamplingAllowed = _isSeenAsItIs;
  }

  // A capture shows what is behind the glass only while nothing else is over
  // it or moving over it: tickers on (a covered route turns them off), the
  // app in the foreground, and every route the glass is in (its own, and the
  // one around each navigator it sits in) current with no transition running
  // into or over it.
  bool get _isSeenAsItIs {
    if (!_isTickerModeOn) return false;
    final AppLifecycleState? lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) {
      return false;
    }
    return _routesAroundTheGlass().every(_isRouteSeenAsItIs);
  }

  // The layer's own route, then the route around the navigator that route
  // is in, and so on out to the root: a dialog pushed on an outer navigator
  // (the default for showDialog) covers glass in a nested one without
  // touching the nearest route. Each outer route is read from its inner
  // navigator's overlay, which sits inside it; that overlay only rebuilds
  // its cached route entries when the outer route changes.
  List<ModalRoute<Object?>> _routesAroundTheGlass() {
    final List<ModalRoute<Object?>> routes = <ModalRoute<Object?>>[];
    ModalRoute<Object?>? route = _route;
    while (route != null) {
      routes.add(route);
      final BuildContext? overlayContext = route.navigator?.overlay?.context;
      if (overlayContext == null || !overlayContext.mounted) break;
      route = ModalRoute.of(overlayContext);
    }
    return routes;
  }

  static bool _isRouteSeenAsItIs(final ModalRoute<Object?> route) {
    if (!route.isCurrent) return false;
    final AnimationStatus? entering = route.animation?.status;
    if (entering != null && entering != AnimationStatus.completed) {
      return false;
    }
    final AnimationStatus? covering = route.secondaryAnimation?.status;
    return covering == null || covering == AnimationStatus.dismissed;
  }

  @override
  void didUpdateWidget(final GlassLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.containerSpacing = widget.containerSpacing;
    _controller.imageBackdrop = widget.imageBackdrop;
    _controller.renderPath = MoltenGlassSupport.resolveRenderPath(
      widget.renderMode,
    );
    _controller.markLayerNeedsPaint();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _watchRoutes(const <ModalRoute<Object?>>[]);
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) {
    Widget content = widget.child;
    if (_controller.renderPath == GlassRenderPath.native) {
      // passthrough: the child must get the exact constraints it would get
      // on the imitation path, or tight sizes (full-width buttons, Expanded,
      // stretch) come out different on iOS 26.
      content = Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned.fill(
            child: _MoltenGlassHitRegion(
              controller: _controller,
              child: _GlassArrival(
                controller: _controller,
                backdrop:
                    GlassPresentation.instance.hasBackdrop(context) &&
                    _watchedRoutes.every(_isRouteSeenAsItIs),
              ),
            ),
          ),
          _SkipTappableGlass(controller: _controller, child: widget.child),
        ],
      );
    }
    return GlassLayerScope(
      controller: _controller,
      child: _GlassLayerRenderWidget(
        controller: _controller,
        renderPath: _controller.renderPath,
        child: content,
      ),
    );
  }
}

// Keep the label subtree and hit region mounted throughout the handoff.
class _GlassArrival extends StatefulWidget {
  const _GlassArrival({required this.controller, required this.backdrop});
  final GlassLayerController controller;
  final bool backdrop;

  @override
  State<_GlassArrival> createState() => _GlassArrivalState();
}

class _GlassArrivalState extends State<_GlassArrival> {
  final _host = GlassPresentation.instance;
  int? _painted;
  bool _listening = false;
  bool _ready = false;
  int? _tap;

  @override
  void initState() {
    super.initState();
    _existing = widget.backdrop;
    _ready = _existing && _host.shown;
    if (_ready) return;
    _listening = true;
    _host.listen(_rasterized);
    WidgetsBinding.instance.addPostFrameCallback(_checkPaint);
    unawaited(_host.displayed.then((_) => _tryPresent()));
  }

  // Hidden tabs and fully transparent fades can be laid out without
  // contributing a pixel. An offscreen frame cannot authorize a later page.
  bool get _visible {
    final box = widget.controller.layerRenderBox;
    if (box == null ||
        !box.hasSize ||
        widget.controller.latestGeometry.isEmpty) {
      return false;
    }
    final view = View.of(context);
    final screen = Offset.zero & (view.physicalSize / view.devicePixelRatio);
    final area = box.areaOnScreen;
    if (!area.overlaps(screen)) return false;
    RenderObject child = box;
    while (child.parent != null) {
      final parent = child.parent!;
      if (!parent.paintsChild(child)) return false;
      if (parent is RenderIndexedStack) {
        final index = parent.index;
        if (index == null || parent.getChildrenAsList()[index] != child) {
          return false;
        }
      }
      final clip = parent.describeApproximatePaintClip(child);
      if (clip != null &&
          !MatrixUtils.transformRect(
            parent.getTransformTo(null),
            clip,
          ).overlaps(area)) {
        return false;
      }
      child = parent;
    }
    return true;
  }

  int? _lastRaster;
  bool _existing = false;

  void _checkPaint(final Duration _) {
    if (!mounted || _ready) return;
    if (_visible) {
      _painted ??= _host.frameNumber;
      _tryPresent();
    } else {
      _existing = false;
      _painted = null;
    }
    if (!_ready) WidgetsBinding.instance.addPostFrameCallback(_checkPaint);
  }

  void _rasterized(final List<ui.FrameTiming> frames) {
    for (final frame in frames) {
      if (_lastRaster == null || frame.frameNumber > _lastRaster!) {
        _lastRaster = frame.frameNumber;
      }
    }
    _tryPresent();
  }

  void _tryPresent() {
    final target = _painted;
    if (!mounted || _ready || !_host.shown || target == null) return;
    if (!_existing &&
        target >= 0 &&
        (_lastRaster == null || _lastRaster! < target)) {
      return;
    }
    if (!_visible) {
      _painted = null;
      return;
    }
    _stop();
    setState(() => _ready = true);
  }

  void _stop() {
    if (_listening) _host.stop(_rasterized);
    _listening = false;
  }

  @override
  void dispose() {
    _stop();
    widget.controller.detachPlatformView();
    super.dispose();
  }

  @override
  Widget build(final BuildContext context) {
    final controller = widget.controller;
    return Stack(
      fit: StackFit.expand,
      children: [
        // Flutter keeps the hit-test path from pointer down. A tap begun
        // here finishes here even if UIKit becomes hittable before pointer up.
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTapDown: (final details) =>
              _tap = controller.tappableAt(details.localPosition),
          onTapCancel: () => _tap = null,
          onTapUp: (final details) {
            final id = _tap;
            _tap = null;
            if (id != null &&
                controller.tappableAt(details.localPosition) == id) {
              controller.memberFor(id)?.handleNativeTap();
            }
          },
        ),
        if (_ready)
          ExcludeSemantics(
            child: _MountedView(
              controller: controller,
              child: MoltenGlassPlatformView(controller: controller),
            ),
          ),
      ],
    );
  }
}

// A zero-opacity widget skips painting its child entirely. Submit the
// platform layer with an opacity mutator instead, so UIKit can mount it.
class _MountedView extends SingleChildRenderObjectWidget {
  const _MountedView({required this.controller, required super.child});
  final GlassLayerController controller;
  @override
  _RenderMountedView createRenderObject(final BuildContext context) =>
      _RenderMountedView(controller);
}

class _RenderMountedView extends RenderProxyBox {
  _RenderMountedView(this.controller);
  final GlassLayerController controller;

  @override
  bool get alwaysNeedsCompositing => true;

  @override
  void paint(final PaintingContext context, final Offset offset) {
    if (controller.waitingForGlass) {
      context.pushOpacity(offset, 0, super.paint);
      return;
    }
    super.paint(context, offset);
  }

  @override
  bool hitTest(
    final BoxHitTestResult result, {
    required final Offset position,
  }) {
    return !controller.waitingForGlass &&
        super.hitTest(result, position: position);
  }
}

/// Gives glass elements access to the layer they render in.
class GlassLayerScope extends InheritedWidget {
  /// Creates the scope.
  const GlassLayerScope({
    required this.controller,
    required super.child,
    super.key,
  });

  /// The layer's controller.
  final GlassLayerController controller;

  /// The nearest layer's controller, or null outside any layer.
  static GlassLayerController? maybeOf(final BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<GlassLayerScope>()
        ?.controller;
  }

  @override
  bool updateShouldNotify(final GlassLayerScope oldWidget) {
    return controller != oldWidget.controller;
  }
}

/// The `UiKitView` hosting the native glass for one layer.
class MoltenGlassPlatformView extends StatelessWidget {
  /// Creates the platform view for [controller]'s layer.
  const MoltenGlassPlatformView({required this.controller, super.key});

  /// The layer this view renders.
  final GlassLayerController controller;

  // Taps on glass are claimed at once so the native glass can animate the
  // press while the finger is down. The hit region keeps the claim to the
  // glass outlines.
  static final Set<Factory<OneSequenceGestureRecognizer>> _gestureRecognizers =
      <Factory<OneSequenceGestureRecognizer>>{
        const Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
      };

  @override
  Widget build(final BuildContext context) {
    return UiKitView(
      viewType: moltenGlassViewType,
      creationParams: controller.currentPayload,
      creationParamsCodec: const StandardMessageCodec(),
      onPlatformViewCreated: controller.attachPlatformView,
      gestureRecognizers: _gestureRecognizers,
    );
  }
}

class _GlassLayerRenderWidget extends SingleChildRenderObjectWidget {
  const _GlassLayerRenderWidget({
    required this.controller,
    required this.renderPath,
    required super.child,
  });

  final GlassLayerController controller;
  final GlassRenderPath renderPath;

  @override
  RenderGlassLayer createRenderObject(final BuildContext context) {
    return RenderGlassLayer(controller: controller, renderPath: renderPath);
  }

  @override
  void updateRenderObject(
    final BuildContext context,
    final RenderGlassLayer renderObject,
  ) {
    renderObject
      ..controller = controller
      ..renderPath = renderPath;
  }
}

/// Paints the imitation glass behind its child, and on every paint reports
/// the elements' geometry to the controller (which forwards it to the native
/// view on the native path).
class RenderGlassLayer extends RenderProxyBox
    implements GlassLayerCapture, GlassBackdropRevision {
  /// Creates the render object for a glass layer.
  RenderGlassLayer({
    required final GlassLayerController controller,
    required final GlassRenderPath renderPath,
  }) : _controller = controller,
       _renderPath = renderPath;

  GlassLayerController _controller;

  /// The layer's controller.
  GlassLayerController get controller => _controller;
  set controller(final GlassLayerController value) {
    if (identical(value, _controller)) return;
    _controller.attachLayerRenderBox(null);
    _controller = value;
    if (attached) _controller.attachLayerRenderBox(this);
    markNeedsPaint();
  }

  GlassRenderPath _renderPath;

  /// The renderer in use.
  GlassRenderPath get renderPath => _renderPath;
  set renderPath(final GlassRenderPath value) {
    if (value == _renderPath) return;
    _renderPath = value;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => true;

  /// A change in the Flutter layers submitted before this glass. Its own
  /// paint is in a separate container, so a new ink does not start a read.
  @override
  int? get backdropRevision {
    Layer? current = layer;
    if (current == null || !_canHaveBackdropMotion) return null;
    final entries = <Object>[];
    void collect(final Layer item) {
      if (item is PictureLayer) {
        if (item.picture case final picture?) entries.add(picture);
      }
      if (item is! ContainerLayer) return;
      final transform = Matrix4.identity();
      final first = item.firstChild;
      if (first != null) item.applyTransform(first, transform);
      entries.addAll(transform.storage);
      if (item is OpacityLayer) entries.add(item.alpha ?? 0);
      if (item is ClipRectLayer && item.clipRect != null) {
        entries.add(item.clipRect!);
      }
      for (Layer? child = first; child != null; child = child.nextSibling) {
        collect(child);
      }
    }

    while (current != null) {
      final parent = current.parent;
      if (parent == null) break;
      for (
        Layer? sibling = parent.firstChild;
        sibling != null && sibling != current;
        sibling = sibling.nextSibling
      ) {
        collect(sibling);
      }
      final transform = Matrix4.identity();
      parent.applyTransform(current, transform);
      entries.addAll(transform.storage);
      current = parent;
    }
    return Object.hashAll(entries);
  }

  // A picture may contain a whole paint context. Before considering its
  // revision, rule out preceding render siblings that are entirely beside
  // the glass, such as an unrelated spinner above a button.
  bool get _canHaveBackdropMotion {
    final area = areaOnScreen;
    var sawPrecedingChild = false;
    RenderObject current = this;
    while (true) {
      final parent = current.parent;
      if (parent == null) break;
      var before = true;
      var intersects = false;
      parent.visitChildren((final child) {
        if (child == current) before = false;
        if (!before || !parent.paintsChild(child)) return;
        sawPrecedingChild = true;
        if (area.overlaps(
          MatrixUtils.transformRect(
            child.getTransformTo(null),
            child.paintBounds,
          ),
        )) {
          intersects = true;
        }
      });
      if (intersects) return true;
      current = parent;
    }
    // A single-child ancestor can paint a background without siblings.
    return !sawPrecedingChild;
  }

  @override
  Rect get paintBounds {
    final body = super.paintBounds;
    var bounds = body;
    for (final member in _controller.members) {
      final shadow = member.exteriorShadow;
      if (shadow.color.a == 0) continue;
      bounds = bounds.expandToInclude(
        body
            .shift(shadow.offset)
            .inflate(shadow.blurSigma * _blurSupportSigmas),
      );
    }
    return bounds;
  }

  /// Renders the whole app's current layer tree over this layer's area and
  /// reads it back: the imitation's glass, the backdrop and the labels, as
  /// the user sees them.
  @override
  Future<GlassPixelSample?> captureFlutterPixels(final double scale) async {
    if (!attached || !hasSize || size.isEmpty) return null;
    final RenderView? view = renderView;
    if (view == null) return null;
    final ContainerLayer? viewLayer = view.layer;
    if (viewLayer is! OffsetLayer) return null;
    final double devicePixelRatio = view.configuration.devicePixelRatio;
    // Rendered alone, the layer's area would lose what its glass pulls in
    // from around it (three blur sigmas); render the surroundings too
    // and read only inside.
    final Rect physicalBounds = _wholePhysicalPixels(
      (Offset.zero & size).inflate(
        _controller.latestGeometry.fold<double>(
              GlassImitationAppearance.maximumBackdropReachOutside,
              (final reach, final member) {
                final support =
                    member.appearance.backdropReachOutside +
                    member.appearance.look.bend;
                return support > reach ? support : reach;
              },
            ) +
            (_controller.imageBackdrop?.displacement ?? 0),
      ),
      devicePixelRatio,
    );
    final transform = getTransformTo(null);
    final sample = await GlassCaptureBatch.request(
      surface: viewLayer,
      scale: scale,
      area: physicalBounds,
      isCurrent: () =>
          attached &&
          hasSize &&
          view.layer == viewLayer &&
          _controller.paintsFlutter,
      capture: (final area) async {
        final ui.Image image = sampleWithoutMotionGuard(
          () =>
              viewLayer.toImageSync(area, pixelRatio: scale / devicePixelRatio),
        );
        try {
          return await _readPixels(image, area);
        } finally {
          image.dispose();
        }
      },
    );
    if (sample == null) return null;
    return sample.inRegion(
      _layerRegionOf(sample.region, devicePixelRatio, transform),
    );
  }

  // The transform to the view is in logical pixels; the view layer's parent
  // space (what toImageSync's bounds are in) is physical pixels. The bounds
  // are grown to whole physical pixels: a capture off the pixel grid
  // rasterizes text and blur half a pixel apart from the screen.
  Rect _wholePhysicalPixels(final Rect region, final double devicePixelRatio) {
    final Rect logicalBounds = rectOnScreen(region);
    return Rect.fromLTRB(
      (logicalBounds.left * devicePixelRatio).floorToDouble(),
      (logicalBounds.top * devicePixelRatio).floorToDouble(),
      (logicalBounds.right * devicePixelRatio).ceilToDouble(),
      (logicalBounds.bottom * devicePixelRatio).ceilToDouble(),
    );
  }

  // [physicalBounds] back in this layer's own coordinates (its units too,
  // when it is drawn scaled).
  Rect _layerRegionOf(
    final Rect physicalBounds,
    final double devicePixelRatio,
    final Matrix4 transform,
  ) {
    return MatrixUtils.inverseTransformRect(
      transform,
      Rect.fromLTRB(
        physicalBounds.left / devicePixelRatio,
        physicalBounds.top / devicePixelRatio,
        physicalBounds.right / devicePixelRatio,
        physicalBounds.bottom / devicePixelRatio,
      ),
    );
  }

  Future<GlassPixelSample?> _readPixels(
    final ui.Image image,
    final Rect region,
  ) async {
    final ByteData? bytes = await image.toByteData();
    if (bytes == null) return null;
    return GlassPixelSample(
      region: region,
      scale: image.width / region.width,
      scaleY: image.height / region.height,
      width: image.width,
      height: image.height,
      rgba: bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
    );
  }

  @override
  void attach(final PipelineOwner owner) {
    super.attach(owner);
    _controller.attachLayerRenderBox(this);
  }

  @override
  void detach() {
    _controller.attachLayerRenderBox(null);
    super.detach();
  }

  @override
  void paint(final PaintingContext context, final Offset offset) {
    final container = layer ?? OffsetLayer();
    layer = container;
    context.pushLayer(container, _paintMaterialAndContent, offset);
  }

  void _paintMaterialAndContent(
    final PaintingContext context,
    final Offset offset,
  ) {
    final List<GlassMemberGeometry> geometry = _controller.collectGeometry(
      this,
    );
    _controller.didPaintGeometry(geometry);
    if (!_controller.paintsFlutter) {
      GlassImitationPainter.paintAppleAdjustments(
        context,
        offset,
        geometry,
        _controller.containerSpacing,
        above: false,
      );
    } else {
      GlassImitationPainter.paintLayer(
        darkRim: _controller.darkRim,
        context: context,
        offset: offset,
        members: geometry,
        overlayFor: (final int identifier) {
          final plan = _controller.memberFor(identifier)!.legibilityState.plan;
          return plan.overlayColor.withValues(alpha: plan.overlayOpacity);
        },
        mergeSpacing: _controller.containerSpacing,
      );
    }
    super.paint(context, offset);
  }
}

class _MoltenGlassHitRegion extends SingleChildRenderObjectWidget {
  const _MoltenGlassHitRegion({required this.controller, required super.child});

  final GlassLayerController controller;

  @override
  RenderObject createRenderObject(final BuildContext context) {
    return _RenderMoltenGlassHitRegion(controller);
  }

  @override
  void updateRenderObject(
    final BuildContext context,
    final _RenderMoltenGlassHitRegion renderObject,
  ) {
    renderObject.controller = controller;
  }
}

/// Lets pointer events reach the platform view only on glass that owns its
/// touches, so the gaps between elements stay usable by what's behind.
class _RenderMoltenGlassHitRegion extends RenderProxyBox {
  _RenderMoltenGlassHitRegion(this.controller);

  GlassLayerController controller;

  @override
  bool hitTest(
    final BoxHitTestResult result, {
    required final Offset position,
  }) {
    if (!controller.isTappableAt(position)) return false;
    return super.hitTest(result, position: position);
  }
}

class _SkipTappableGlass extends SingleChildRenderObjectWidget {
  const _SkipTappableGlass({required this.controller, required super.child});

  final GlassLayerController controller;

  @override
  RenderObject createRenderObject(final BuildContext context) {
    return _RenderSkipTappableGlass(controller);
  }

  @override
  void updateRenderObject(
    final BuildContext context,
    final _RenderSkipTappableGlass renderObject,
  ) {
    renderObject.controller = controller;
  }
}

/// The layer's child is hit-tested before the platform view under it. On a
/// tappable glass outline the child gives the touch up, so an opaque widget
/// around the glass (a colored container, a hit-opaque detector) can't keep it
/// from the native view.
class _RenderSkipTappableGlass extends RenderProxyBox {
  _RenderSkipTappableGlass(this.controller);
  @override
  void paint(final PaintingContext context, final Offset offset) {
    if (!controller.paintsFlutter) {
      GlassImitationPainter.paintAppleAdjustments(
        context,
        offset,
        controller.latestGeometry,
        controller.containerSpacing,
        above: true,
      );
    }
    if (!controller.paintsFlutter && controller.containerSpacing != null) {
      GlassImitationPainter.paintNativeBackings(
        context.canvas,
        offset,
        controller.latestGeometry,
        controller.containerSpacing!,
        (final id) => controller.memberFor(id)!.backingColor,
      );
    }
    super.paint(context, offset);
  }

  GlassLayerController controller;

  @override
  bool hitTest(
    final BoxHitTestResult result, {
    required final Offset position,
  }) {
    if (controller.isTappableAt(position)) return false;
    return super.hitTest(result, position: position);
  }
}
