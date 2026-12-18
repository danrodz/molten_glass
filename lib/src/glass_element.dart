import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'glass_layer.dart';
import 'glass_layer_controller.dart';
import 'glass_member_geometry.dart';
import 'glass_shape.dart';
import 'glass_style.dart';
import 'legibility/glyph_collection.dart';
import 'legibility/legibility_math.dart';
import 'legibility/legibility_state.dart';
import 'platform/molten_glass_accessibility.dart';

// Quick to grow under the finger, slower to settle back with a spring:
// close to Apple's interactive glass in the simulator recordings, compared
// by eye rather than measured.
const Duration _pressInDuration = Duration(milliseconds: 110);
const Duration _pressOutDuration = Duration(milliseconds: 420);

/// The one implementation behind [GlassSurface] and [GlassButton]: a glass
/// element that registers with the nearest [GlassLayer] (making its own when
/// there is none) and owns the press animation.
class GlassElement extends StatefulWidget {
  /// Creates a glass element.
  const GlassElement({
    required this.child,
    required this.shape,
    required this.style,
    required this.tint,
    required this.interactive,
    required this.renderMode,
    this.onTap,
    this.enabled = true,
    this.adaptiveLegibility = true,
    this.foregroundColor,
    this.unmanagedForeground,
    super.key,
  });

  /// Content drawn on top of the glass.
  final Widget child;

  /// The glass outline.
  final GlassShape shape;

  /// Regular or clear glass.
  final GlassStyle style;

  /// Glass tint, or null for untinted glass.
  final Color? tint;

  /// Whether the glass reacts to touch.
  final bool interactive;

  /// Renderer used when this element makes its own layer.
  final GlassRenderMode renderMode;

  /// Called on a completed tap. Null for elements that aren't buttons.
  final VoidCallback? onTap;

  /// False for a disabled button: the label is dimmed, within the
  /// legibility target for disabled controls.
  final bool enabled;

  /// Whether the legibility layer picks the label color and dims or lifts
  /// the glass under it from what is actually behind.
  final bool adaptiveLegibility;

  /// The developer's label color. With [adaptiveLegibility] it stays, and
  /// only the overlay adapts to it.
  final Color? foregroundColor;

  /// The label color used when [adaptiveLegibility] is off and
  /// [foregroundColor] is null. Null leaves the inherited color.
  final Color? unmanagedForeground;

  /// Whether touches on this element belong to the glass (and, on iOS 26, to
  /// the native view) rather than to [child].
  bool get ownsTouches => interactive || onTap != null;

  @override
  State<GlassElement> createState() => _GlassElementState();
}

class _GlassElementState extends State<GlassElement>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pressController = AnimationController(
    vsync: this,
    duration: _pressInDuration,
    reverseDuration: _pressOutDuration,
  );
  final ValueNotifier<GlassLegibilityState> _legibility =
      ValueNotifier<GlassLegibilityState>(GlassLegibilityState.initial);
  late final Animation<double> _pressProgress = CurvedAnimation(
    parent: _pressController,
    curve: Curves.easeOut,
    reverseCurve: Curves.elasticIn,
  );

  @override
  void didUpdateWidget(GlassElement oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Presses animate only on interactive glass, so a press in progress ends
    // the moment the element stops being interactive.
    if (!widget.interactive) _pressController.value = 0;
  }

  @override
  void dispose() {
    _pressController.dispose();
    _legibility.dispose();
    super.dispose();
  }

  void _setPressed(bool pressed) {
    if (!pressed) {
      _pressController.reverse();
      return;
    }
    if (!widget.interactive) return;
    _pressController.forward();
  }

  @override
  Widget build(BuildContext context) {
    final Widget element = _GlassElementBody(
      element: widget,
      pressProgress: _pressProgress,
      onPressChanged: _setPressed,
      legibility: _legibility,
    );
    if (GlassLayerScope.maybeOf(context) != null) return element;
    return GlassLayer(renderMode: widget.renderMode, child: element);
  }
}

