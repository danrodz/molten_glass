import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'glass_layer_member.dart';
import 'glass_member_geometry.dart';
import 'glass_style.dart';
import 'legibility/legibility_coordinator.dart';
import 'legibility/legibility_sampler.dart';
import 'platform/glass_channel_protocol.dart';
import 'render_box_on_screen.dart';

export 'glass_layer_member.dart';

/// Coordinates the glass elements that render together: one platform view (or
/// one imitation pass) per layer, so elements in a [GlassGroup] can merge.
class GlassLayerController implements GlassLegibilityHost {
  /// Creates a controller for a layer drawn by [renderPath].
  GlassLayerController({
    required this.renderPath,
    required this.containerSpacing,
  }) {
    _legibility = GlassLegibilityCoordinator(this);
  }

  late final GlassLegibilityCoordinator _legibility;

  /// The renderer this layer uses.
  GlassRenderPath renderPath;

  /// The merge distance of the layer's `UIGlassContainerEffect`, or null when
  /// the elements are independent.
  double? containerSpacing;

  final LinkedHashMap<int, GlassLayerMember> _membersByIdentifier =
      LinkedHashMap<int, GlassLayerMember>();
  int _nextIdentifier = 1;
  RenderBox? _layerRenderBox;
  List<GlassMemberGeometry> _latestGeometry = const <GlassMemberGeometry>[];
  MethodChannel? _viewChannel;
  List<GlassMemberGeometry>? _lastSentGeometry;
  double? _lastSentContainerSpacing;
  bool _isNativeFlushScheduled = false;
  bool _isTrackingRepaintScheduled = false;
  bool _hasMembersBehindRepaintBoundary = false;
  bool _isDisposed = false;

  /// The geometry painted in the last frame.
  @override
  List<GlassMemberGeometry> get latestGeometry => _latestGeometry;

  @override
  RenderBox? get layerRenderBox {
    final RenderBox? layerRenderBox = _layerRenderBox;
    if (layerRenderBox == null || !layerRenderBox.attached) return null;
    return layerRenderBox;
  }

  @override
  Iterable<GlassLayerMember> get members => _membersByIdentifier.values;

  @override
  GlassLayerMember? memberFor(int identifier) {
    return _membersByIdentifier[identifier];
  }

  /// Whether the layer is seen as it is, so its glass can be sampled (see
  /// [GlassLegibilityCoordinator.isSamplingAllowed]).
  set isSamplingAllowed(bool value) => _legibility.isSamplingAllowed = value;

  /// Asked right before each capture and again before its result is used:
  /// whether the layer is seen as it is now. It also covers what the layer
  /// isn't told about, such as a route pushed on an outer navigator.
  bool Function()? seenAsItIsCheck;

  @override
  bool get isSeenAsItIs => seenAsItIsCheck?.call() ?? true;

  /// An element's legibility request changed: plan it again right away.
  void legibilityRequestChanged() => _legibility.requestChanged();

  /// Samples this layer now and applies the plans (see
  /// [GlassLegibilityCoordinator.sampleNow]).
  Future<void> sampleLegibilityNow() => _legibility.sampleNow();

  /// Plans every adapting element from [sample] and applies the result;
  /// returns whether any element changed. Lets a widget test plan from a
  /// sample it made, without a renderer to capture from.
  @visibleForTesting
  bool applyLegibilitySample(GlassPixelSample sample) {
    return _legibility.applySample(sample);
  }

  /// The message the native view needs right now.
  Map<String, Object?> get currentPayload => encodeGlassLayerPayload(
    containerSpacing: containerSpacing,
    members: _latestGeometry,
  );

  /// Adds [member] and returns its identifier.
  int registerMember(GlassLayerMember member) {
    final int identifier = _nextIdentifier;
    _nextIdentifier += 1;
    _membersByIdentifier[identifier] = member;
    markLayerNeedsPaint();
    return identifier;
  }

  /// Removes the member registered under [identifier].
  void unregisterMember(int identifier) {
    _membersByIdentifier.remove(identifier);
    markLayerNeedsPaint();
  }

