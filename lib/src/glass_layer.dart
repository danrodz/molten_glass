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
import 'imitation/glass_imitation_appearance.dart';
import 'imitation/glass_imitation_painter.dart';
import 'render_box_on_screen.dart';
import 'platform/molten_glass_support.dart';
import 'platform/glass_channel_protocol.dart';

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
    this.renderMode = GlassRenderMode.automatic,
    super.key,
  });

  /// The content, containing the glass elements.
  final Widget child;

  /// Distance at which elements start merging, as in
  /// `UIGlassContainerEffect.spacing`. Null keeps them independent.
  final double? containerSpacing;

  /// Which renderer to use.
  final GlassRenderMode renderMode;

  @override
  State<GlassLayer> createState() => _GlassLayerState();
}

class _GlassLayerState extends State<GlassLayer> with WidgetsBindingObserver {
  late final GlassLayerController _controller = GlassLayerController(
    renderPath: MoltenGlassSupport.resolveRenderPath(widget.renderMode),
    containerSpacing: widget.containerSpacing,
  );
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
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _updateSamplingAllowed();
  }

  // Any of these routes moving in or being covered changes whether the glass
  // is seen as it is; without a listener on an outer route, a transition
  // that ends there would leave sampling off for good.
  void _watchRoutes(List<ModalRoute<Object?>> routes) {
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

  static bool _isRouteSeenAsItIs(ModalRoute<Object?> route) {
    if (!route.isCurrent) return false;
    final AnimationStatus? entering = route.animation?.status;
    if (entering != null && entering != AnimationStatus.completed) {
      return false;
    }
    final AnimationStatus? covering = route.secondaryAnimation?.status;
    return covering == null || covering == AnimationStatus.dismissed;
  }

  @override
  void didUpdateWidget(GlassLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _controller.containerSpacing = widget.containerSpacing;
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
  Widget build(BuildContext context) {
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
              child: MoltenGlassPlatformView(controller: _controller),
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
  static GlassLayerController? maybeOf(BuildContext context) {
    return context
        .dependOnInheritedWidgetOfExactType<GlassLayerScope>()
        ?.controller;
  }

  @override
  bool updateShouldNotify(GlassLayerScope oldWidget) {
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
        Factory<OneSequenceGestureRecognizer>(EagerGestureRecognizer.new),
      };

  @override
  Widget build(BuildContext context) {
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
  RenderGlassLayer createRenderObject(BuildContext context) {
    return RenderGlassLayer(controller: controller, renderPath: renderPath);
  }

  @override
  void updateRenderObject(BuildContext context, RenderGlassLayer renderObject) {
    renderObject
      ..controller = controller
      ..renderPath = renderPath;
  }
}

/// Paints the imitation glass behind its child, and on every paint reports
/// the elements' geometry to the controller (which forwards it to the native
/// view on the native path).
class RenderGlassLayer extends RenderProxyBox implements GlassLayerCapture {
  /// Creates the render object for a glass layer.
  RenderGlassLayer({
    required GlassLayerController controller,
    required GlassRenderPath renderPath,
  }) : _controller = controller,
       _renderPath = renderPath;

  GlassLayerController _controller;

  /// The layer's controller.
  GlassLayerController get controller => _controller;
  set controller(GlassLayerController value) {
    if (identical(value, _controller)) return;
    _controller.attachLayerRenderBox(null);
    _controller = value;
    if (attached) _controller.attachLayerRenderBox(this);
    markNeedsPaint();
  }

  GlassRenderPath _renderPath;

  /// The renderer in use.
  GlassRenderPath get renderPath => _renderPath;
  set renderPath(GlassRenderPath value) {
    if (value == _renderPath) return;
    _renderPath = value;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => _renderPath == GlassRenderPath.imitation;

  /// Renders the whole app's current layer tree over this layer's area and
  /// reads it back: the imitation's glass, the backdrop and the labels, as
  /// the user sees them.
  @override
  Future<GlassPixelSample?> captureFlutterPixels(double scale) async {
    if (!attached || !hasSize || size.isEmpty) return null;
    final RenderView? view = _renderView();
    if (view == null) return null;
    final ContainerLayer? viewLayer = view.layer;
    if (viewLayer is! OffsetLayer) return null;
    final double devicePixelRatio = view.configuration.devicePixelRatio;
    // Rendered alone, the layer's area would lose what its glass pulls in
    // from around it (the edge band, the blur); render the surroundings too
    // and read only inside.
    final Rect physicalBounds = _wholePhysicalPixels(
      (Offset.zero & size).inflate(
        GlassImitationAppearance.maximumBackdropReachOutside,
      ),
      devicePixelRatio,
    );
    final ui.Image image = viewLayer.toImageSync(
      physicalBounds,
      pixelRatio: scale / devicePixelRatio,
    );
    try {
      return await _readPixels(
        image,
        _layerRegionOf(physicalBounds, devicePixelRatio),
      );
    } finally {
      image.dispose();
    }
  }

  RenderView? _renderView() {
    RenderObject topmost = this;
    while (topmost.parent != null) {
      topmost = topmost.parent!;
    }
    if (topmost is! RenderView) return null;
    return topmost;
  }

  // The transform to the view is in logical pixels; the view layer's parent
  // space (what toImageSync's bounds are in) is physical pixels. The bounds
  // are grown to whole physical pixels: a capture off the pixel grid
  // rasterizes text and blur half a pixel apart from the screen.
  Rect _wholePhysicalPixels(Rect region, double devicePixelRatio) {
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
  Rect _layerRegionOf(Rect physicalBounds, double devicePixelRatio) {
    return rectFromScreen(
      Rect.fromLTRB(
        physicalBounds.left / devicePixelRatio,
        physicalBounds.top / devicePixelRatio,
        physicalBounds.right / devicePixelRatio,
        physicalBounds.bottom / devicePixelRatio,
      ),
    );
  }

  Future<GlassPixelSample?> _readPixels(ui.Image image, Rect region) async {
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
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _controller.attachLayerRenderBox(this);
  }

  @override
  void detach() {
    _controller.attachLayerRenderBox(null);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final List<GlassMemberGeometry> geometry = _controller.collectGeometry(
      this,
    );
    _controller.didPaintGeometry(geometry);
    if (_renderPath == GlassRenderPath.imitation) {
      GlassImitationPainter.paintLayer(
        context: context,
        offset: offset,
        members: geometry,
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
  RenderObject createRenderObject(BuildContext context) {
    return _RenderMoltenGlassHitRegion(controller);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderMoltenGlassHitRegion renderObject,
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
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!controller.isTappableAt(position)) return false;
    return super.hitTest(result, position: position);
  }
}

class _SkipTappableGlass extends SingleChildRenderObjectWidget {
  const _SkipTappableGlass({required this.controller, required super.child});

  final GlassLayerController controller;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _RenderSkipTappableGlass(controller);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSkipTappableGlass renderObject,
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

  GlassLayerController controller;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (controller.isTappableAt(position)) return false;
    return super.hitTest(result, position: position);
  }
}