class _GlassElementBody extends StatelessWidget {
  const _GlassElementBody({
    required this.element,
    required this.pressProgress,
    required this.onPressChanged,
    required this.legibility,
  });

  final GlassElement element;
  final Animation<double> pressProgress;
  final ValueChanged<bool> onPressChanged;
  final ValueNotifier<GlassLegibilityState> legibility;

  Widget _withLabelColor(Widget child, Color? foreground, double opacity) {
    Widget labeled = child;
    if (foreground != null) {
      labeled = DefaultTextStyle.merge(
        style: TextStyle(color: foreground),
        child: IconTheme.merge(
          data: IconThemeData(color: foreground),
          child: labeled,
        ),
      );
    }
    if (opacity >= 1) return labeled;
    return Opacity(opacity: opacity, child: labeled);
  }

  Widget _buildLabel() {
    if (!element.adaptiveLegibility) {
      final double opacity = element.enabled ? 1 : minimumDisabledLabelOpacity;
      return _withLabelColor(
        element.child,
        element.foregroundColor ?? element.unmanagedForeground,
        opacity,
      );
    }
    return ValueListenableBuilder<GlassLegibilityState>(
      valueListenable: legibility,
      child: element.child,
      builder:
          (BuildContext context, GlassLegibilityState state, Widget? child) {
            return _withLabelColor(
              child!,
              element.foregroundColor ?? state.plan.foreground,
              state.labelOpacity,
            );
          },
    );
  }

  @override
  Widget build(BuildContext context) {
    final GlassLayerController controller = GlassLayerScope.maybeOf(context)!;
    final bool highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final Brightness platformBrightness =
        MediaQuery.maybePlatformBrightnessOf(context) ?? Brightness.light;
    return ValueListenableBuilder<bool>(
      valueListenable: MoltenGlassAccessibility.reduceTransparency,
      builder: (BuildContext context, bool reduceTransparency, Widget? _) {
        final GlassLegibilityRequest? request = element.adaptiveLegibility
            ? GlassLegibilityRequest(
                fixedForeground: element.foregroundColor,
                highContrast: highContrast,
                reduceTransparency: reduceTransparency,
                disabled: !element.enabled,
                platformBrightness: platformBrightness,
              )
            : null;
        return _buildMember(controller, request);
      },
    );
  }

  // Glass that owns its touches keeps them from the label; on the imitation
  // Flutter also handles the press and the tap (on iOS 26 the native view
  // does).
  Widget _withTouchHandling(GlassLayerController controller, Widget label) {
    if (!element.ownsTouches) return label;
    final Widget ignoringLabel = IgnorePointer(child: label);
    if (controller.renderPath != GlassRenderPath.imitation) {
      return ignoringLabel;
    }
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (PointerDownEvent _) => onPressChanged(true),
      onPointerUp: (PointerUpEvent _) => onPressChanged(false),
      onPointerCancel: (PointerCancelEvent _) => onPressChanged(false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: element.onTap,
        child: ignoringLabel,
      ),
    );
  }

  Widget _buildMember(
    GlassLayerController controller,
    GlassLegibilityRequest? request,
  ) {
    return AnimatedBuilder(
      animation: pressProgress,
      child: _withTouchHandling(controller, _buildLabel()),
      builder: (BuildContext context, Widget? child) {
        return GlassMemberRenderWidget(
          controller: controller,
          shape: element.shape,
          style: element.style,
          tint: element.tint,
          interactive: element.interactive,
          tappable: element.ownsTouches,
          pressProgress: pressProgress.value,
          onNativePressChanged: onPressChanged,
          onNativeTap: element.onTap,
          legibility: legibility,
          legibilityRequest: request,
          child: child,
        );
      },
    );
  }
}

