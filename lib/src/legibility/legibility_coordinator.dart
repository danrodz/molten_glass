import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../glass_layer_member.dart';
import '../glass_member_geometry.dart';
import '../imitation/glass_imitation_appearance.dart';
import '../render_box_on_screen.dart';
import 'legibility_math.dart';
import 'legibility_sampler.dart';
import 'legibility_state.dart';

/// The time between two legibility samples of one layer while its glass
/// moves or samples keep changing something.
const Duration legibilitySampleInterval = Duration(milliseconds: 250);

/// The longest time between two samples while nothing changes. Sampling
/// continues at this pace on a still screen, because what is behind the
/// glass can change without the glass moving.
const Duration legibilityIdleSampleInterval = Duration(seconds: 2);

/// How much longer the next wait is after a sample that changed nothing (or
/// failed), up to [legibilityIdleSampleInterval].
const int legibilityIdleBackoffFactor = 2;

/// Captured pixels per logical pixel for legibility sampling. At half a
/// pixel per point, thin dark detail next to a label (the edge band's
/// refraction) averaged away and the planner saw about 0.4 more contrast
/// than the screen showed; one pixel per point keeps it. The capture covers
/// only the layer's area.
const double legibilitySampleScale = 1;

/// After a legibility change, how long before the next sample: the screen
/// capture can show the frame before the change, and undoing the wrong
/// overlay would flip the label back.
const Duration legibilitySettleTime = Duration(milliseconds: 500);

/// Smallest overlay change worth repainting for; below it, sampling noise
/// would keep the layer repainting and re-sampling forever.
const double overlayOpacityChangeThreshold = 0.04;

/// Smallest label opacity change worth repainting for.
const double labelOpacityChangeThreshold = 0.05;

/// Whether [next] differs from [current] enough to apply: a different label
/// color or overlay side, or a clearly different overlay or label opacity.
bool isMaterialLegibilityChange(
  GlassLegibilityState current,
  GlassLegibilityState next,
) {
  if (current.plan.foreground != next.plan.foreground) return true;
  final bool currentHasOverlay = current.plan.overlayOpacity > 0;
  final bool nextHasOverlay = next.plan.overlayOpacity > 0;
  if (currentHasOverlay != nextHasOverlay) return true;
  if (nextHasOverlay && current.plan.overlayColor != next.plan.overlayColor) {
    return true;
  }
  final double overlayChange =
      (current.plan.overlayOpacity - next.plan.overlayOpacity).abs();
  if (overlayChange >= overlayOpacityChangeThreshold) return true;
  return (current.labelOpacity - next.labelOpacity).abs() >=
      labelOpacityChangeThreshold;
}

/// What the legibility coordinator needs from the glass layer it serves.
abstract interface class GlassLegibilityHost {
  /// The layer's render object; null unless it is attached.
  RenderBox? get layerRenderBox;

  /// The geometry painted in the last frame.
  List<GlassMemberGeometry> get latestGeometry;

  /// Every registered element.
  Iterable<GlassLayerMember> get members;

  /// The element registered under [identifier], if any.
  GlassLayerMember? memberFor(int identifier);

  /// Whether the layer is seen as it is right now (nothing over it, nothing
  /// moving over it), so a capture shows what is behind its glass.
  bool get isSeenAsItIs;

  /// The layer's area as on screen, at [scale] pixels per logical pixel, or
  /// null when it can't be read right now.
  Future<GlassPixelSample?> capturePixels(double scale);
}

/// Keeps the labels of one glass layer readable: decides when to sample
/// what is behind them and plans each element from the sample.
///
/// Samples run from a timer, not from frames: a still screen produces no
/// frames, and a change just applied must still be checked once it shows.
/// The wait starts at [legibilitySampleInterval] and grows by
/// [legibilityIdleBackoffFactor] up to [legibilityIdleSampleInterval] while
/// samples change nothing; movement, a request change or coming back into
/// view brings it down again. Nothing is sampled while the layer can't be
/// seen as it is (another route over it or animating over it, tickers off,
/// the app in the background), since a capture then shows something else.
class GlassLegibilityCoordinator {
  /// Creates a coordinator for [host]'s layer.
  GlassLegibilityCoordinator(this._host);

  final GlassLegibilityHost _host;
  Duration _interval = legibilitySampleInterval;
  Timer? _timer;
  Duration? _dueAt;
  final Stopwatch _clock = Stopwatch()..start();
  bool _isSettling = false;
  bool _wasHidden = false;
  bool _isSampleInFlight = false;
  bool _isSamplingAllowed = true;
  bool _isDisposed = false;
  List<GlassMemberGeometry> _lastSampledGeometry =
      const <GlassMemberGeometry>[];
  Rect? _lastSampledScreenArea;
  bool _isScreenWatchScheduled = false;