  /// Called by the layer's render object when it attaches or detaches.
  void attachLayerRenderBox(RenderBox? layerRenderBox) {
    _layerRenderBox = layerRenderBox;
  }

  /// Asks the layer to repaint, which re-reads every element's geometry.
  void markLayerNeedsPaint() {
    layerRenderBox?.markNeedsPaint();
  }

  /// Reads every element's geometry relative to [layerBox].
  List<GlassMemberGeometry> collectGeometry(RenderBox layerBox) {
    final List<GlassMemberGeometry> geometry = <GlassMemberGeometry>[];
    bool anyMemberBehindRepaintBoundary = false;
    _membersByIdentifier.forEach((int identifier, GlassLayerMember member) {
      if (!anyMemberBehindRepaintBoundary &&
          member.isBehindRepaintBoundary(layerBox)) {
        anyMemberBehindRepaintBoundary = true;
      }
      final GlassMemberGeometry? memberGeometry = member.geometryIn(
        layerBox,
        identifier,
      );
      if (memberGeometry == null) return;
      geometry.add(memberGeometry);
    });
    _hasMembersBehindRepaintBoundary = anyMemberBehindRepaintBoundary;
    return geometry;
  }

  /// Records what was painted and, on the native path, sends it to the
  /// platform view after the frame (channel messages can't go out mid-paint
  /// without risking a second paint in the same frame).
  void didPaintGeometry(List<GlassMemberGeometry> geometry) {
    _latestGeometry = geometry;
    if (_hasMembersBehindRepaintBoundary) _scheduleTrackingRepaint();
    _legibility.didPaint();
    if (renderPath != GlassRenderPath.native) return;
    if (_isNativeFlushScheduled) return;
    _isNativeFlushScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((Duration _) {
      _isNativeFlushScheduled = false;
      flushToNativeView();
    });
  }

  /// Whether [position] (in layer coordinates) is on an element whose touches
  /// belong to the native view.
  bool isTappableAt(Offset position) {
    for (final GlassMemberGeometry member in _latestGeometry) {
      if (!member.tappable) continue;
      if (member.containsVisiblePoint(position)) return true;
    }
    return false;
  }

  /// Elements behind a repaint boundary can move (scroll, animate) while the
  /// layer itself doesn't repaint, so its glass would stay behind. While any
  /// such element exists, the layer is marked for repaint at the start of
  /// every frame that happens anyway: before layout, so the geometry it reads
  /// is the one of that same frame. It never schedules frames on its own.
  void _scheduleTrackingRepaint() {
    if (_isTrackingRepaintScheduled || _isDisposed) return;
    _isTrackingRepaintScheduled = true;
    SchedulerBinding.instance.scheduleFrameCallback((Duration _) {
      _isTrackingRepaintScheduled = false;
      markLayerNeedsPaint();
    }, scheduleNewFrame: false);
  }

  @override
  Future<GlassPixelSample?> capturePixels(double scale) async {
    if (renderPath == GlassRenderPath.imitation) {
      // Typed as Object? so the check promotes: the capture interface isn't
      // a kind of RenderBox.
      final Object? layerRenderBox = _layerRenderBox;
      if (layerRenderBox is! GlassLayerCapture) return null;
      return layerRenderBox.captureFlutterPixels(scale);
    }
    final MethodChannel? channel = _viewChannel;
    if (channel == null) return null;
    final RenderBox? layerRenderBox = this.layerRenderBox;
    if (layerRenderBox == null || !layerRenderBox.hasSize) return null;
    // Flutter logical pixels are iOS points. The area reaches past the layer
    // as far as the planner reads outside the glass.
    final Rect layerArea = (Offset.zero & layerRenderBox.size).inflate(
      sampleReachOutsideGlass,
    );
    final Rect screenArea = layerRenderBox.rectOnScreen(layerArea);
    final Map<Object?, Object?>? result = await channel
        .invokeMethod<Map<Object?, Object?>>(
          GlassChannelMethod.sample,
          <String, Object>{
            GlassChannelKey.scale: scale,
            GlassChannelKey.area: encodeChannelRect(screenArea),
          },
        );
    return decodeNativePixelSample(result, region: layerArea);
  }