/// Registers its render box with a [GlassLayerController] as one glass
/// element.
class GlassMemberRenderWidget extends SingleChildRenderObjectWidget {
  /// Creates the render widget for one glass element.
  const GlassMemberRenderWidget({
    required this.controller,
    required this.shape,
    required this.style,
    required this.tint,
    required this.interactive,
    required this.tappable,
    required this.pressProgress,
    required this.onNativePressChanged,
    required this.onNativeTap,
    this.legibility,
    this.legibilityRequest,
    super.child,
    super.key,
  });

  /// The layer this element renders in.
  final GlassLayerController controller;

  /// The glass outline.
  final GlassShape shape;

  /// Regular or clear glass.
  final GlassStyle style;

  /// Glass tint.
  final Color? tint;

  /// Whether the glass reacts to touch.
  final bool interactive;

  /// Whether touches belong to the glass.
  final bool tappable;

  /// Press animation progress, 0 to 1.
  final double pressProgress;

  /// Native press events.
  final ValueChanged<bool> onNativePressChanged;

  /// Native taps.
  final VoidCallback? onNativeTap;

  /// Where the legibility layer's decision lives (written by the layer,
  /// read for the overlay). Null when the element doesn't adapt.
  final ValueNotifier<GlassLegibilityState>? legibility;

  /// What the element asks the legibility layer for. Null turns it off.
  final GlassLegibilityRequest? legibilityRequest;

  @override
  RenderGlassMember createRenderObject(BuildContext context) {
    return RenderGlassMember(
        controller: controller,
        shape: shape,
        style: style,
        tint: tint,
        interactive: interactive,
        tappable: tappable,
        pressProgress: pressProgress,
      )
      ..onNativePressChanged = onNativePressChanged
      ..onNativeTap = onNativeTap
      ..legibility = legibility
      ..legibilityRequest = legibilityRequest;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    RenderGlassMember renderObject,
  ) {
    renderObject
      ..controller = controller
      ..shape = shape
      ..style = style
      ..tint = tint
      ..interactive = interactive
      ..tappable = tappable
      ..pressProgress = pressProgress
      ..onNativePressChanged = onNativePressChanged
      ..onNativeTap = onNativeTap
      ..legibility = legibility
      ..legibilityRequest = legibilityRequest;
  }
}

/// One glass element's render box. Draws its child (grown while pressed)
/// and the legibility overlay under it; the glass itself is drawn by the
/// layer behind it.
class RenderGlassMember extends RenderProxyBox implements GlassLayerMember {
  /// Creates the render box for one glass element.
  RenderGlassMember({
    required GlassLayerController controller,
    required GlassShape shape,
    required GlassStyle style,
    required Color? tint,
    required bool interactive,
    required bool tappable,
    required double pressProgress,
  }) : _controller = controller,
       _shape = shape,
       _style = style,
       _tint = tint,
       _interactive = interactive,
       _tappable = tappable,
       _pressProgress = pressProgress;

  int? _identifier;

  ValueNotifier<GlassLegibilityState>? _legibility;