  /// Whether the layer is seen as it is, so a capture shows what is behind
  /// its glass. While false nothing is sampled and the plans stay as they
  /// were; turning true samples again soon.
  bool get isSamplingAllowed => _isSamplingAllowed;
  set isSamplingAllowed(bool value) {
    if (value == _isSamplingAllowed) return;
    _isSamplingAllowed = value;
    if (!value) {
      _cancelTimer();
      return;
    }
    // Back in view: what is behind may have changed while hidden.
    _interval = legibilitySampleInterval;
    _sampleWithin(legibilitySampleInterval);
  }

  /// The layer painted: if the glass moved within the layer since the last
  /// sample, sample again at the short pace.
  void didPaint() {
    if (!listEquals(_host.latestGeometry, _lastSampledGeometry)) {
      _interval = legibilitySampleInterval;
    }
    _sampleWithin(_interval);
    _watchScreenAreaAfterNextFrame();
  }

  // A layer can move on screen without painting: a lone element's geometry
  // is in its own layer's coordinates, and inside a list item or behind any
  // other repaint boundary the layer is moved, not repainted. So after every
  // frame that happens anyway (this never requests one), compare where the
  // layer is with where it was when last sampled.
  void _watchScreenAreaAfterNextFrame() {
    if (_isDisposed || _isScreenWatchScheduled) return;
    _isScreenWatchScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((Duration _) {
      _isScreenWatchScheduled = false;
      if (_isDisposed) return;
      if (_layerScreenArea() != _lastSampledScreenArea) {
        _interval = legibilitySampleInterval;
        _sampleWithin(_interval);
      }
      _watchScreenAreaAfterNextFrame();
    });
  }

  /// An element's request changed (Increase Contrast, Reduce Transparency,
  /// the appearance, its label color): plan it right after this frame.
  void requestChanged() {
    _interval = legibilitySampleInterval;
    _sampleWithin(Duration.zero);
  }

  /// The native view attached and can be sampled.
  void viewAttached() {
    _interval = legibilitySampleInterval;
    _sampleWithin(legibilitySampleInterval);
  }

  /// Samples and applies now. Widget tests run under fake time, where the
  /// timed sampling's pixel read-back never completes; tests call this
  /// inside `tester.runAsync` (through `GlassLegibilityTesting.sampleNow`).
  Future<void> sampleNow() => _sample();

  /// Stops sampling for good.
  void dispose() {
    _isDisposed = true;
    _cancelTimer();
  }

  bool get _wantsSamples {
    if (_isDisposed || !_isSamplingAllowed) return false;
    return _host.members.any(
      (GlassLayerMember member) => member.legibilityRequest != null,
    );
  }

  // Makes sure a sample runs within [delay]: keeps an earlier one, replaces
  // a later one. While a change settles, its own check comes first.
  void _sampleWithin(Duration delay) {
    if (!_wantsSamples || _isSettling) return;
    final Duration dueAt = _clock.elapsed + delay;
    final Duration? currentDueAt = _dueAt;
    final bool earlierAlreadyDue =
        _timer != null && currentDueAt != null && currentDueAt <= dueAt;
    if (earlierAlreadyDue) return;
    _startTimer(delay);
  }

  // A change was just applied: the next sample waits for it to show, even
  // though the change's own repaint asks for one sooner.
  void _checkAfterSettling() {
    _interval = legibilitySampleInterval;
    _isSettling = true;
    _startTimer(legibilitySettleTime);
  }

  // A wait longer than the settle time is watched over its last stretch
  // (see [_watchBeforeCapture]); a shorter one just runs out.
  void _startTimer(Duration delay) {
    _timer?.cancel();
    _dueAt = _clock.elapsed + delay;
    final Duration quietStretch = delay - legibilitySettleTime;
    if (quietStretch <= Duration.zero) {
      _timer = Timer(delay, _onDue);
      return;
    }
    _timer = Timer(
      quietStretch,
      () => _watchBeforeCapture(legibilitySettleTime),
    );
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
    _dueAt = null;
    _isSettling = false;
  }

  void _onDue() {
    _timer = null;
    _dueAt = null;
    _isSettling = false;
    if (!_wantsSamples) return;
    if (!_host.isSeenAsItIs) {
      _waitWhileHidden();
      return;
    }
    if (_wasHidden) {
      // Whatever covered the layer may still be fading out; a popup on an
      // outer navigator moves no animation the layer can watch.
      _wasHidden = false;
      _checkAfterSettling();
      return;
    }
    if (_isSampleInFlight) {
      _sampleWithin(_interval);
      return;
    }
    unawaited(_sample());
  }