  /// Connects to the platform view created with [viewId].
  void attachPlatformView(int viewId) {
    if (_isDisposed) return;
    // A recreated view gets a new channel; the old one stops answering.
    _viewChannel?.setMethodCallHandler(null);
    final MethodChannel channel = MethodChannel(
      moltenGlassViewChannelName(viewId),
    );
    channel.setMethodCallHandler(handleNativeCall);
    _viewChannel = channel;
    _lastSentGeometry = null;
    flushToNativeView();
    _legibility.viewAttached();
  }

  /// Sends the latest geometry to the platform view when it changed since the
  /// last send. Press progress is left out: Apple's glass animates presses
  /// itself.
  void flushToNativeView() {
    final MethodChannel? channel = _viewChannel;
    if (_isDisposed || channel == null) return;
    final List<GlassMemberGeometry> restingGeometry = <GlassMemberGeometry>[
      for (final GlassMemberGeometry member in _latestGeometry)
        member.withPressProgress(0),
    ];
    final bool geometryUnchanged =
        listEquals(restingGeometry, _lastSentGeometry) &&
        _lastSentContainerSpacing == containerSpacing;
    if (geometryUnchanged) return;
    _lastSentGeometry = restingGeometry;
    _lastSentContainerSpacing = containerSpacing;
    unawaited(
      _sendUpdate(
        channel,
        encodeGlassLayerPayload(
          containerSpacing: containerSpacing,
          members: restingGeometry,
        ),
      ),
    );
  }

  // The view can go away between the frame and the send (or never have
  // existed, without the plugin); a lost update is harmless, the next one
  // carries the full state.
  Future<void> _sendUpdate(
    MethodChannel channel,
    Map<String, Object?> payload,
  ) async {
    try {
      await channel.invokeMethod<void>(GlassChannelMethod.update, payload);
    } on MissingPluginException catch (error) {
      debugPrint('molten_glass: update not delivered: $error');
    } on PlatformException catch (error) {
      debugPrint('molten_glass: update failed: $error');
    }
  }

  /// Handles touch events coming back from the platform view.
  Future<void> handleNativeCall(MethodCall call) async {
    final Object? arguments = call.arguments;
    if (arguments is! Map) return;
    final Object? identifier = arguments[GlassChannelKey.identifier];
    if (identifier is! int) return;
    final GlassLayerMember? member = _membersByIdentifier[identifier];
    if (member == null) return;
    switch (call.method) {
      case GlassChannelMethod.pressChanged:
        final Object? pressed = arguments[GlassChannelKey.pressed];
        member.handleNativePressChanged(pressed is bool && pressed);
      case GlassChannelMethod.tap:
        member.handleNativeTap();
    }
  }

  /// Stops sampling and listening to the platform view, and forgets the
  /// elements.
  void dispose() {
    _isDisposed = true;
    _legibility.dispose();
    _viewChannel?.setMethodCallHandler(null);
    _viewChannel = null;
    _membersByIdentifier.clear();
  }
}

/// Decodes the native view's answer to `sample`: RGBA bytes of the screen
/// area that was asked for, which is [region] in the layer's own
/// coordinates. Each axis has its own pixels per layer unit.
GlassPixelSample? decodeNativePixelSample(
  Map<Object?, Object?>? result, {
  required Rect region,
}) {
  if (result == null) return null;
  final Object? width = result[GlassChannelKey.width];
  final Object? height = result[GlassChannelKey.height];
  final Object? scale = result[GlassChannelKey.scale];
  final Object? pixels = result[GlassChannelKey.pixels];
  if (width is! int ||
      height is! int ||
      scale is! num ||
      pixels is! Uint8List) {
    return null;
  }
  if (region.isEmpty) return null;
  return GlassPixelSample(
    region: region,
    scale: width / region.width,
    scaleY: height / region.height,
    width: width,
    height: height,
    rgba: pixels,
  );
}