  /// Where the legibility decision for this element is kept.
  ValueNotifier<GlassLegibilityState>? get legibility => _legibility;
  set legibility(ValueNotifier<GlassLegibilityState>? value) {
    if (identical(value, _legibility)) return;
    if (attached) _legibility?.removeListener(markNeedsPaint);
    _legibility = value;
    if (attached) _legibility?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  GlassLegibilityRequest? _legibilityRequest;

  @override
  GlassLegibilityRequest? get legibilityRequest => _legibilityRequest;
  set legibilityRequest(GlassLegibilityRequest? value) {
    if (value == _legibilityRequest) return;
    _legibilityRequest = value;
    if (value == null) _legibility?.value = GlassLegibilityState.initial;
    _controller.markLayerNeedsPaint();
    _controller.legibilityRequestChanged();
  }

  @override
  GlassLegibilityState get legibilityState =>
      _legibility?.value ?? GlassLegibilityState.initial;

  // While pressed or springing back the content is moving; a sample
  // captured a frame earlier would plan for where the label was. The plan
  // waits until it is at rest (the release spring dips below zero, so any
  // non-zero progress counts).
  @override
  bool get isLegibilityHeld => _pressProgress != 0;

  @override
  void applyLegibility(GlassLegibilityState state) {
    final ValueNotifier<GlassLegibilityState>? notifier = _legibility;
    if (notifier == null || _legibilityRequest == null) return;
    notifier.value = state;
  }

  @override
  List<GlassGlyph> glyphsIn(RenderBox layerBox) {
    return collectGlyphs(
      this,
      layerBox,
      isNestedGlass: (RenderObject node) => node is RenderGlassMember,
    );
  }

  /// Native press events, routed here by the layer.
  ValueChanged<bool>? onNativePressChanged;

  /// Native taps, routed here by the layer.
  VoidCallback? onNativeTap;

  GlassLayerController _controller;

  /// The layer this element renders in.
  GlassLayerController get controller => _controller;
  set controller(GlassLayerController value) {
    if (identical(value, _controller)) return;
    _unregister();
    _controller = value;
    if (attached) _register();
  }

  GlassShape _shape;

  /// The glass outline.
  GlassShape get shape => _shape;
  set shape(GlassShape value) {
    if (value == _shape) return;
    _shape = value;
    _controller.markLayerNeedsPaint();
  }

  GlassStyle _style;

  /// Regular or clear glass.
  GlassStyle get style => _style;
  set style(GlassStyle value) {
    if (value == _style) return;
    _style = value;
    _controller.markLayerNeedsPaint();
  }

  Color? _tint;

  /// Glass tint.
  Color? get tint => _tint;
  set tint(Color? value) {
    if (value == _tint) return;
    _tint = value;
    _controller.markLayerNeedsPaint();
  }

  bool _interactive;

  /// Whether the glass reacts to touch.
  bool get interactive => _interactive;
  set interactive(bool value) {
    if (value == _interactive) return;
    _interactive = value;
    _controller.markLayerNeedsPaint();
  }

  bool _tappable;

  /// Whether touches belong to the glass.
  bool get tappable => _tappable;
  set tappable(bool value) {
    if (value == _tappable) return;
    _tappable = value;
    _controller.markLayerNeedsPaint();
  }

  double _pressProgress;

  /// Press animation progress, 0 to 1.
  double get pressProgress => _pressProgress;
  set pressProgress(double value) {
    if (value == _pressProgress) return;
    _pressProgress = value;
    markNeedsPaint();
    _controller.markLayerNeedsPaint();
  }

  void _register() {
    _identifier = _controller.registerMember(this);
  }

  void _unregister() {
    final int? identifier = _identifier;
    if (identifier == null) return;
    _controller.unregisterMember(identifier);
    _identifier = null;
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _legibility?.addListener(markNeedsPaint);
    _register();
  }

  @override
  void detach() {
    _legibility?.removeListener(markNeedsPaint);
    _unregister();
    super.detach();
  }

  @override
  GlassMemberGeometry? geometryIn(RenderBox layerBox, int identifier) {
    if (!hasSize) return null;
    final _PathToLayer? path = _inspectPathToLayer(layerBox);
    if (path == null) return null;
    final Rect bounds = MatrixUtils.transformRect(
      getTransformTo(layerBox),
      Offset.zero & size,
    );
    final Rect? clip = path.clip;
    if (clip != null && !clip.overlaps(bounds)) return null;
    return GlassMemberGeometry(
      identifier: identifier,
      bounds: bounds,
      shape: _shape,
      style: _style,
      tint: _tint,
      interactive: _interactive,
      tappable: _tappable,
      pressProgress: _pressProgress,
      visibleClip: _partialClip(clip, bounds),
    );
  }

  @override
  bool isBehindRepaintBoundary(RenderBox layerBox) {
    return _inspectPathToLayer(layerBox)?.crossesRepaintBoundary ?? false;
  }

  /// Walks up from this element to [layerBox], collecting the clips applied
  /// on the way (in layer coordinates) and whether a repaint boundary sits in
  /// between. Null when this element isn't below [layerBox].
  _PathToLayer? _inspectPathToLayer(RenderBox layerBox) {
    Rect? clip;
    bool crossesRepaintBoundary = false;
    RenderObject child = this;
    RenderObject? ancestor = parent;
    while (ancestor != null && !identical(ancestor, layerBox)) {
      if (ancestor.isRepaintBoundary) crossesRepaintBoundary = true;
      final Rect? ancestorClip = ancestor.describeApproximatePaintClip(child);
      if (ancestorClip != null) {
        final Rect clipInLayer = MatrixUtils.transformRect(
          ancestor.getTransformTo(layerBox),
          ancestorClip,
        );
        clip = clip?.intersect(clipInLayer) ?? clipInLayer;
      }
      child = ancestor;
      ancestor = ancestor.parent;
    }
    if (ancestor == null) return null;
    return _PathToLayer(
      clip: clip,
      crossesRepaintBoundary: crossesRepaintBoundary,
    );
  }

  static Rect? _partialClip(Rect? clip, Rect bounds) {
    if (clip == null) return null;
    if (clip.intersect(bounds) == bounds) return null;
    return clip;
  }

  @override
  void handleNativePressChanged(bool pressed) {
    onNativePressChanged?.call(pressed);
  }

  @override
  void handleNativeTap() {
    onNativeTap?.call();
  }

  /// How the content is grown while pressed (around its center), or null at
  /// rest. Reported through [applyPaintTransform] and used for hit testing,
  /// so everything that measures the content (the legibility layer's glyph
  /// boxes included) sees it where it is drawn.
  Matrix4? get _pressTransform {
    if (_pressProgress == 0) return null;
    final double scale = glassPressedScale(_pressProgress);
    final Offset center = size.center(Offset.zero);
    return Matrix4.diagonal3Values(scale, scale, 1)..setTranslationRaw(
      center.dx - scale * center.dx,
      center.dy - scale * center.dy,
      0,
    );
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    super.applyPaintTransform(child, transform);
    final Matrix4? press = _pressTransform;
    if (press != null) transform.multiply(press);
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    final Matrix4? press = _pressTransform;
    if (press == null) {
      return super.hitTestChildren(result, position: position);
    }
    return result.addWithPaintTransform(
      transform: press,
      position: position,
      hitTest: (BoxHitTestResult result, Offset transformed) {
        return super.hitTestChildren(result, position: transformed);
      },
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final Matrix4? press = _pressTransform;
    if (press == null) {
      _paintWithLegibilityOverlay(context, offset);
      return;
    }
    context.pushTransform(
      needsCompositing,
      offset,
      press,
      _paintWithLegibilityOverlay,
    );
  }

  /// The legibility overlay sits under the label and over the glass (over
  /// the imitation's paint, over the native view on iOS 26), inside the
  /// element's outline.
  void _paintWithLegibilityOverlay(PaintingContext context, Offset offset) {
    final GlassLegibilityState state = legibilityState;
    if (_legibilityRequest != null && state.plan.overlayOpacity > 0) {
      context.canvas.drawRRect(
        _shape.toRoundedRectangle(offset & size),
        Paint()
          ..color = state.plan.overlayColor.withValues(
            alpha: state.plan.overlayOpacity,
          ),
      );
    }
    super.paint(context, offset);
  }
}

/// What lies between a glass element and its layer.
class _PathToLayer {
  const _PathToLayer({
    required this.clip,
    required this.crossesRepaintBoundary,
  });

  /// Every clip on the way, intersected, in layer coordinates.
  final Rect? clip;

  /// Whether the element can move without its layer repainting.
  final bool crossesRepaintBoundary;
}
