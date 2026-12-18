import 'dart:ui' as ui show Brightness;

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'color_math.dart';
import 'glass_layer.dart';
import 'glass_layer_controller.dart';
import 'glass_member_geometry.dart';
import 'glass_shape.dart';
import 'glass_look.dart';
import 'glass_style.dart';
import 'imitation/glass_imitation_appearance.dart';
import 'legibility/glyph_collection.dart';
import 'legibility/legibility_math.dart';
import 'legibility/legibility_state.dart';
import 'legibility/word_film.dart';
import 'platform/molten_glass_accessibility.dart';
import 'platform/molten_glass_support.dart';

// Quick to grow under the finger, slower to settle back with a spring.
const Duration _pressInDuration = Duration(milliseconds: 110);
const Duration _pressOutDuration = Duration(milliseconds: 420);

// The heights of a compact control, a 44 or 48 point button, whose backing
// grows in place under the word once it has drawn without its opening coat.
const double _compactFilmMinimumSide = 44;

// The message is the same for every look, so it's said once a run: a set
// of the looks it was said for would grow with every frame of an animated one.
bool _saidRimUnused = false;
const String _rimUnusedMessage =
    'molten_glass: rimLight, rimShade, rimMiddle and rimFade are drawn where '
    'pieces join; a piece on its own with backdropRim takes its rim from '
    'what is behind it. Set backdropRim: false to draw them there too.';
final Set<(GlassStyle, GlassStyle)> _saidStyleOverrides =
    <(GlassStyle, GlassStyle)>{};
const String _askedSlot = '{asked}';
const String _drawnSlot = '{drawn}';
const String _styleOverriddenMessage =
    'molten_glass: a piece asks for {asked} glass and a GlassLook.scope around '
    'it draws {drawn}. Pass a look to the piece, or leave its style out.';
const double _compactFilmMaximumSide = 48;