  // Over the last [left] before a capture that follows a quiet stretch,
  // every short interval: the layer isn't told
  // when a route on an outer navigator opens and closes, so a dialog shown
  // and dismissed between two samples would still be fading out at the
  // capture. Watching the gate over the last settle time catches it, and
  // the covered path then waits for the fade-out.
  void _watchBeforeCapture(Duration left) {
    _timer = null;
    if (!_wantsSamples) {
      _dueAt = null;
      return;
    }
    if (!_host.isSeenAsItIs) {
      _waitWhileHidden();
      return;
    }
    if (left <= Duration.zero) {
      _onDue();
      return;
    }
    final Duration step = left < legibilitySampleInterval
        ? left
        : legibilitySampleInterval;
    _timer = Timer(step, () => _watchBeforeCapture(left - step));
  }

  // Covered by something the layer isn't told about: look again soon,
  // without capturing.
  void _waitWhileHidden() {
    _wasHidden = true;
    _startTimer(legibilitySampleInterval);
  }

  void _waitLonger() {
    final Duration longer = _interval * legibilityIdleBackoffFactor;
    _interval = longer > legibilityIdleSampleInterval
        ? legibilityIdleSampleInterval
        : longer;
    _sampleWithin(_interval);
  }

  Future<void> _sample() async {
    if (_isDisposed) return;
    _isSampleInFlight = true;
    try {
      final List<GlassMemberGeometry> geometry = _host.latestGeometry;
      final Rect? screenArea = _layerScreenArea();
      final Set<int> heldAtCapture = _heldMembers(geometry);
      final GlassPixelSample? sample = await _host.capturePixels(
        legibilitySampleScale,
      );
      if (_isDisposed) return;
      // Covered or paused while the capture ran: it may show what covered
      // the glass rather than what is behind it.
      if (!_isSamplingAllowed) return;
      if (!_host.isSeenAsItIs) {
        _waitWhileHidden();
        return;
      }
      if (sample == null) {
        // No view or nothing drawn yet: try again, less often each time.
        _waitLonger();
        return;
      }
      final bool changedSomething = applySample(
        sample,
        geometry: geometry,
        skippedMembers: heldAtCapture,
      );
      _lastSampledGeometry = geometry;
      _lastSampledScreenArea = screenArea;
      if (changedSomething) {
        _checkAfterSettling();
        return;
      }
      _waitLonger();
    } on Object catch (error) {
      debugPrint('molten_glass: legibility sample failed: $error');
      _waitLonger();
    } finally {
      _isSampleInFlight = false;
    }
  }

  Rect? _layerScreenArea() {
    final RenderBox? layerRenderBox = _host.layerRenderBox;
    if (layerRenderBox == null || !layerRenderBox.hasSize) return null;
    return layerRenderBox.areaOnScreen;
  }

  Set<int> _heldMembers(List<GlassMemberGeometry> geometry) {
    return <int>{
      for (final GlassMemberGeometry memberGeometry in geometry)
        if (_host.memberFor(memberGeometry.identifier)?.isLegibilityHeld ??
            false)
          memberGeometry.identifier,
    };
  }

  /// Plans every adapting element in [geometry] (where the elements were
  /// when [sample] was captured; the latest geometry when omitted) and
  /// applies the result, except to [skippedMembers] and to elements on hold.
  /// Returns whether any element changed.
  bool applySample(
    GlassPixelSample sample, {
    List<GlassMemberGeometry>? geometry,
    Set<int> skippedMembers = const <int>{},
  }) {
    final RenderBox? layerRenderBox = _host.layerRenderBox;
    if (layerRenderBox == null) return false;
    bool changedSomething = false;
    for (final GlassMemberGeometry memberGeometry
        in geometry ?? _host.latestGeometry) {
      if (skippedMembers.contains(memberGeometry.identifier)) continue;
      final GlassLayerMember? member = _host.memberFor(
        memberGeometry.identifier,
      );
      final GlassLegibilityRequest? request = member?.legibilityRequest;
      if (member == null || request == null) continue;
      if (member.isLegibilityHeld) continue;
      final GlassLegibilityState? next = _nextState(
        member: member,
        request: request,
        geometry: memberGeometry,
        sample: sample,
        layerRenderBox: layerRenderBox,
      );
      if (next == null) continue;
      if (!isMaterialLegibilityChange(member.legibilityState, next)) continue;
      member.applyLegibility(next);
      changedSomething = true;
    }
    return changedSomething;
  }

