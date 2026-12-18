import 'dart:async';
import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';

import 'glass_layer_member.dart';
import 'glass_member_geometry.dart';
import 'glass_style.dart';
import 'imitation/glass_imitation_appearance.dart';
import 'legibility/legibility_coordinator.dart';
import 'legibility/legibility_sampler.dart';
import 'legibility/word_film.dart';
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
  @override
  double? containerSpacing;

  /// Optional single-piece source, separate from the live backdrop.
  GlassImageBackdrop? imageBackdrop;

  /// Palette for the light reflected at the edge.
  bool darkRim = false;

  final LinkedHashMap<int, GlassLayerMember> _membersByIdentifier =
      LinkedHashMap<int, GlassLayerMember>();
  int _nextIdentifier = 1;
  RenderBox? _layerRenderBox;
  List<GlassMemberGeometry> _latestGeometry = const <GlassMemberGeometry>[];
  MethodChannel? _viewChannel;
  bool _mountedGlass = false;
  bool _paintedMaterial = false;
  bool _readNativeMaterial = false;
  final _pendingMaterialTraits = <int, GlassMaterialTraitEvent>{};

  /// The waiting renderer and the mounted view have different backdrops.
  bool get nativeMaterialUnread =>
      renderPath == GlassRenderPath.native && !_readNativeMaterial;

  /// Whether the member still needs a confirming reading of native glass.
  bool keepsNativeOpeningWhole(final int identifier) =>
      _legibility.keepsNativeOpeningWhole(identifier);

  /// A new view can have a channel before its first effect is mounted.
  @override
  bool get waitingForGlass =>
      renderPath == GlassRenderPath.native && !_mountedGlass;

  @override
  bool get paintsFlutter =>
      renderPath == GlassRenderPath.flutter || waitingForGlass;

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
  GlassLayerMember? memberFor(final int identifier) {
    return _membersByIdentifier[identifier];
  }

  /// Whether the layer is seen as it is, so its glass can be sampled (see
  /// [GlassLegibilityCoordinator.isSamplingAllowed]).
  set isSamplingAllowed(final bool value) =>
      _legibility.isSamplingAllowed = value;

  /// Asked right before each capture and again before its result is used:
  /// whether the layer is seen as it is now. It also covers what the layer
  /// isn't told about, such as a route pushed on an outer navigator.
  bool Function()? seenAsItIsCheck;

  @override
  bool get isSeenAsItIs => seenAsItIsCheck?.call() ?? true;

  /// An element's legibility request changed: plan it again right away.
  void legibilityRequestChanged() => _legibility.requestChanged();

  /// Whether the native effect has reported the ink side for this piece.
  bool hasMaterialTrait(final int identifier) =>
      _legibility.hasMaterialTrait(identifier);

  /// Samples this layer now and applies the plans (see
  /// [GlassLegibilityCoordinator.sampleNow]).
  Future<void> sampleLegibilityNow() => _legibility.sampleNow();

  /// How many flips of Apple's material are waiting for a piece that can't
  /// take them yet.
  @visibleForTesting
  int get rememberedTraitCount => _legibility.rememberedTraitCount;

  /// Plans every adapting element from [sample] and applies the result;
  /// returns whether any element changed. Lets a widget test plan from a
  /// sample it made, without a renderer to capture from.
  @visibleForTesting
  bool applyLegibilitySample(final GlassPixelSample sample) {
    return _legibility.applySample(sample);
  }

  /// The message the native view needs right now.
  Map<String, Object?> get currentPayload => encodeGlassLayerPayload(
    containerSpacing: containerSpacing,
    members: _latestGeometry,
  );

  /// Adds [member] and returns its identifier.
  int registerMember(final GlassLayerMember member) {
    final int identifier = _nextIdentifier;
    _nextIdentifier += 1;
    _membersByIdentifier[identifier] = member;
    markLayerNeedsPaint();
    return identifier;
  }

  /// Removes the member registered under [identifier].
  void unregisterMember(final int identifier) {
    _membersByIdentifier.remove(identifier);
    _pendingMaterialTraits.remove(identifier);
    _legibility.removeMaterialTrait(identifier);
    _legibility.forgetRememberedTrait(identifier);
    _legibility.removeNativeOpening(identifier);
    _legibility.forgetClearInk(identifier);
    markLayerNeedsPaint();
  }

  /// Called by the layer's render object when it attaches or detaches.
  void attachLayerRenderBox(final RenderBox? layerRenderBox) {
    _layerRenderBox = layerRenderBox;
  }

  /// Asks the layer to repaint, which re-reads every element's geometry.
  void markLayerNeedsPaint() {
    layerRenderBox?.markNeedsPaint();
  }

  /// Reads every element's geometry relative to [layerBox].
  List<GlassMemberGeometry> collectGeometry(final RenderBox layerBox) {
    final List<GlassMemberGeometry> geometry = <GlassMemberGeometry>[];
    bool anyMemberBehindRepaintBoundary = false;
    _membersByIdentifier.forEach((
      final int identifier,
      final GlassLayerMember member,
    ) {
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
    // Keyed badges can change stacking order without re-registering.
    // Include a member's descendants after their enclosing member.
    if (geometry.length > 1) {
      final order = <GlassLayerMember, int>{};
      void visit(final RenderObject node) {
        if (node is GlassLayerMember) {
          order[node as GlassLayerMember] = order.length;
        }
        node.visitChildren(visit);
      }

      layerBox.visitChildren(visit);
      int rank(final GlassMemberGeometry item) =>
          order[_membersByIdentifier[item.identifier]] ?? -1;
      geometry.sort((final a, final b) => rank(a).compareTo(rank(b)));
    }
    // Leave genuinely shared pixels to the group. An independent label
    // needs its correction after any paint between it and the group.
    if (containerSpacing != null) {
      for (int index = 0; index < geometry.length; index++) {
        final piece = geometry[index];
        final request =
            _membersByIdentifier[piece.identifier]?.legibilityRequest;
        final local =
            (piece.look?.backdropRim ?? false) ||
            needsWordFilm(piece.bounds, piece.labelBounds);
        if (piece.labelBounds.isEmpty ||
            (!(request?.highContrast ?? false) && !local)) {
          continue;
        }
        if (geometry.any(
          (final other) =>
              other.identifier != piece.identifier &&
              other.displayedBounds.overlaps(piece.displayedBounds),
        )) {
          continue;
        }
        geometry[index] = piece.withPressProgress(
          piece.pressProgress,
          localBacking: true,
        );
      }
    }
    _hasMembersBehindRepaintBoundary = anyMemberBehindRepaintBoundary;
    return geometry;
  }

  /// Records what was painted and, on the native path, sends it to the
  /// platform view after the frame (channel messages can't go out mid-paint
  /// without risking a second paint in the same frame).
  void didPaintGeometry(final List<GlassMemberGeometry> geometry) {
    final firstMountedPaint = _mountedGlass && !_paintedMaterial;
    _paintedMaterial = _mountedGlass;
    _latestGeometry = geometry;
    if (_hasMembersBehindRepaintBoundary) _scheduleTrackingRepaint();
    _legibility.didPaint(firstMountedPaint: firstMountedPaint);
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
  bool isTappableAt(final Offset position) => tappableAt(position) != null;

  /// The foremost visible control at the pointer, in native stacking order.
  int? tappableAt(final Offset position) {
    for (final member in _latestGeometry.reversed) {
      if (member.tappable && member.containsVisiblePoint(position)) {
        return member.identifier;
      }
    }
    return null;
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
  Future<GlassPixelSample?> capturePixels(
    final double scale, {
    final Set<int> followers = const {},
    final Rect? nativeMaterialArea,
  }) async {
    if (paintsFlutter) {
      // Typed as Object? so the check promotes: the capture interface isn't
      // a kind of RenderBox.
      final Object? layerRenderBox = _layerRenderBox;
      if (layerRenderBox is! GlassLayerCapture) return null;
      final sample = await layerRenderBox.captureFlutterPixels(scale);
      return paintsFlutter && !_isDisposed ? sample : null;
    }
    final MethodChannel? channel = _viewChannel;
    // The mount reply can precede the frame that switches the material.
    if (channel == null || !_paintedMaterial) return null;
    final RenderBox? layerRenderBox = this.layerRenderBox;
    if (layerRenderBox == null || !layerRenderBox.hasSize) return null;
    final view = layerRenderBox.renderView;
    if (view == null) return null;
    // Flutter logical pixels are iOS points. The area reaches past the layer
    // as far as the planner reads outside the glass.
    final Rect layerArea =
        nativeMaterialArea ??
        (Offset.zero & layerRenderBox.size).inflate(sampleReachOutsideGlass);
    final Rect screenArea = layerRenderBox.rectOnScreen(layerArea);
    final transform = layerRenderBox.getTransformTo(null);
    final raw = await GlassCaptureBatch.request(
      surface: view,
      scale: scale,
      area: screenArea,
      isCurrent: () =>
          !_isDisposed &&
          channel == _viewChannel &&
          layerRenderBox.attached &&
          layerRenderBox.hasSize &&
          isSeenAsItIs,
      capture: (final area) async {
        final result = await channel.invokeMethod<Map<Object?, Object?>>(
          GlassChannelMethod.sample,
          <String, Object>{
            GlassChannelKey.scale: scale,
            GlassChannelKey.area: encodeChannelRect(area),
          },
        );
        return decodeNativePixelSample(result, region: area);
      },
    );
    if (_isDisposed || channel != _viewChannel) return null;
    final sample = raw?.inRegion(
      raw.region == screenArea
          ? layerArea
          : MatrixUtils.inverseTransformRect(transform, raw.region),
    );
    if (sample != null && !_readNativeMaterial && isSeenAsItIs) {
      _readNativeMaterial = true;
      markLayerNeedsPaint();
    }
    return sample;
  }

  @override
  int? get backdropRevision {
    final Object? box = _layerRenderBox;
    return box is GlassBackdropRevision ? box.backdropRevision : null;
  }

  /// Discard a platform view when switching renderers.
  void detachPlatformView() {
    _mountedGlass = false;
    _readNativeMaterial = false;
    _pendingMaterialTraits.clear();
    _legibility.clearMaterialTraits();
    _legibility.clearNativeOpenings();
    _viewChannel?.setMethodCallHandler(null);
    _viewChannel = null;
  }

  /// Connects to the platform view created with [viewId].
  void attachPlatformView(final int viewId) {
    if (_isDisposed) return;
    // A recreated view gets a new channel; the old one stops answering.
    detachPlatformView();
    final MethodChannel channel = MethodChannel(
      moltenGlassViewChannelName(viewId),
    );
    channel.setMethodCallHandler(handleNativeCall);
    _viewChannel = channel;
    _mountedGlass = false;
    _paintedMaterial = false;
    _readNativeMaterial = false;
    _lastSentGeometry = null;
    flushToNativeView();
    unawaited(_waitForMaterial(channel));
  }

  Future<void> _waitForMaterial(final MethodChannel channel) async {
    try {
      // No: a later wait took this one's place, or the view went away
      // before it reached a window. A host that only says it's done answers
      // nothing, which counts as yes.
      final bool mounted =
          await channel.invokeMethod<bool>(
            GlassChannelMethod.waitForMaterial,
          ) ??
          true;
      if (!mounted) return;
    } on MissingPluginException {
      // A host without this method can only signal creation.
    } on PlatformException catch (error) {
      const message = 'molten_glass: material notification failed: ';
      debugPrint('$message$error');
    }
    if (_isDisposed || !identical(channel, _viewChannel)) return;
    _mountedGlass = true;
    for (final member in members.whereType<GlassMaterialObserver>()) {
      member.nativeMounted();
    }
    markLayerNeedsPaint();
    for (final member in members.whereType<RenderObject>()) {
      member.markNeedsPaint();
    }
    _legibility.viewAttached();
    final pendingTraits = Map.of(_pendingMaterialTraits);
    _pendingMaterialTraits.clear();
    pendingTraits.forEach(_legibility.materialTraitChanged);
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
    final MethodChannel channel,
    final Map<String, Object?> payload,
  ) async {
    const String updateNotDelivered = 'molten_glass: update not delivered: ';
    const String updateFailed = 'molten_glass: update failed: ';
    try {
      await channel.invokeMethod<void>(GlassChannelMethod.update, payload);
    } on MissingPluginException catch (error) {
      debugPrint('$updateNotDelivered$error');
    } on PlatformException catch (error) {
      debugPrint('$updateFailed$error');
    }
  }

  /// Handles touch and material events coming back from the platform view.
  Future<void> handleNativeCall(final MethodCall call) async {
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
      case GlassChannelMethod.materialTraitChanged:
        final trait = GlassMaterialTraitEvent.decode(arguments);
        if (trait == null || renderPath != GlassRenderPath.native) return;
        if (_mountedGlass) {
          _legibility.materialTraitChanged(identifier, trait);
        } else {
          final previous = _pendingMaterialTraits[identifier];
          if (previous == null || trait.eventMicros >= previous.eventMicros) {
            _pendingMaterialTraits[identifier] = trait;
          }
        }
    }
  }

  /// Stops sampling and listening to the platform view, and forgets the
  /// elements.
  void dispose() {
    _isDisposed = true;
    _legibility.dispose();
    detachPlatformView();
    _membersByIdentifier.clear();
  }
}

/// Decodes the native view's answer to `sample`: RGBA bytes of the screen
/// area that was asked for, which is [region] in the layer's own
/// coordinates. Each axis has its own pixels per layer unit.
GlassPixelSample? decodeNativePixelSample(
  final Map<Object?, Object?>? result, {
  required final Rect region,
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