/// The one implementation behind [GlassSurface] and [GlassButton]: a glass
/// element that registers with the nearest [GlassLayer] (making its own when
/// there is none) and owns the press animation.
class GlassElement extends StatefulWidget {
  /// Creates a glass element.
  const GlassElement({
    required this.child,
    required this.shape,
    required this.style,
    this.look,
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

  /// Optional override of inherited defaults.
  final GlassLook? look;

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
  bool _warnedAboutApple = false;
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
  void didUpdateWidget(final GlassElement oldWidget) {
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

  void _setPressed(final bool pressed) {
    if (!pressed) {
      _pressController.reverse();
      return;
    }
    if (!widget.interactive) return;
    _pressController.forward();
  }

  @override
  Widget build(final BuildContext context) {
    assert(() {
      final target = widget.look ?? GlassLook.maybeOf(context);
      final renderer =
          GlassLayerScope.maybeOf(context)?.renderPath ??
          MoltenGlassSupport.resolveRenderPath(widget.renderMode);
      if (!_warnedAboutApple &&
          target != null &&
          renderer == GlassRenderPath.native &&
          target != GlassLook.forStyle(target.style)) {
        _warnedAboutApple = true;
        const warning =
            'molten_glass: custom settings around Apple glass are experimental. '
            'Blur can only be added. UIKit owns bend strength, bend width, reflections and press growth. '
            'Tint is capped at full opacity. Use GlassRenderMode.flutter for the complete look.';
        debugPrint(warning);
      }
      return true;
    }());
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

  Widget _withLabelColor(
    final Widget child,
    final Color? foreground,
    final double opacity,
  ) {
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

  Widget _buildLabel(final GlassLegibilityRequest? request) {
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
          (
            final BuildContext context,
            final GlassLegibilityState state,
            final Widget? child,
          ) {
            final GlassLegibilityState shown =
                identical(state, GlassLegibilityState.initial)
                ? request!.opening
                : state;
            return _withLabelColor(
              child!,
              _visibleInk(context, request!, shown.plan.foreground),
              shown.labelOpacity,
            );
          },
    );
  }

  Color _visibleInk(
    final BuildContext context,
    final GlassLegibilityRequest request,
    final Color selected,
  ) {
    final ink = request.fixedForeground ?? selected;
    if (!request.highContrast || element.foregroundColor != null) return ink;
    // Restore inherited ink lost to a translucent enclosing control. An
    // app fade above the group and a child's own colors remain untouched.
    double transmission = 1;
    context.visitAncestorElements((final element) {
      final widget = element.widget;
      if (widget is GlassLayerScope) return false;
      if (widget is Opacity) transmission *= widget.opacity;
      return true;
    });
    if (transmission <= 0 || transmission >= 1) return ink;
    return ink.withValues(alpha: (ink.a / transmission).clamp(0, 1));
  }

  @override
  Widget build(final BuildContext context) {
    final GlassLayerController controller = GlassLayerScope.maybeOf(context)!;
    final bool highContrast = MediaQuery.maybeHighContrastOf(context) ?? false;
    final ui.Brightness platformBrightness =
        MediaQuery.maybePlatformBrightnessOf(context) ?? ui.Brightness.light;
    return ValueListenableBuilder<bool>(
      valueListenable: MoltenGlassAccessibility.reduceTransparency,
      builder:
          (
            final BuildContext context,
            final bool reduceTransparency,
            Widget? _,
          ) {
            final GlassLegibilityRequest? request = element.adaptiveLegibility
                ? GlassLegibilityRequest(
                    fixedForeground:
                        element.foregroundColor ??
                        foregroundForTint(
                          tintAtLookStrength(
                            element.tint,
                            (element.look ??
                                    GlassLook.maybeOf(context) ??
                                    GlassLook.forStyle(element.style))
                                .bounded,
                          ),
                        ),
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
  Widget _withTouchHandling(
    final GlassLayerController controller,
    final Widget label,
  ) {
    if (!element.ownsTouches) return label;
    final Widget ignoringLabel = IgnorePointer(child: label);
    if (controller.renderPath != GlassRenderPath.flutter) {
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

  void _sayRimUnused(final GlassLook look) {
    if (!kDebugMode || !rimSettingsUnusedAlone(look)) return;
    if (_saidRimUnused) return;
    _saidRimUnused = true;
    debugPrint(_rimUnusedMessage);
  }

  // A style asked for and then replaced by a look around it would do nothing
  // in silence: a debug build says it, once for each kind of override.
  void _sayStyleOverridden(final GlassLook? override) {
    if (!kDebugMode ||
        element.look != null ||
        override == null ||
        override.style == element.style ||
        element.style == GlassStyle.regular) {
      return;
    }
    if (!_saidStyleOverrides.add((element.style, override.style))) return;
    debugPrint(
      _styleOverriddenMessage
          .replaceAll(_askedSlot, element.style.name)
          .replaceAll(_drawnSlot, override.style.name),
    );
  }

  Widget _buildMember(
    final GlassLayerController controller,
    final GlassLegibilityRequest? request,
  ) {
    return AnimatedBuilder(
      animation: pressProgress,
      child: _withTouchHandling(controller, _buildLabel(request)),
      builder: (final BuildContext context, final Widget? child) {
        final override = element.look ?? GlassLook.maybeOf(context);
        _sayStyleOverridden(override);
        _sayRimUnused(override ?? GlassLook.forStyle(element.style));
        final target = (override ?? GlassLook.forStyle(element.style))
            .forBrightness(
              MediaQuery.maybePlatformBrightnessOf(context) ??
                  ui.Brightness.light,
            )
            .bounded;
        const duration = Duration(milliseconds: 220);
        const paletteChange = Duration(milliseconds: 300);
        final transition = target.rimBrightness == null
            ? duration
            : paletteChange;
        return TweenAnimationBuilder<GlassLook>(
          duration:
              override == null ||
                  (MediaQuery.maybeOf(context)?.disableAnimations ?? false)
              ? Duration.zero
              : transition,
          tween: GlassLookTween(target: target),
          child: child,
          builder: (final context, final look, final child) {
            return GlassMemberRenderWidget(
              controller: controller,
              shape: element.shape,
              style: look.style,
              look: look,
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
      },
    );
  }
}

/// Registers its render box with a [GlassLayerController] as one glass
/// element.
class GlassMemberRenderWidget extends SingleChildRenderObjectWidget {
  /// Creates the render widget for one glass element.
  const GlassMemberRenderWidget({
    this.look,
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

  /// Material at the current animation frame.
  final GlassLook? look;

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
  RenderGlassMember createRenderObject(final BuildContext context) {
    return RenderGlassMember(
        controller: controller,
        shape: shape,
        style: style,
        tint: tint,
        interactive: interactive,
        tappable: tappable,
        pressProgress: pressProgress,
      )
      ..look = look
      ..onNativePressChanged = onNativePressChanged
      ..onNativeTap = onNativeTap
      ..legibility = legibility
      ..legibilityRequest = legibilityRequest;
  }

  @override
  void updateRenderObject(
    final BuildContext context,
    final RenderGlassMember renderObject,
  ) {
    renderObject
      ..controller = controller
      ..look = look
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
class RenderGlassMember extends RenderProxyBox
    implements GlassLayerMember, GlassMaterialObserver {
  /// Creates the render box for one glass element.
  RenderGlassMember({
    required final GlassLayerController controller,
    required final GlassShape shape,
    required final GlassStyle style,
    required final Color? tint,
    required final bool interactive,
    required final bool tappable,
    required final double pressProgress,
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
  set legibility(final ValueNotifier<GlassLegibilityState>? value) {
    if (identical(value, _legibility)) return;
    if (attached) _legibility?.removeListener(markNeedsPaint);
    _legibility = value;
    if (attached) _legibility?.addListener(markNeedsPaint);
    markNeedsPaint();
  }

  GlassLegibilityRequest? _legibilityRequest;

  @override
  GlassLegibilityRequest? get legibilityRequest => _legibilityRequest;
  set legibilityRequest(final GlassLegibilityRequest? value) {
    if (value == _legibilityRequest) return;
    _legibilityRequest = value;
    // A new ink needs its own backing on this frame, even if the last
    // reading still belongs to the other side of a tint transition.
    final ink = value?.fixedForeground;
    final prior = legibilityState.plan.foreground;
    final identifier = _identifier;
    final nativeInk =
        identifier != null &&
        value != null &&
        !value.frosted &&
        ink == null &&
        _controller.hasMaterialTrait(identifier);
    if (value == null ||
        (!nativeInk &&
            (ink == null ? !isLayerForeground(prior) : ink != prior))) {
      _legibility?.value = GlassLegibilityState.initial;
    }
    _controller.markLayerNeedsPaint();
    _controller.legibilityRequestChanged();
  }

  GlassLegibilityState Function()? _openingBacking;
  List<Rect> _paintedLabels = const [];

  @override
  GlassLegibilityState get legibilityState {
    final GlassLegibilityState state =
        _legibility?.value ?? GlassLegibilityState.initial;
    if (identical(state, GlassLegibilityState.initial)) {
      return _openingBacking?.call() ?? state;
    }
    return state;
  }

  // While pressed or springing back the content is moving; a sample
  // captured a frame earlier would plan for where the label was. The plan
  // waits until it is at rest (the release spring dips below zero, so any
  // non-zero progress counts).
  @override
  bool get isLegibilityHeld => _pressProgress != 0 || _fade != null;

  @override
  bool get canFollowBackdrop => _pressProgress == 0;

  @override
  bool get hasLiveWordGuard => _localFilm && _controller.paintsFlutter;

  Ticker? _fade;
  double? _filmOpacity;
  bool _localFilm = false;
  // An app-colored word whose film the whole piece carries evenly. Its
  // changes fade like a local film's, so the piece never steps.
  bool _evenFixedInkFilm = false;
  bool _compactFilm = false;

  @override
  void nativeMounted() {
    final request = _legibilityRequest;
    if (request == null ||
        request.frosted ||
        request.fixedForeground != null ||
        request.platformBrightness != ui.Brightness.dark ||
        _style != GlassStyle.regular ||
        _tint != null ||
        look != GlassLook.regular) {
      return;
    }
    final state = legibilityState;
    final plan = state.plan;
    if (plan.foreground != lightForeground ||
        plan.overlayColor != darkeningOverlay) {
      return;
    }
    final layer = _controller.layerRenderBox;
    if (layer == null ||
        !hasSize ||
        glyphsIn(layer).any((final g) => g.hasDeveloperColor)) {
      return;
    }
    // The stock dark material supplies the dark on arrival. Removing the
    // old coat and its inverse together prevents counting it twice.
    _stopFade();
    _legibility?.value = GlassLegibilityState(
      // Distinguish this state from the initial, unsampled opening.
      confirming: true,
      plan: LegibilityPlan.none,
      labelOpacity: state.labelOpacity,
    );
  }

  void _stopFade() {
    _fade?.dispose();
    _fade = null;
    _filmOpacity = null;
  }

  void _transition(final GlassLegibilityState next) {
    final previous = legibilityState;
    final from = _filmOpacity ?? previous.plan.overlayOpacity;
    _stopFade();
    if (!(_localFilm || _evenFixedInkFilm) ||
        !attached ||
        previous.provisional ||
        previous.confirming ||
        next.provisional ||
        previous.plan.foreground != next.plan.foreground ||
        previous.plan.overlayColor != next.plan.overlayColor ||
        from == next.plan.overlayOpacity ||
        WidgetsBinding
            .instance
            .platformDispatcher
            .accessibilityFeatures
            .disableAnimations) {
      return;
    }
    // A backing that has to grow is there at once, unless a live guard
    // keeps the word readable meanwhile: the word film on our own drawing.
    // A compact piece has no room for one, and Apple's glass has none.
    if (!hasLiveWordGuard && next.plan.overlayOpacity > from) return;
    const duration = Duration(milliseconds: 300);
    _filmOpacity = from;
    _fade = Ticker((final elapsed) {
      final progress = elapsed.inMicroseconds / duration.inMicroseconds;
      if (progress >= 1) {
        _stopFade();
      } else {
        _filmOpacity =
            from +
            (next.plan.overlayOpacity - from) *
                Curves.easeInOut.transform(progress);
      }
      markNeedsPaint();
    })..start();
  }

  @override
  void applyLegibility(final GlassLegibilityState state) {
    final ValueNotifier<GlassLegibilityState>? notifier = _legibility;
    if (notifier == null || _legibilityRequest == null) return;
    // A marginal bare pass does not release a stable word plate. A
    // stronger reading can thin it to zero, without toggling on each
    // crossing of the planning margin.
    final before = legibilityState;
    final target = _legibilityRequest!.targetFor(allGlyphsLarge: false);
    if (_localFilm &&
        !before.provisional &&
        !before.confirming &&
        before.plan.foreground == state.plan.foreground &&
        before.plan.overlayOpacity > 0 &&
        state.plan.overlayOpacity == 0 &&
        state.plan.expectedContrast >= target &&
        state.plan.expectedContrast < target + contrastTargetMargin &&
        before.labelOpacity == state.labelOpacity) {
      return;
    }
    _transition(state);
    notifier.value = state;
    if (_groupPaintsOverlay) _controller.markLayerNeedsPaint();
  }

  @override
  List<GlassGlyph> glyphsIn(final RenderBox layerBox) {
    return collectGlyphs(
      this,
      layerBox,
      isNestedGlass: (final RenderObject node) => node is RenderGlassMember,
      inheritedInk: _legibilityRequest?.fixedForeground == null
          ? legibilityState.plan.foreground
          : null,
    );
  }

  /// Native press events, routed here by the layer.
  ValueChanged<bool>? onNativePressChanged;

  /// Native taps, routed here by the layer.
  VoidCallback? onNativeTap;

  GlassLayerController _controller;

  /// The layer this element renders in.
  GlassLayerController get controller => _controller;
  set controller(final GlassLayerController value) {
    if (identical(value, _controller)) return;
    _unregister();
    _controller = value;
    if (attached) _register();
  }

  GlassShape _shape;

  /// The glass outline.
  GlassShape get shape => _shape;
  set shape(final GlassShape value) {
    if (value == _shape) return;
    _shape = value;
    _controller.markLayerNeedsPaint();
  }

  GlassLook? _look;

  /// Material at paint time, including intermediate settings.
  GlassLook get look => _look ?? GlassLook.forStyle(_style);

  @override
  BoxShadow get exteriorShadow => look.shadow;

  set look(final GlassLook? value) {
    if (_look == value) return;
    _look = value;
    _controller.markLayerNeedsPaint();
  }

  GlassStyle _style;

  /// Regular or clear glass.
  GlassStyle get style => _style;
  set style(final GlassStyle value) {
    if (value == _style) return;
    _style = value;
    _controller.markLayerNeedsPaint();
  }

  Color? _tint;

  /// Glass tint.
  Color? get tint => _tint;
  set tint(final Color? value) {
    if (value == _tint) return;
    _tint = value;
    _controller.markLayerNeedsPaint();
  }

  bool _interactive;

  /// Whether the glass reacts to touch.
  bool get interactive => _interactive;
  set interactive(final bool value) {
    if (value == _interactive) return;
    _interactive = value;
    _controller.markLayerNeedsPaint();
  }

  bool _tappable;

  /// Whether touches belong to the glass.
  bool get tappable => _tappable;
  set tappable(final bool value) {
    if (value == _tappable) return;
    _tappable = value;
    _controller.markLayerNeedsPaint();
  }

  double _pressProgress;

  /// Press animation progress, 0 to 1.
  double get pressProgress => _pressProgress;
  set pressProgress(final double value) {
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
  void attach(final PipelineOwner owner) {
    super.attach(owner);
    _legibility?.addListener(markNeedsPaint);
    _register();
  }

  @override
  void detach() {
    _stopFade();
    _legibility?.removeListener(markNeedsPaint);
    _unregister();
    super.detach();
  }

  @override
  GlassMemberGeometry? geometryIn(
    final RenderBox layerBox,
    final int identifier,
  ) {
    if (!hasSize) return null;
    final _PathToLayer? path = _inspectPathToLayer(layerBox);
    if (path == null) return null;
    final Rect bounds = MatrixUtils.transformRect(
      getTransformTo(layerBox),
      Offset.zero & size,
    );
    final Rect? clip = path.clip;
    if (clip != null && !clip.overlaps(bounds)) return null;
    final waiting = _waitingLook(bounds.size);
    final displayedLook = waiting ?? _darkPaintLook() ?? look;
    // A surface containing only an image needs no startup backing.
    final GlassLegibilityRequest? request = _legibilityRequest;
    if (request != null &&
        identical(_legibility?.value, GlassLegibilityState.initial)) {
      final (:inks, :allLarge) = collectOpeningInks(
        this,
        layerBox,
        isNestedGlass: (final RenderObject node) => node is RenderGlassMember,
        inheritedInk: request.openingForeground,
        visibleClip: clip,
      );
      // Required frost remains under a fixed foreground during a fade.
      if (inks.isEmpty && request.frosted && request.fixedForeground != null) {
        inks.add(request.fixedForeground!);
      }
      // Other members' positions become available after geometry collection.
      // Cache the opening across paint and the matching first sample.
      GlassLegibilityState? opening;
      _openingBacking = inks.isEmpty
          ? null
          : () => opening ??= request.openingForInks(
              inks,
              tint: _tint,
              tintControlsInk:
                  request.fixedForeground != null ||
                  (tintAtLookStrength(_tint, look)?.a ?? 0) >= paintOpacity,
              allLarge: allLarge,
              material: waiting == null
                  ? _openingMaterial(identifier, bounds, displayedLook)
                  : GlassImitationAppearance.fromLook(waiting),
            );
    } else {
      _openingBacking = null;
    }
    if (_groupPaintsOverlay && request != null) {
      final labels = <Rect>[
        for (final glyph in glyphsIn(layerBox))
          if (clip == null || clip.overlaps(glyph.rect))
            clip?.intersect(glyph.rect) ?? glyph.rect,
      ];
      // Preserve the measured backing during a paint-only fade. A fresh
      // measurement of an empty member clears its plan.
      if (labels.isNotEmpty || legibilityState.plan.isInitial) {
        _paintedLabels = labels;
      }
    } else {
      _paintedLabels = const [];
    }
    return GlassMemberGeometry(
      labelBounds: _paintedLabels,
      evenOpeningBacking: _evenOpeningBacking,
      apart: request?.highContrast ?? false,
      frost: _frostOf(request),
      look: displayedLook,
      nativeLook: waiting == null ? null : look,
      imageBackdrop:
          _controller.paintsFlutter && _controller.containerSpacing == null
          ? _controller.imageBackdrop
          : null,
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

  // The frost the system lays over the piece, the same one the frosted
  // fallback paints: the overlay for its frosted labels at its strength.
  Color? _frostOf(final GlassLegibilityRequest? request) {
    final Color? foreground = request?.frostedForeground;
    if (foreground == null) return null;
    return overlayFor(foreground).withValues(alpha: frostedOverlayOpacity);
  }

  GlassImitationAppearance? _openingMaterial(
    final int identifier,
    final Rect bounds,
    final GlassLook displayedLook,
  ) {
    if (_tint == null || !_controller.paintsFlutter || isLegibilityHeld) {
      return null;
    }
    // Overlapping pieces may share a different tint under this label.
    if (_controller.latestGeometry.any(
      (final other) =>
          other.identifier != identifier &&
          other.displayedBounds.overlaps(bounds),
    )) {
      return null;
    }
    if (_controller.containerSpacing == null &&
        _controller.imageBackdrop != null) {
      return _controller.imageBackdrop!.appearance;
    }
    return GlassImitationAppearance.fromLook(displayedLook);
  }

  GlassLook? _darkPaintLook() {
    final request = _legibilityRequest;
    final tint = _tint;
    if (_controller.renderPath != GlassRenderPath.flutter ||
        _groupPaintsOverlay ||
        _controller.imageBackdrop != null ||
        onNativeTap == null ||
        request == null ||
        request.platformBrightness != ui.Brightness.dark ||
        request.frosted ||
        look != GlassLook.regular ||
        tint == null ||
        tint.a != 1 ||
        tint.r == tint.g && tint.g == tint.b) {
      return null;
    }
    // Preserve the paint in dark while leaving some backdrop transmission.
    // Any remaining legibility correction is planned over this same body.
    const paintedCoverage = 0.9;
    return look.copyWith(tintStrength: paintedCoverage);
  }

  GlassLook? _waitingLook(final Size size) {
    final request = _legibilityRequest;
    if (!_controller.waitingForGlass || _controller.imageBackdrop != null) {
      return null;
    }
    final tint = _tint;
    if (tint != null) {
      final nativeTint = tintAtLookStrength(tint, look)!;
      if (nativeTint.a >= paintOpacity) {
        // The provisional renderer should use the same tint coverage as
        // the native request, with legibility computed on that same body.
        // Paint with adaptive legibility off waits in its color as well.
        final base =
            request != null &&
                request.platformBrightness == ui.Brightness.dark &&
                _groupPaintsOverlay &&
                tint.a < 1 &&
                !request.frosted &&
                look == GlassLook.regular
            ? _waitingRegular(size.shortestSide, request.platformBrightness)
            : look;
        return base.copyWith(tintStrength: nativeTint.a / tint.a);
      }
      return null;
    }
    if (request == null) return null;
    final brightness = request.platformBrightness;
    if (look != GlassLook.regular ||
        request.fixedForeground != null ||
        request.frosted) {
      return null;
    }
    const lastMeasuredHeight = 60.0;
    const unmeasuredCardHeight = 80.0;
    const wideCardWidth = 240.0;
    // A wide card just above the limit takes the look of the limit's height.
    // Beyond this narrow range the tall fallback still owns its color.
    final compactCard =
        size.width >= wideCardWidth &&
        size.height > lastMeasuredHeight &&
        size.height < unmeasuredCardHeight;
    return _waitingRegular(
      compactCard ? lastMeasuredHeight : size.shortestSide,
      brightness,
    );
  }

  GlassLook _waitingRegular(
    final double shortSide,
    final ui.Brightness brightness,
  ) {
    final measured = GlassLook.regularOver(
      background: brightness == ui.Brightness.dark ? opaqueBlack : opaqueWhite,
      shortSide: shortSide,
      brightness: brightness,
    );
    // Tall pieces use the stock material. Let the same opening planner
    // account for that body before choosing a whole-piece backing.
    if (measured == GlassLook.regular) return measured;
    // The backdrop is unknown before the first read. Use the material
    // for the current appearance while UIKit is still mounting.
    return measured.copyWith(bend: 0, backdropRim: false);
  }

  @override
  bool isBehindRepaintBoundary(final RenderBox layerBox) {
    return _inspectPathToLayer(layerBox)?.crossesRepaintBoundary ?? false;
  }

  /// Walks up from this element to [layerBox], collecting the clips applied
  /// on the way (in layer coordinates) and whether a repaint boundary sits in
  /// between. Null when this element isn't below [layerBox].
  _PathToLayer? _inspectPathToLayer(final RenderBox layerBox) {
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

  static Rect? _partialClip(final Rect? clip, final Rect bounds) {
    if (clip == null) return null;
    if (clip.intersect(bounds) == bounds) return null;
    return clip;
  }

  @override
  void handleNativePressChanged(final bool pressed) {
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
    final growth = _controller.paintsFlutter
        ? look.pressGrowth
        : glassPressedScaleIncrease;
    final double scale = glassPressedScale(_pressProgress, growth);
    final Offset center = size.center(Offset.zero);
    return Matrix4.diagonal3Values(scale, scale, 1)..setTranslationRaw(
      center.dx - scale * center.dx,
      center.dy - scale * center.dy,
      0,
    );
  }

  @override
  void applyPaintTransform(final RenderBox child, final Matrix4 transform) {
    super.applyPaintTransform(child, transform);
    final Matrix4? press = _pressTransform;
    if (press != null) transform.multiply(press);
  }

  @override
  bool hitTestChildren(
    final BoxHitTestResult result, {
    required final Offset position,
  }) {
    if (_tappable &&
        !_shape.toRoundedRectangle(Offset.zero & size).contains(position)) {
      return false;
    }
    // An interactive parent ignores ordinary label gestures. A nested
    // glass button in this same layer still owns its visible outline.
    final layer = _controller.layerRenderBox;
    if (_tappable &&
        layer != null &&
        _controller.renderPath == GlassRenderPath.flutter) {
      final id = _controller.tappableAt(
        localToGlobal(position, ancestor: layer),
      );
      final target = id == null ? null : _controller.memberFor(id);
      if (target is RenderGlassMember &&
          target != this &&
          target.depth > depth) {
        RenderObject? ancestor = target.parent;
        while (ancestor != null && ancestor.depth > depth) {
          ancestor = ancestor.parent;
        }
        if (ancestor == this) {
          return result.addWithPaintTransform(
            transform: target.getTransformTo(this),
            position: position,
            hitTest: (final result, final point) =>
                target.hitTest(result, position: point),
          );
        }
      }
    }
    final Matrix4? press = _pressTransform;
    if (press == null) {
      return super.hitTestChildren(result, position: position);
    }
    return result.addWithPaintTransform(
      transform: press,
      position: position,
      hitTest: (final BoxHitTestResult result, final Offset transformed) {
        return super.hitTestChildren(result, position: transformed);
      },
    );
  }

  @override
  void paint(final PaintingContext context, final Offset offset) {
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

  // Two individually clipped overlays would draw the old member caps
  // inside a merged piece, even when its tint is continuous.
  bool get _groupPaintsOverlay => _controller.containerSpacing != null;

  /// The legibility overlay sits under the label and over the glass (over
  /// the imitation's paint, over the native view on iOS 26), inside the
  /// element's outline.
  @override
  Color get backingColor {
    final plan = legibilityState.plan;
    return plan.overlayColor.withValues(
      alpha: _filmOpacity ?? plan.overlayOpacity,
    );
  }

  bool get _evenOpeningBacking =>
      legibilityState.provisional ||
      legibilityState.confirming ||
      (_identifier != null &&
          _controller.keepsNativeOpeningWhole(_identifier!)) ||
      _controller.nativeMaterialUnread;

  void _paintWithLegibilityOverlay(
    final PaintingContext context,
    final Offset offset,
  ) {
    final color = backingColor;
    _localFilm = false;
    _evenFixedInkFilm = false;
    final request = _legibilityRequest;
    final eligible =
        request != null &&
        !request.frosted &&
        (tintAtLookStrength(_tint, look)?.a ?? 0) < paintOpacity;
    final independent =
        !_groupPaintsOverlay ||
        _controller.latestGeometry.any(
          (final piece) =>
              piece.identifier == _identifier && piece.localBacking,
        );
    // Once a compact control has drawn without its opening coat, future
    // corrections can grow in place under the word without moving the
    // whole backing from one frame to the next.
    final compact =
        _style == GlassStyle.clear &&
        size.shortestSide >= _compactFilmMinimumSide &&
        size.shortestSide <= _compactFilmMaximumSide &&
        _controller.paintsFlutter &&
        _controller.latestGeometry.length == 1 &&
        request?.fixedForeground == null &&
        _tint == null &&
        !legibilityState.provisional &&
        !legibilityState.confirming;
    _compactFilm =
        eligible && independent && compact && (_compactFilm || color.a == 0);
    if (eligible && independent && !_evenOpeningBacking) {
      final glyphs = glyphsIn(this);
      final press = _pressTransform;
      final undo = press == null ? null : Matrix4.tryInvert(press);
      final boxes = [
        for (final g in glyphs)
          undo == null ? g.rect : MatrixUtils.transformRect(undo, g.rect),
      ];
      final inkIsFixed =
          request.fixedForeground != null ||
          glyphs.any((final glyph) => glyph.hasDeveloperColor);
      final double even = inkIsFixed ? evenShareOfFilm(color.a) : 0;
      _evenFixedInkFilm = even > 0;
      if (boxes.isNotEmpty &&
          (_compactFilm ||
              (_controller.imageBackdrop?.appearance.look ?? look)
                  .backdropRim ||
              needsWordFilm(Offset.zero & size, boxes))) {
        _localFilm = true;
        final outline = _shape.toRoundedRectangle(Offset.zero & size);
        final evenCoat = color.a * even;
        if (evenCoat > 0) {
          context.canvas.drawRRect(
            outline.shift(offset),
            Paint()..color = color.withValues(alpha: evenCoat),
          );
        }
        paintWordFilm(
          context,
          offset,
          outline,
          boxes,
          color.withValues(alpha: filmAboveEvenCoat(color.a, evenCoat)),
          [
            for (final glyph in glyphs)
              glyph.color ?? legibilityState.plan.foreground,
          ],
          live: _controller.paintsFlutter,
          inheritedInk: inkIsFixed ? null : legibilityState.plan.foreground,
          inksAreFixed: inkIsFixed,
        );
        super.paint(context, offset);
        return;
      }
    }
    if (independent && color.a > 0) {
      context.canvas.drawRRect(
        _shape.toRoundedRectangle(offset & size),
        Paint()..color = color,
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