  // The decision for one element, or null when the sample says nothing
  // about it.
  GlassLegibilityState? _nextState({
    required GlassLayerMember member,
    required GlassLegibilityRequest request,
    required GlassMemberGeometry geometry,
    required GlassPixelSample sample,
    required RenderBox layerRenderBox,
  }) {
    final GlassLegibilityState current = member.legibilityState;
    final List<GlassGlyph> glyphs = member.glyphsIn(layerRenderBox);
    if (glyphs.isEmpty) return _stateWithoutLabels(request, current);
    final List<Color> backgrounds = _backgroundsAround(
      glyphs: glyphs,
      geometry: geometry,
      sample: sample,
      painted: current.plan,
    );
    // No glass shows around the labels at all: only the frosted fallback
    // can be applied.
    if (backgrounds.isEmpty) return _stateWithoutLabels(request, current);
    // Labels the developer colored keep their color; the plan's foreground
    // goes to the others, and the overlay serves every color present.
    final List<Color> developerColors = _developerColors(glyphs);
    final LegibilityPlan plan = planLabels(
      backgrounds: backgrounds,
      target: request.targetFor(
        allGlyphsLarge: glyphs.every((GlassGlyph glyph) => glyph.isLarge),
      ),
      fixedForeground: request.fixedForeground ?? request.frostedForeground,
      developerColors: developerColors,
      hasFreeLabels: glyphs.any((GlassGlyph glyph) => !glyph.hasDeveloperColor),
      freeLabelStrength: _faintestFreeLabel(glyphs),
      previous: current.plan,
      frosted: request.frosted,
    );
    if (!request.disabled) {
      return GlassLegibilityState(plan: plan, labelOpacity: 1);
    }
    return GlassLegibilityState(
      plan: plan,
      labelOpacity: disabledLabelOpacity(
        plan: plan,
        backgrounds: backgrounds,
        target: request.disabledTarget,
        developerColors: developerColors,
      ),
    );
  }

  // What is behind [glyphs]: the ring around them inside the glass, with
  // the overlay [painted] taken out. Glass too tight for that ring (a label
  // 3 pt or less from the edge) is read just outside, through the imitation's
  // tinted appearance. This also serves as an estimate for Apple's glass.
  static List<Color> _backgroundsAround({
    required List<GlassGlyph> glyphs,
    required GlassMemberGeometry geometry,
    required GlassPixelSample sample,
    required LegibilityPlan painted,
  }) {
    final RRect outline = geometry.roundedRectangle;
    final List<Rect> glyphRects = <Rect>[
      for (final GlassGlyph glyph in glyphs) glyph.rect,
    ];
    final List<Color> inside = backgroundSamplesBehindGlyphs(
      sample: sample,
      outline: outline,
      glyphRects: glyphRects,
      overlayColor: painted.overlayColor,
      overlayOpacity: painted.overlayOpacity,
    );
    if (inside.isNotEmpty) return inside;
    final GlassImitationAppearance appearance =
        GlassImitationAppearance.forStyle(geometry.style);
    return <Color>[
      for (final Color backdrop in backgroundSamplesAroundGlass(
        sample: sample,
        outline: outline,
        glyphRects: glyphRects,
      ))
        ...appearance.glassColorsNearEdgeOver(backdrop, tint: geometry.tint),
    ];
  }

  // The colors the developer gave labels, each once.
  static List<Color> _developerColors(List<GlassGlyph> glyphs) {
    return <Color>{
      for (final GlassGlyph glyph in glyphs)
        if (glyph.hasDeveloperColor) ?glyph.color,
    }.toList();
  }

  // How faintly a theme draws the layer's color on the free labels (1 when
  // nothing fades it).
  static double _faintestFreeLabel(List<GlassGlyph> glyphs) {
    double faintest = 1;
    for (final GlassGlyph glyph in glyphs) {
      final Color? color = glyph.color;
      if (glyph.hasDeveloperColor || color == null) continue;
      faintest = math.min(faintest, layerForegroundStrength(color));
    }
    return faintest;
  }

  // Glass with nothing to read (an image, an empty surface) only needs the
  // frosted fallback when the system asks for it.
  static GlassLegibilityState? _stateWithoutLabels(
    GlassLegibilityRequest request,
    GlassLegibilityState current,
  ) {
    final Color? frostedForeground = request.frostedForeground;
    if (frostedForeground == null) {
      if (current.plan.isInitial) return null;
      return GlassLegibilityState.initial;
    }
    return GlassLegibilityState(
      plan: LegibilityPlan(
        foreground: frostedForeground,
        overlayColor: overlayFor(frostedForeground),
        overlayOpacity: frostedOverlayOpacity,
        expectedContrast: 0,
      ),
      labelOpacity: 1,
    );
  }
}
