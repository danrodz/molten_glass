import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import '../color_math.dart' show contrastRatio, relativeLuminance;
import '../glass_layer_member.dart';
import '../glass_look.dart';
import '../glass_member_geometry.dart';
import '../glass_style.dart';
import '../imitation/glass_imitation_appearance.dart';
import '../imitation/glass_merging.dart';
import '../platform/glass_channel_protocol.dart';
import '../render_box_on_screen.dart';
import 'legibility_math.dart';
import 'legibility_sampler.dart';
import 'legibility_state.dart';
import 'word_film.dart' show needsWordFilm;

/// Below a point of blur the page behind the glass shows its own lines.
const double _sharpLookBlur = 1;
const double _sharpLookSampleScale = 3;

/// The pixels a point at which a layer is read. One pixel a point is enough
/// behind a blur. A look that barely blurs shows the page sharp, and at one
/// pixel a point its thin bright lines average away and the plan expects more
/// contrast than the screen shows. Our own drawing reads such a layer at the
/// screen's density, up to 3.
@visibleForTesting
double legibilitySampleScaleFor(
  final List<GlassMemberGeometry> geometry, {
  required final bool paintsFlutter,
  required final double devicePixelRatio,
}) {
  if (!paintsFlutter ||
      !geometry.any(
        (final piece) => piece.appearance.look.blur < _sharpLookBlur,
      )) {
    return legibilitySampleScale;
  }
  return devicePixelRatio.clamp(legibilitySampleScale, _sharpLookSampleScale);
}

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
/// refraction) averages away and the planner expects more contrast than the
/// screen shows; one pixel per point keeps it. The capture covers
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

const _darkOnDarkPhoneFallback = Duration(milliseconds: 166);

/// The ink a word keeps until the next reading has been painted, on a page
/// that moves: [held] if it lasts that long at the pace its contrast fell
/// since the reading before ([previousBare] to [heldBare] over
/// [sincePrevious]), firmer if it doesn't. The forecast covers the next
/// [interval] plus the time from a reading to its paint. It never adds paint.
@visibleForTesting
LegibilityPlan firmForNextReading({
  required final LegibilityPlan held,
  required final bool dark,
  required final double heldBare,
  required final double previousBare,
  required final Duration sincePrevious,
  required final Duration interval,
  required final double target,
  required final double Function(Color) bareContrast,
}) {
  final elapsed = sincePrevious.inMicroseconds;
  final drop = previousBare - heldBare;
  if (elapsed <= 0 || drop <= _contrastNoise) return held;
  // Treat the measured fall in the same-signed extreme as a discount on
  // the contrast available through the next capture and paint.
  final horizon = (interval + _readingToPaint).inMicroseconds;
  final remaining = math.max<double>(1, heldBare - drop * horizon / elapsed);
  final discount = remaining / heldBare;
  if (bareContrast(held.foreground) * discount >= target) return held;
  return planFirmInk(
    dark: dark,
    target: target,
    bareContrast: (final ink) => bareContrast(ink) * discount,
    // A forecast alone can thicken ink, but it cannot justify visible paint.
    film: (final ink) => LegibilityPlan(
      foreground: ink,
      overlayColor: held.overlayColor,
      overlayOpacity: 0,
      expectedContrast: bareContrast(ink),
    ),
  );
}

// A fall in contrast smaller than this between two readings is noise.
const double _contrastNoise = .04;

// From a reading to the new ink on the screen, about a frame.
const Duration _readingToPaint = Duration(milliseconds: 20);

/// Estimates the crossover from the material at the trait signal.
Duration nativeCrossoverFromGreen(final bool toDark, final double green) {
  if (toDark) {
    // Below this range, the window read can already look dark while the
    // displayed glass is still light. Use the no-reading deadline.
    if (green < _darkStartTrustedGreen) return _darkOnDarkPhoneFallback;
    final measured = math.min(green, _darkStartHighestGreen);
    return Duration(
      microseconds:
          ((_darkCrossoverPerGreen * measured - _darkCrossoverOffset) *
                  Duration.microsecondsPerMillisecond)
              .round(),
    );
  }
  final double measured = green.clamp(
    _lightStartLowestGreen,
    _lightStartHighestGreen,
  );
  return Duration(
    milliseconds: math.max(
      _lightCrossoverEarliest,
      (_lightCrossoverOffset - _lightCrossoverPerGreen * measured).round(),
    ),
  );
}

// When Apple's glass turns, how long until dark and light ink read the same,
// in milliseconds by the glass's green at the signal: dark phone going dark
// 1.76 × green − 205 between green 185 and 232; light phone going light
// 228 − 1.86 × green, never under 55, between 55 and 96. Under 185 a reading
// isn't what is on screen.
const double _darkStartTrustedGreen = 185;
const double _darkStartHighestGreen = 232;
const double _darkCrossoverPerGreen = 1.76;
const double _darkCrossoverOffset = 205;
const double _lightStartLowestGreen = 55;
const double _lightStartHighestGreen = 96;
const double _lightCrossoverPerGreen = 1.86;
const double _lightCrossoverOffset = 228;
const int _lightCrossoverEarliest = 55;

// A color channel's levels in a capture.
const double _channelLevels = 255;
const double _noLight = 0;

// Apple's Regular turns with its trait up to this height; taller, it
// follows the phone and not the page.
const double _turnsWithTraitUpTo = 60;

// A reading twice its interval old is stale.
const int _staleIntervals = 2;

// A page that reads the same twice in motion is read half as often.
const int _sameBackdropSlowdown = 2;

// How far above the floor a word aims on its own: further when Apple's
// glass has just stopped, a little while ours follows the page.
const double _stoppedNativeLift = .16;
const double _followingLift = .035;

// The share of a word's pixels that must already clear the margin for the
// per-pixel guard to take it.
const double _guardedShare = .75;

const String _cannotReachMessage =
    'molten_glass: the available backing cannot reach the contrast target '
    'for this ink. Check label opacity, fixed colors and the backdrop.';

/// Whether [next] differs from [current] enough to apply: a different label
/// color or overlay side, or a clearly different overlay or label opacity.
bool isMaterialLegibilityChange(
  final GlassLegibilityState current,
  final GlassLegibilityState next,
) {
  if (current.provisional != next.provisional) return true;
  if (current.plan.foreground != next.plan.foreground) return true;
  final bool currentHasOverlay = current.plan.overlayOpacity > 0;
  final bool nextHasOverlay = next.plan.overlayOpacity > 0;
  if (currentHasOverlay != nextHasOverlay) return true;
  if (nextHasOverlay && current.plan.overlayColor != next.plan.overlayColor) {
    final old = current.plan.overlayColor;
    final fresh = next.plan.overlayColor;
    if ((old.r - fresh.r).abs() >= overlayOpacityChangeThreshold ||
        (old.g - fresh.g).abs() >= overlayOpacityChangeThreshold ||
        (old.b - fresh.b).abs() >= overlayOpacityChangeThreshold) {
      return true;
    }
  }
  final double overlayChange =
      (current.plan.overlayOpacity - next.plan.overlayOpacity).abs();
  if (overlayChange >= overlayOpacityChangeThreshold) return true;
  return (current.labelOpacity - next.labelOpacity).abs() >=
      labelOpacityChangeThreshold;
}

/// What the legibility coordinator needs from the glass layer it serves.
abstract interface class GlassLegibilityHost {
  /// Which material the current reading belongs to.
  bool get paintsFlutter;

  /// The material will change once the platform view joins the window.
  bool get waitingForGlass;

  /// The layer's render object; null unless it is attached.
  RenderBox? get layerRenderBox;

  /// The geometry painted in the last frame.
  List<GlassMemberGeometry> get latestGeometry;

  /// The distance at which the Flutter painter joins nearby outlines.
  double? get containerSpacing;

  /// Every registered element.
  Iterable<GlassLayerMember> get members;

  /// The element registered under [identifier], if any.
  GlassLayerMember? memberFor(final int identifier);

  /// Whether the layer is seen as it is right now (nothing over it, nothing
  /// moving over it), so a capture shows what is behind its glass.
  bool get isSeenAsItIs;

  /// Fingerprint of the Flutter paint behind the layer on the current frame.
  int? get backdropRevision;

  /// The layer's area as on screen, at [scale] pixels per logical pixel, or
  /// null when it can't be read right now.
  Future<GlassPixelSample?> capturePixels(
    final double scale, {
    final Set<int> followers = const {},
    final Rect? nativeMaterialArea,
  });
}

/// Keeps the labels of one glass layer readable: decides when to sample
/// what is behind them and plans each element from the sample.
///
/// Idle samples run from a timer. Existing frames also let a settled label
/// follow changes to the Flutter paint behind it without waiting for idle.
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
  final _warned = Expando<bool>();
  // A reversal with little change in the underlying material needs
  // corroboration across one settling window, even with rapid captures.
  static final int _confirmationIntervals =
      legibilitySettleTime.inMilliseconds ~/
      legibilitySampleInterval.inMilliseconds;
  final _reversalIntervals = Expando<int>();
  final _tintSettlesAt = Expando<Duration>();
  final _lastBackdropLuminance = Expando<double>();
  final _previousMotionRead = Expando<_MotionContrastReading>();
  final _inkShortSince = Expando<({int run, Duration since})>();
  final _proposedTurn = Expando<int>();
  final _clearInkHolds = <int, _ClearInkHold>{};
  int _motionRun = 0;
  final _materialTraits = <int, _NativeMaterialTurn>{};

  // The last flip each piece couldn't take when it came, applied as soon as
  // the piece can: Swift reports a flip once and can't send it again.
  final _rememberedTraits = <int, GlassMaterialTraitEvent>{};
  bool _nativeReadAfterFlight = false;
  int? _nativeMotionRevision;
  int? _nativeMotionFrame;
  Duration _interval = legibilitySampleInterval;
  Timer? _timer;
  Duration? _dueAt;
  // The one clock for everything the coordinator decides. On a phone it's
  // the real one. A test in fake time hands its own clock in through
  // [debugClock], so the page's time moves only when the test moves it, as
  // on a phone. Reading the real clock while a test's frames stand still
  // would test a path no phone takes.
  final Stopwatch _stopwatch = Stopwatch()..start();

  /// The clock a test in fake time uses instead of the real one.
  @visibleForTesting
  static Duration Function()? debugClock;

  Duration _pageNow() =>
      (kDebugMode ? debugClock?.call() : null) ?? _stopwatch.elapsed;

  /// The wall clock, in microseconds since the epoch, a test uses instead
  /// of the real one. Only a native trait event's age reads it, once, since
  /// Swift stamps the event with its own wall clock.
  @visibleForTesting
  static int Function()? debugWallClock;

  int _wallNow() =>
      (kDebugMode ? debugWallClock?.call() : null) ??
      DateTime.now().microsecondsSinceEpoch;

  // The zone the coordinator was made in. A reading finishes in whatever
  // zone its capture completes in; a timer it sets there would run on that
  // zone's clock, a real one in a test whose frames are fake.
  final Zone _zone = Zone.current;

  // A timer in the coordinator's own zone, on the same clock as its time.
  Timer _pageTimer(final Duration delay, final void Function() callback) =>
      _zone.createTimer(delay, () => _zone.run(callback));
  bool _isSettling = false;
  bool _wasHidden = false;
  bool _isSampleInFlight = false;
  int _materialGeneration = 0;
  bool _isSamplingAllowed = true;
  bool _isDisposed = false;
  List<GlassMemberGeometry> _lastSampledGeometry =
      const <GlassMemberGeometry>[];
  Rect? _lastSampledScreenArea;
  bool _isScreenWatchScheduled = false;
  Duration? _lastMotionRead;
  int? _lastBackdropRevision;
  int _observedFrame = 0;
  int? _lastBackdropChangeFrame;
  Duration? _previousFrameTime;
  bool _sparseFrames = false;
  int _framesAfterPress = 0;
  bool _motionReadPending = false;
  bool _openingNeedsConfirmation = false;
  final _firstNativeOpeningReads = <int>{};
  final _confirmedNativeOpenings = <int>{};
  final _paintedArrivalReads = <int, _PaintedArrivalRead>{};
  final _confirmedPaintedArrivals = <int>{};
  static const _paintedArrivalInterval = Duration(milliseconds: 64);
  static const _paintedArrivalColorTolerance = .025;
  bool _ignoreInkRepaint = false;
  int? _lastMotionBackdrop;
  bool _sameMotionBackdrop = false;
  static const _motionEvidenceFrames = 2;
  static const _sparseFrameInterval = Duration(milliseconds: 50);
  static const _motionReadInterval = Duration(milliseconds: 96);
  static const _clearMotionReadInterval = Duration(milliseconds: 50);
  static const _nativeMotionReadInterval = Duration(milliseconds: 192);
  static const _motionSwitchMargin = .035;
  // How long a road or a marker takes to cross under a word while the
  // page moves. A shorter need isn't a reason for our Regular to turn.
  static const _roadCrossingTime = Duration(milliseconds: 250);
  static const _compactTurnReserve = .65;
  static const _backdropLuminanceNoise = .006;

  /// Clear keeps its whole backing through the first usable native reading.
  bool keepsNativeOpeningWhole(final int identifier) =>
      !_host.paintsFlutter &&
      !_confirmedNativeOpenings.contains(identifier) &&
      _host.latestGeometry.any(
        (final piece) =>
            piece.identifier == identifier &&
            piece.style == GlassStyle.clear &&
            piece.tint == null,
      ) &&
      !(_host.memberFor(identifier)?.legibilityRequest?.frosted ?? true);

  static const _materialTurnDuration = Duration(milliseconds: 400);
  static const _darkOnLightPhone = Duration(milliseconds: 115);
  static const _lightOnLightPhone = Duration(milliseconds: 55);
  static const _lightOnDarkPhone = Duration(milliseconds: 40);

  /// Uses the native event time to keep the ink with the visible material.
  void materialTraitChanged(
    final int identifier,
    final GlassMaterialTraitEvent event,
  ) {
    final member = _host.memberFor(identifier);
    if (member == null || !_acceptsMaterialTrait(identifier, member)) {
      // A flip the piece can't take is remembered whole, and the turn before
      // it goes: half kept, it would turn the next real flip away as a
      // repeat. It's applied when the piece can take turns again.
      removeMaterialTrait(identifier);
      final remembered = _rememberedTraits[identifier];
      if (remembered == null || remembered.eventMicros < event.eventMicros) {
        _rememberedTraits[identifier] = event;
      }
      return;
    }
    _rememberedTraits.remove(identifier);
    final previous = _materialTraits[identifier];
    if (previous != null &&
        (event.eventMicros <= previous.event.eventMicros ||
            !event.initial &&
                event.darkMaterial == previous.event.darkMaterial)) {
      return;
    }
    removeMaterialTrait(identifier);
    final turn = _NativeMaterialTurn(event);
    _materialTraits[identifier] = turn;
    final displayed = member.legibilityState;
    if (event.darkMaterial != displayed.plan.usesDarkForeground) {
      // The initial material receipt still permits an already scheduled
      // opening measurement. The trait itself issues no read or repaint.
      turn.needsReading =
          event.initial &&
          (displayed.provisional ||
              displayed.confirming ||
              displayed.plan.isInitial);
      return;
    }
    // The event's time comes from the native side's wall clock, the one
    // reading of the real clock: its age when it got here. From then on it
    // ages on the page's clock like everything else.
    final age = Duration(
      microseconds: math.max(0, _wallNow() - event.eventMicros),
    );
    final receivedAt = _pageNow();
    Duration ageNow() => age + (_pageNow() - receivedAt);
    final crossover = switch ((event.darkMaterial, event.darkAppearance)) {
      (true, false) => _darkOnLightPhone,
      (true, true) => _darkOnDarkPhoneFallback,
      (false, false) => _lightOnLightPhone,
      (false, true) => _lightOnDarkPhone,
    };
    void setInk(final bool light) {
      if (!identical(_materialTraits[identifier], turn) ||
          !_acceptsMaterialTrait(identifier, member)) {
        return;
      }
      final ink = light ? lighteningOverlay : darkeningOverlay;
      member.applyLegibility(
        GlassLegibilityState(
          plan: LegibilityPlan(
            foreground: ink,
            overlayColor: overlayFor(ink),
            overlayOpacity: 0,
            expectedContrast: 0,
          ),
          labelOpacity: 1,
        ),
      );
    }

    void applyCrossover() {
      if (!identical(_materialTraits[identifier], turn) || turn.didSwitch) {
        return;
      }
      turn.didSwitch = true;
      setInk(event.darkMaterial);
    }

    void scheduleCrossover(final Duration offset) {
      turn.crossover?.cancel();
      final remaining = offset - ageNow();
      if (remaining <= Duration.zero) {
        applyCrossover();
      } else {
        turn.crossover = _pageTimer(remaining, applyCrossover);
      }
    }

    if (event.initial) {
      applyCrossover();
    } else {
      if (age < crossover) setInk(!event.darkMaterial);
      scheduleCrossover(crossover);
      if (!turn.didSwitch && event.darkMaterial == event.darkAppearance) {
        unawaited(
          _readMaterialStart(identifier, member, turn).then((final green) {
            if (green == null ||
                turn.didSwitch ||
                !identical(_materialTraits[identifier], turn)) {
              return;
            }
            scheduleCrossover(
              nativeCrossoverFromGreen(event.darkMaterial, green),
            );
          }),
        );
      }
    }
    if (!event.initial && age < _materialTurnDuration) {
      turn.settle = _pageTimer(_materialTurnDuration - age, () {
        turn.settle = null;
        _readSettledMaterial(turn);
      });
    } else {
      _readSettledMaterial(turn);
    }
  }

  Future<double?> _readMaterialStart(
    final int identifier,
    final GlassLayerMember member,
    final _NativeMaterialTurn turn,
  ) async {
    if (!_isSamplingAllowed || !_host.isSeenAsItIs) return null;
    final layer = _host.layerRenderBox;
    if (layer == null) return null;
    final geometry = _host.latestGeometry;
    final matching = geometry.where(
      (final piece) => piece.identifier == identifier,
    );
    if (matching.isEmpty) return null;
    final piece = matching.first;
    final labels = member
        .glyphsIn(layer)
        .map((final glyph) => glyph.rect)
        .toList();
    if (labels.isEmpty) return null;
    final neighbors = [
      for (final other in geometry)
        if (other.identifier != identifier) ...other.labelBounds,
    ];
    try {
      final sample = await _host.capturePixels(
        legibilitySampleScale,
        nativeMaterialArea: piece.displayedBounds,
      );
      if (sample == null ||
          !identical(_materialTraits[identifier], turn) ||
          !_isSamplingAllowed ||
          !_host.isSeenAsItIs) {
        return null;
      }
      final colors = [
        for (final label in labels)
          ...backgroundSamplesBehindGlyphs(
            sample: sample,
            outline: piece.roundedRectangle,
            glyphRects: labels,
            focus: label,
            visibleClip: piece.visibleClip,
            neighboringLabels: neighbors,
            overlayColor: darkeningOverlay,
            overlayOpacity: 0,
          ),
      ];
      if (colors.isEmpty) return null;
      final green = colors.fold<double>(
        0,
        (final sum, final color) => sum + color.g,
      );
      return green * _channelLevels / colors.length;
    } on Object {
      return null;
    }
  }

  void _readSettledMaterial(final _NativeMaterialTurn turn) {
    turn.needsReading = true;
    if (!_wantsSamples) return;
    if (_isSampleInFlight) {
      _nativeReadAfterFlight = true;
    } else {
      _startTimer(Duration.zero);
    }
  }

  /// Whether the current renderer has a native observation for this piece.
  bool hasMaterialTrait(final int identifier) =>
      !_host.paintsFlutter && _materialTraits.containsKey(identifier);

  void _applyRememberedTraits() {
    for (final MapEntry(key: identifier, value: event)
        in _rememberedTraits.entries.toList()) {
      final member = _host.memberFor(identifier);
      if (member == null || !_acceptsMaterialTrait(identifier, member)) {
        continue;
      }
      _rememberedTraits.remove(identifier);
      materialTraitChanged(identifier, event);
    }
  }

  /// How many flips are remembered for pieces that can't take them yet.
  int get rememberedTraitCount => _rememberedTraits.length;

  /// Forgets a flip remembered for a piece that left the layer.
  void forgetRememberedTrait(final int identifier) =>
      _rememberedTraits.remove(identifier);

  /// Forgets a native piece and cancels its scheduled ink.
  void removeMaterialTrait(final int identifier) {
    final turn = _materialTraits.remove(identifier);
    turn?.crossover?.cancel();
    turn?.settle?.cancel();
  }

  /// Discards observations belonging to a replaced platform view.
  void clearMaterialTraits() {
    _nativeReadAfterFlight = false;
    _nativeMotionRevision = null;
    _nativeMotionFrame = null;
    for (final identifier in _materialTraits.keys.toList()) {
      removeMaterialTrait(identifier);
    }
    _rememberedTraits.clear();
  }

  void _firmNativeWhiteDuringMotion(final int? revision, final int frame) {
    if (_host.paintsFlutter ||
        _materialTraits.isEmpty ||
        !_isSamplingAllowed ||
        !_host.isSeenAsItIs) {
      _nativeMotionRevision = null;
      _nativeMotionFrame = null;
      return;
    }
    if (revision == null || revision == _nativeMotionRevision) return;
    _nativeMotionRevision = revision;
    final preceding = _nativeMotionFrame;
    _nativeMotionFrame = frame;
    if (preceding == null || frame - preceding > _motionEvidenceFrames) return;
    for (final entry in _materialTraits.entries) {
      final member = _host.memberFor(entry.key);
      if (member == null ||
          !_acceptsMaterialTrait(entry.key, member) ||
          !entry.value.event.darkMaterial ||
          entry.value.settle != null) {
        continue;
      }
      final state = member.legibilityState;
      final plan = state.plan;
      if (plan.usesDarkForeground || plan.foreground == lighteningOverlay) {
        continue;
      }
      member.applyLegibility(
        GlassLegibilityState(
          plan: LegibilityPlan(
            foreground: lighteningOverlay,
            overlayColor: plan.overlayColor,
            overlayOpacity: plan.overlayOpacity,
            expectedContrast: plan.expectedContrast,
          ),
          labelOpacity: state.labelOpacity,
        ),
      );
    }
  }

  /// Cancels confirmation work when a member or its view goes away.
  void removeNativeOpening(final int identifier) {
    _firstNativeOpeningReads.remove(identifier);
    _confirmedNativeOpenings.remove(identifier);
    _paintedArrivalReads.remove(identifier)?.check.cancel();
    _confirmedPaintedArrivals.remove(identifier);
  }

  /// Retires the observations from a platform view about to be replaced.
  void clearNativeOpenings() {
    _firstNativeOpeningReads.clear();
    _confirmedNativeOpenings.clear();
    for (final reading in _paintedArrivalReads.values) {
      reading.check.cancel();
    }
    _paintedArrivalReads.clear();
    _confirmedPaintedArrivals.clear();
  }

  bool _paintedArrivalIsConfirmed(
    final int identifier,
    final List<Color> ring,
  ) {
    if (_confirmedPaintedArrivals.contains(identifier)) return true;
    final (red, green, blue) = ring.fold(
      (_noLight, _noLight, _noLight),
      (final sums, final color) =>
          (sums.$1 + color.r, sums.$2 + color.g, sums.$3 + color.b),
    );
    final channels = (
      red / ring.length,
      green / ring.length,
      blue / ring.length,
    );
    final last = _paintedArrivalReads[identifier];
    // A second capture in the same compositor frame proves nothing.
    if (last?.check.isActive ?? false) return false;
    if (last != null &&
        (last.color.$1 - channels.$1).abs() <= _paintedArrivalColorTolerance &&
        (last.color.$2 - channels.$2).abs() <= _paintedArrivalColorTolerance &&
        (last.color.$3 - channels.$3).abs() <= _paintedArrivalColorTolerance) {
      _paintedArrivalReads.remove(identifier);
      _confirmedPaintedArrivals.add(identifier);
      return true;
    }
    final check = _pageTimer(_paintedArrivalInterval, () {
      if (_isDisposed ||
          _host.paintsFlutter ||
          _host.memberFor(identifier) == null) {
        return;
      }
      _isSettling = false;
      _sampleWithin(Duration.zero);
    });
    _paintedArrivalReads[identifier] = _PaintedArrivalRead(channels, check);
    return false;
  }

  bool _acceptsMaterialTrait(
    final int identifier,
    final GlassLayerMember member,
  ) {
    if (_isDisposed ||
        _host.paintsFlutter ||
        _host.memberFor(identifier) != member) {
      return false;
    }
    final request = member.legibilityRequest;
    final layer = _host.layerRenderBox;
    if (request == null ||
        request.fixedForeground != null ||
        request.frosted ||
        request.disabled ||
        layer == null) {
      return false;
    }
    final compactRegular = _host.latestGeometry.any(
      (final piece) =>
          piece.identifier == identifier &&
          piece.style == GlassStyle.regular &&
          piece.tint == null &&
          piece.bounds.height <= _turnsWithTraitUpTo,
    );
    if (!compactRegular) return false;
    final glyphs = member.glyphsIn(layer);
    return glyphs.isNotEmpty &&
        !glyphs.any((final glyph) => glyph.hasDeveloperColor);
  }

  bool _canFollowBackdrop(final GlassMemberGeometry piece) {
    final member = _host.memberFor(piece.identifier);
    final request = member?.legibilityRequest;
    if (_host.waitingForGlass ||
        request == null ||
        request.fixedForeground != null ||
        request.frosted ||
        request.disabled ||
        member == null ||
        keepsNativeOpeningWhole(piece.identifier) ||
        _traitFor(piece.identifier, member) != null ||
        !member.canFollowBackdrop ||
        member.legibilityState.provisional ||
        member.legibilityState.confirming ||
        member.legibilityState.plan.isInitial) {
      return false;
    }
    return true;
  }

  _NativeMaterialTurn? _traitFor(
    final int identifier,
    final GlassLayerMember member,
  ) {
    final turn = _materialTraits[identifier];
    return turn != null && _acceptsMaterialTrait(identifier, member)
        ? turn
        : null;
  }

  /// Whether the layer is seen as it is, so a capture shows what is behind
  /// its glass. While false nothing is sampled and the plans stay as they
  /// were; turning true samples again soon.
  bool get isSamplingAllowed => _isSamplingAllowed;
  set isSamplingAllowed(final bool value) {
    if (value == _isSamplingAllowed) return;
    _isSamplingAllowed = value;
    if (!value) {
      _cancelTimer();
      _clearInkHoldsNow();
      return;
    }
    // Back in view: what is behind may have changed while hidden.
    _interval = legibilitySampleInterval;
    _sampleWithin(legibilitySampleInterval);
  }

  /// The layer painted: if the glass moved within the layer since the last
  /// sample, sample again at the short pace.
  void didPaint({final bool firstMountedPaint = false}) {
    if (!listEquals(_host.latestGeometry, _lastSampledGeometry)) {
      _interval = legibilitySampleInterval;
    }
    // Give the compositor a refresh after submitting the mounted view.
    // An arrival is separate from the ordinary quiet sampling rhythm.
    const arrivalReadDelay = Duration(milliseconds: 32);
    _sampleWithin(firstMountedPaint ? arrivalReadDelay : _interval);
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
    SchedulerBinding.instance.addPostFrameCallback((final Duration time) {
      _isScreenWatchScheduled = false;
      if (_isDisposed) return;
      final frame = ++_observedFrame;
      final precedingTime = _previousFrameTime;
      _previousFrameTime = time;
      _sparseFrames =
          precedingTime != null && time - precedingTime >= _sparseFrameInterval;
      if (_layerScreenArea() != _lastSampledScreenArea) {
        _interval = legibilitySampleInterval;
        _sampleWithin(_interval);
      }
      _applyRememberedTraits();
      final revision = _host.backdropRevision;
      _firmNativeWhiteDuringMotion(revision, frame);
      final followers = _host.latestGeometry
          .where(_canFollowBackdrop)
          .map((final piece) => piece.identifier)
          .toSet();
      final pressing = _host.members.any(
        (final member) => !member.canFollowBackdrop,
      );
      final releasing = !pressing && _framesAfterPress > 0;
      if (pressing) {
        _framesAfterPress = _motionEvidenceFrames;
      } else if (releasing) {
        _framesAfterPress--;
      }
      if (followers.isEmpty || releasing) {
        // A pressed piece, entering route or unconfirmed plan can repaint
        // the preceding picture. Its pending motion must not leak into
        // the first eligible frame.
        _lastBackdropRevision = revision;
        _lastBackdropChangeFrame = null;
        _motionRun++;
        _lastMotionBackdrop = null;
        _sameMotionBackdrop = false;
        _motionReadPending = false;
        _ignoreInkRepaint = false;
        _watchScreenAreaAfterNextFrame();
        return;
      }
      if (_ignoreInkRepaint) {
        _lastBackdropRevision = revision;
        _ignoreInkRepaint = false;
      } else if (revision != _lastBackdropRevision) {
        final before = _lastBackdropChangeFrame;
        if (before != null && frame - before <= _motionEvidenceFrames) {
          _motionReadPending = true;
        } else {
          _motionRun++;
          _lastMotionBackdrop = null;
          _sameMotionBackdrop = false;
        }
        _lastBackdropRevision = revision;
        _lastBackdropChangeFrame = frame;
      }
      var readInterval = _nativeMotionReadInterval;
      if (_host.paintsFlutter) {
        // Clear's live film and ink finish the turn together. Its last
        // reading needs to land before the screen comes to rest.
        final clearIsFollowing = _host.latestGeometry.any(
          (final piece) =>
              piece.appearance.look.style == GlassStyle.clear &&
              followers.contains(piece.identifier),
        );
        readInterval = clearIsFollowing || _sparseFrames
            ? _clearMotionReadInterval
            : _motionReadInterval;
        if (_sameMotionBackdrop) readInterval *= _sameBackdropSlowdown;
      }
      if (_wantsSamples &&
          !_wasHidden &&
          !_isSampleInFlight &&
          _host.isSeenAsItIs &&
          _motionReadPending &&
          (_lastMotionRead == null ||
              time - _lastMotionRead! >= readInterval)) {
        _motionReadPending = false;
        _lastMotionRead = time;
        unawaited(
          _sample(
            followers: followers,
            motionTiming: (sampledAt: time, interval: readInterval),
          ),
        );
      }
      _watchScreenAreaAfterNextFrame();
    });
  }

  double _sampleScaleFor(final List<GlassMemberGeometry> geometry) {
    final view = _host.layerRenderBox?.owner?.rootNode;
    return legibilitySampleScaleFor(
      geometry,
      paintsFlutter: _host.paintsFlutter,
      devicePixelRatio: view is RenderView
          ? view.flutterView.devicePixelRatio
          : legibilitySampleScale,
    );
  }

  /// The next frame of a moving page reads it, without waiting for the
  /// motion pace.
  void _readOnNextFrame() {
    _motionReadPending = true;
    _lastMotionRead = null;
  }

  /// An element's request changed (Increase Contrast, Reduce Transparency,
  /// the appearance, its label color): plan it right after this frame.
  void requestChanged() {
    _clearInkHoldsNow();
    for (final turn in _materialTraits.values) {
      if (turn.settle == null) turn.needsReading = true;
    }
    _interval = legibilitySampleInterval;
    _sampleWithin(Duration.zero);
  }

  /// The native view attached and can be sampled.
  void viewAttached() {
    // A late Flutter reading cannot plan or back off the native material.
    _materialGeneration++;
    _clearInkHoldsNow();
    clearNativeOpenings();
    _lastMotionBackdrop = null;
    _sameMotionBackdrop = false;
    _isSampleInFlight = false;
    _cancelTimer();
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
    _clearInkHoldsNow();
    clearMaterialTraits();
    clearNativeOpenings();
  }

  bool get _wantsSamples {
    if (_isDisposed || !_isSamplingAllowed) return false;
    if (_materialTraits.isNotEmpty && !_host.paintsFlutter) {
      return _host.latestGeometry.any((final piece) {
        final member = _host.memberFor(piece.identifier);
        if (member == null || member.legibilityRequest == null) return false;
        return _traitFor(piece.identifier, member)?.needsReading ?? true;
      });
    }
    return _host.members.any(
      (final GlassLayerMember member) => member.legibilityRequest != null,
    );
  }

  // Makes sure a sample runs within [delay]: keeps an earlier one, replaces
  // a later one. While a change settles, its own check comes first.
  void _sampleWithin(final Duration delay) {
    if (!_wantsSamples || _isSettling) return;
    final Duration dueAt = _pageNow() + delay;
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
  void _startTimer(final Duration delay) {
    _timer?.cancel();
    _dueAt = _pageNow() + delay;
    final Duration quietStretch = delay - legibilitySettleTime;
    if (quietStretch <= Duration.zero) {
      _timer = _pageTimer(delay, _onDue);
      return;
    }
    _timer = _pageTimer(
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
  void _watchBeforeCapture(final Duration left) {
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
    _timer = _pageTimer(step, () => _watchBeforeCapture(left - step));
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

  Future<void> _sample({
    final Set<int> followers = const {},
    final ({Duration sampledAt, Duration interval})? motionTiming,
  }) async {
    if (_isDisposed) return;
    final generation = _materialGeneration;
    _isSampleInFlight = true;
    try {
      final List<GlassMemberGeometry> geometry = _host.latestGeometry;
      final Rect? screenArea = _layerScreenArea();
      final Set<int> heldAtCapture = _heldMembers(geometry);
      final capturedTraits = Map.of(_materialTraits);
      final backingAtCapture = <int, Color>{
        for (final identifier in followers)
          if (_host.memberFor(identifier) case final member?)
            identifier: member.backingColor,
      };
      final GlassPixelSample? sample = await _host.capturePixels(
        _sampleScaleFor(geometry),
        followers: followers,
      );
      if (_isDisposed || generation != _materialGeneration) return;
      // Covered or paused while the capture ran: it may show what covered
      // the glass rather than what is behind it.
      if (!_isSamplingAllowed) return;
      if (!_host.isSeenAsItIs) {
        _waitWhileHidden();
        return;
      }
      if (followers.isNotEmpty) {
        if (sample != null && screenArea == _layerScreenArea()) {
          final backdropColors = _host.paintsFlutter ? <int>[] : null;
          final changed = applySample(
            sample,
            geometry: geometry,
            screenArea: screenArea,
            motionBacking: backingAtCapture,
            motionBackdropColors: backdropColors,
            motionTiming: motionTiming,
          );
          _ignoreInkRepaint |= changed;
          if (backdropColors != null && backdropColors.isNotEmpty) {
            final backdrop = Object.hashAll(backdropColors);
            _sameMotionBackdrop = backdrop == _lastMotionBackdrop;
            _lastMotionBackdrop = backdrop;
          }
        }
        return;
      }
      if (sample == null) {
        // No view or nothing drawn yet: try again, less often each time.
        _waitLonger();
        return;
      }
      for (final entry in _materialTraits.entries) {
        if (!identical(capturedTraits[entry.key], entry.value)) {
          heldAtCapture.add(entry.key);
        }
      }
      _openingNeedsConfirmation = false;
      final bool changedSomething = applySample(
        sample,
        geometry: geometry,
        skippedMembers: heldAtCapture,
        screenArea: screenArea,
        verifyNativeArrival: !_host.paintsFlutter,
      );
      if (!_wantsSamples) {
        _cancelTimer();
        return;
      }
      if (changedSomething) {
        _ignoreInkRepaint = true;
        if (_openingNeedsConfirmation) {
          // The first measurement leaves the same pixels on screen.
          // Read again without waiting for a visual change to settle.
          _isSettling = false;
          _startTimer(Duration.zero);
        } else {
          _checkAfterSettling();
        }
        return;
      }
      _waitLonger();
    } on Object catch (error) {
      if (_isDisposed || generation != _materialGeneration) return;
      const String sampleFailed = 'molten_glass: legibility sample failed: ';
      debugPrint('$sampleFailed$error');
      _waitLonger();
    } finally {
      if (generation == _materialGeneration) {
        _isSampleInFlight = false;
        if (_nativeReadAfterFlight) {
          _nativeReadAfterFlight = false;
          if (_wantsSamples) _startTimer(Duration.zero);
        }
      }
    }
  }

  Rect? _layerScreenArea() {
    final RenderBox? layerRenderBox = _host.layerRenderBox;
    if (layerRenderBox == null || !layerRenderBox.hasSize) return null;
    return layerRenderBox.areaOnScreen;
  }

  Set<int> _heldMembers(final List<GlassMemberGeometry> geometry) {
    final held = <int>{};
    for (final piece in geometry) {
      final member = _host.memberFor(piece.identifier);
      if (member == null) continue;
      final trait = _traitFor(piece.identifier, member);
      if (member.isLegibilityHeld || !(trait?.needsReading ?? true)) {
        held.add(piece.identifier);
      }
    }
    return held;
  }

  /// Plans every adapting element in [geometry] (where the elements were
  /// when [sample] was captured; the latest geometry when omitted) and
  /// applies the result, except to [skippedMembers] and to elements on hold.
  /// Returns whether any element changed.
  bool applySample(
    final GlassPixelSample sample, {
    final List<GlassMemberGeometry>? geometry,
    final Rect? screenArea,
    final Set<int> skippedMembers = const <int>{},
    final Map<int, Color> motionBacking = const {},
    final List<int>? motionBackdropColors,
    final ({Duration sampledAt, Duration interval})? motionTiming,
    final bool verifyNativeArrival = false,
  }) {
    final RenderBox? layerRenderBox = _host.layerRenderBox;
    if (layerRenderBox == null) return false;
    final measured = geometry ?? _host.latestGeometry;
    final area = screenArea ?? _layerScreenArea();
    final previous = {
      for (final shape in _lastSampledGeometry) shape.identifier: shape,
    };
    final layerMoved = area != _lastSampledScreenArea;
    if (motionBacking.isEmpty) {
      _lastSampledGeometry = measured;
      _lastSampledScreenArea = area;
    }
    bool changedSomething = false;
    final restingChoices = <_RestingInkChoice>[];
    final joinedChoices = <int, _RestingInkChoice>{};
    final spacing = _host.containerSpacing;
    final joined =
        _host.paintsFlutter && spacing != null && motionBacking.isEmpty
        ? buildGlassClusters(measured, spacing)
              .where(
                (final cluster) =>
                    cluster.length > 1 &&
                    cluster
                            .map(
                              (final index) => measured[index].appearance.look,
                            )
                            .toSet()
                            .length >
                        1,
              )
              .map(
                (final cluster) => [
                  for (final index in cluster) measured[index].identifier,
                ],
              )
              .toList()
        : const <List<int>>[];
    final joinedMembers = joined.expand((final cluster) => cluster).toSet();
    for (final memberGeometry in measured) {
      final backing = motionBacking[memberGeometry.identifier];
      if (motionBacking.isNotEmpty &&
          (backing == null ||
              !_host.latestGeometry.contains(memberGeometry) ||
              !_canFollowBackdrop(memberGeometry))) {
        continue;
      }
      if (skippedMembers.contains(memberGeometry.identifier)) continue;
      final GlassLayerMember? member = _host.memberFor(
        memberGeometry.identifier,
      );
      final GlassLegibilityRequest? request = member?.legibilityRequest;
      if (member == null || request == null) continue;
      if (member.isLegibilityHeld && backing == null) continue;
      final prior = previous[memberGeometry.identifier];
      if (prior != null && prior.tint?.a != memberGeometry.tint?.a) {
        _tintSettlesAt[member] = _pageNow() + legibilitySettleTime;
      }
      final changed = _applyToMember(
        member: member,
        request: request,
        geometry: memberGeometry,
        moving: prior != null && (layerMoved || prior != memberGeometry),
        sample: sample,
        layerRenderBox: layerRenderBox,
        motionBacking: backing,
        motionBackdropColors: motionBackdropColors,
        motionTiming: motionTiming,
        restingChoices: restingChoices,
        joinedChoices: joinedMembers.contains(memberGeometry.identifier)
            ? joinedChoices
            : null,
        verifyNativeArrival: verifyNativeArrival,
      );
      changedSomething |= changed;
    }
    changedSomething |= _applyRestingChoices(restingChoices);
    changedSomething |= _applyJoinedChoices(joined, joinedChoices);
    return changedSomething;
  }

  bool _applyJoinedChoices(
    final List<List<int>> clusters,
    final Map<int, _RestingInkChoice> choices,
  ) {
    var changed = false;
    for (final cluster in clusters) {
      final group = [for (final identifier in cluster) ?choices[identifier]];
      final sides = group
          .map(
            (final item) => item.member.legibilityState.plan.usesDarkForeground,
          )
          .toSet();
      final allEligible = group.length == cluster.length;
      final canUsePreferred =
          allEligible && group.every((final item) => item.preferred != null);
      final canUseAlternative =
          allEligible && group.every((final item) => item.alternative != null);
      final usePreferred =
          canUsePreferred &&
          (!canUseAlternative ||
              sides.length != 1 ||
              sides.single == group.first.prefersDark);
      for (final item in group) {
        final plan = () {
          if (usePreferred) return item.preferred!;
          if (canUseAlternative) return item.alternative!;
          final keepsSide =
              item.member.legibilityState.plan.usesDarkForeground ==
              item.prefersDark;
          if (keepsSide) return item.preferred ?? item.alternative!;
          return item.alternative ?? item.preferred!;
        }();
        changed |= _applyChange(
          item.member,
          GlassLegibilityState(plan: plan, labelOpacity: 1),
        );
      }
    }
    return changed;
  }

  bool _applyRestingChoices(final List<_RestingInkChoice> choices) {
    var changed = false;
    final remaining = choices.toSet();
    const neighborGap = 24.0;
    while (remaining.isNotEmpty) {
      final first = remaining.first;
      remaining.remove(first);
      final group = [first];
      for (var index = 0; index < group.length; index++) {
        final near = group[index].geometry.bounds.inflate(neighborGap);
        final neighbors = remaining
            .where(
              (final candidate) =>
                  candidate.geometry.appearance.look ==
                      first.geometry.appearance.look &&
                  candidate.prefersDark == first.prefersDark &&
                  near.overlaps(candidate.geometry.bounds),
            )
            .toList();
        remaining.removeAll(neighbors);
        group.addAll(neighbors);
      }
      final matchAlternative =
          group.any((final item) => item.preferred == null) &&
          group.every((final item) => item.alternative != null);
      for (final item in group) {
        final plan = matchAlternative
            ? item.alternative!
            : item.preferred ?? item.alternative!;
        changed |= _applyChange(
          item.member,
          GlassLegibilityState(plan: plan, labelOpacity: 1),
        );
      }
    }
    return changed;
  }

  bool _applyToMember({
    required final GlassLayerMember member,
    required final bool moving,
    required final GlassLegibilityRequest request,
    required final GlassMemberGeometry geometry,
    required final GlassPixelSample sample,
    required final RenderBox layerRenderBox,
    final Color? motionBacking,
    final List<int>? motionBackdropColors,
    required final ({Duration sampledAt, Duration interval})? motionTiming,
    required final List<_RestingInkChoice> restingChoices,
    required final Map<int, _RestingInkChoice>? joinedChoices,
    required final bool verifyNativeArrival,
  }) {
    final GlassLegibilityState current = member.legibilityState;
    final List<GlassGlyph> labels = member.glyphsIn(layerRenderBox);
    if (labels.isEmpty) {
      return _applyChange(member, _stateWithoutLabels(request, current));
    }
    final nativeTurn = _traitFor(geometry.identifier, member);
    if (nativeTurn?.settle != null) return false;
    final Rect? clip = geometry.visibleClip;
    final List<GlassGlyph> glyphs = clip == null
        ? labels
        : labels
              .where((final GlassGlyph label) => clip.overlaps(label.rect))
              .toList();
    if (glyphs.isEmpty) return false;
    final List<Rect> glyphRects = <Rect>[
      for (final GlassGlyph glyph in glyphs) glyph.rect,
    ];
    final neighbors = [
      for (final other in _host.latestGeometry)
        if (other.identifier != geometry.identifier &&
            other.bounds.overlaps(geometry.bounds.inflate(labelBackingRadius)))
          other,
    ];
    final overlapping = neighbors.any(
      (final other) => other.bounds.overlaps(geometry.bounds),
    );
    final followingOverlap = overlapping && motionBacking != null;
    final neighboringLabels = [
      for (final other in neighbors) ...other.labelBounds,
    ];
    final List<List<Color>> rings = <List<Color>>[];
    for (final Rect rect in glyphRects) {
      final List<Color> ring = _backgroundsAround(
        glyphRects: glyphRects,
        focus: rect,
        geometry: geometry,
        sample: sample,
        painted:
            motionBacking ??
            current.plan.overlayColor.withValues(
              alpha: current.plan.overlayOpacity,
            ),
        neighbors: neighboringLabels,
      );
      if (ring.isNotEmpty) rings.add(ring);
    }
    // Overlap can move between readings. A tight outside estimate can
    // contain the adjacent material instead of the glass under the text.
    if (motionBackdropColors != null && rings.isNotEmpty) {
      // Compare the same backing colors used by the planner after taking
      // the legibility overlay out. Comparing the whole bitmap would
      // treat changes in text or nearby content as backdrop movement.
      motionBackdropColors.add(
        Object.hash(
          geometry.identifier,
          Object.hashAll(rings.map(Object.hashAll)),
        ),
      );
    }
    if ((!followingOverlap || rings.isEmpty) &&
        neighbors.any(
          (final other) => glyphRects.any(
            (final rect) =>
                other.bounds.overlaps(rect.inflate(glyphNeighborhoodInflation)),
          ),
        )) {
      rings.add(const [darkeningOverlay, lighteningOverlay]);
    }
    // Missing pixels cannot revise a measured plan. Only a newly requested
    // accessibility minimum can require more protection without a reading.
    if (rings.isEmpty) {
      if (!request.frosted ||
          current.plan.overlayOpacity >= frostedOverlayOpacity) {
        return false;
      }
      return _applyChange(member, _stateWithoutLabels(request, current));
    }
    if (_host.paintsFlutter && _sparseFrames) {
      final ring = rings.first;
      final luminance =
          ring.fold<double>(
            0,
            (final sum, final color) => sum + relativeLuminance(color),
          ) /
          ring.length;
      final before = _lastBackdropLuminance[member];
      _lastBackdropLuminance[member] = luminance;
      if (motionBacking != null &&
          before != null &&
          (luminance - before).abs() < _backdropLuminanceNoise) {
        return false;
      }
    }
    // Labels the developer colored keep their color; the plan's foreground
    // goes to the others, and the overlay serves every color present.
    final List<Color> developerColors = _developerColors(glyphs);
    // Overlaps can get a reading on the first painted frame. During
    // entry the compositor can still mix the whole group with the page.
    // Keep extra contrast until the confirming sample sees it at rest.
    final protectEntry = overlapping && current.provisional;
    final normalTarget = request.targetFor(
      allGlyphsLarge: glyphs.every((final GlassGlyph glyph) => glyph.isLarge),
    );
    const entryTarget = highContrastTarget + contrastTargetMargin;
    final free = glyphs.any((final glyph) => !glyph.hasDeveloperColor);
    final strength = _faintestFreeLabel(glyphs);
    final arrivalTint = geometry.tint;
    if (_host.waitingForGlass &&
        !overlapping &&
        arrivalTint?.a == 1 &&
        geometry.appearance.tintStrength == 1 &&
        current.plan.expectedContrast >= normalTarget - contrastTargetMargin) {
      // Opaque paint has no backdrop variation left to measure while
      // waiting. Keep the opening's correction instead of changing its hue.
      return _applyChange(
        member,
        GlassLegibilityState(
          plan: current.plan,
          labelOpacity: current.labelOpacity,
        ),
      );
    }
    if (verifyNativeArrival &&
        !request.frosted &&
        arrivalTint != null &&
        arrivalTint.a >= paintOpacity &&
        (tintAtLookStrength(arrivalTint, geometry.appearance.look)?.a ?? 0) >=
            paintOpacity &&
        !_paintedArrivalIsConfirmed(geometry.identifier, rings.first)) {
      return false;
    }
    // Below the paint threshold a fade can cross the cost tie on each
    // reading. Refit the backing, then release the ink at clear or at rest.
    final fading =
        (geometry.tint?.a ?? 0) > 0 &&
        (_tintSettlesAt[member] ?? Duration.zero) > _pageNow();
    // The temporary renderer can thin the backing. Do not let the same
    // label switch sides twice as two different materials become readable.
    final holdInk = current.provisional || fading || _host.waitingForGlass;
    final fixed =
        request.fixedForeground ??
        request.frostedForeground ??
        (holdInk ? current.plan.foreground : null);
    LegibilityPlan choose(final Color? ink) => planLabels(
      backgrounds: rings.first,
      additionalRings: rings.skip(1),
      target: protectEntry ? entryTarget : normalTarget,
      fixedForeground: ink,
      developerColors: developerColors,
      hasFreeLabels: free,
      freeLabelStrength: strength,
      previous: current.confirming && !moving ? null : current.plan,
      preferredForeground: moving ? null : request.openingForeground,
      frosted: request.frosted,
    );
    if (keepsNativeOpeningWhole(geometry.identifier)) {
      if (_firstNativeOpeningReads.add(geometry.identifier)) {
        member.applyLegibility(
          GlassLegibilityState(
            plan: current.plan,
            labelOpacity: current.labelOpacity,
            confirming: true,
          ),
        );
        _openingNeedsConfirmation = true;
        return true;
      }
      _confirmedNativeOpenings.add(geometry.identifier);
    }
    if (nativeTurn != null) {
      final plan = planFirmInk(
        dark: !nativeTurn.event.darkMaterial,
        target: normalTarget,
        bareContrast: (final ink) => worstCaseContrast(
          foreground: ink,
          backgrounds: rings.first,
          additionalRings: rings.skip(1),
          overlay: darkeningOverlay,
          opacity: 0,
        ),
        film: choose,
      );
      nativeTurn.needsReading = false;
      return _applyChange(
        member,
        GlassLegibilityState(plan: plan, labelOpacity: 1),
      );
    }
    if (current.provisional &&
        _host.paintsFlutter &&
        !_host.waitingForGlass &&
        free &&
        developerColors.isEmpty &&
        request.fixedForeground == null &&
        !request.frosted &&
        geometry.tint == null &&
        !overlapping &&
        choose(null).foreground != current.plan.foreground) {
      _openingNeedsConfirmation = true;
      return _applyChange(
        member,
        GlassLegibilityState(
          plan: current.plan,
          labelOpacity: current.labelOpacity,
          confirming: true,
        ),
      );
    }
    double bare(final Color ink) => worstCaseContrast(
      foreground: ink,
      backgrounds: rings.first,
      additionalRings: rings.skip(1),
      overlay: darkeningOverlay,
      opacity: 0,
    );
    final contrastFloor = normalTarget - contrastTargetMargin;
    final settledRegularBody =
        _host.paintsFlutter &&
        geometry.appearance.look == GlassLook.regular &&
        request.platformBrightness == Brightness.dark &&
        motionBacking == null &&
        !overlapping &&
        !current.provisional &&
        !current.confirming &&
        fixed == null &&
        free &&
        strength == 1 &&
        developerColors.isEmpty &&
        geometry.tint == null &&
        !request.disabled &&
        needsWordFilm(geometry.bounds, glyphRects);
    final sharedRegularInk =
        geometry.appearance.look == GlassLook.regular &&
        glyphs.every((final glyph) => glyph.isLarge);
    if ((sharedRegularInk || joinedChoices != null) &&
        motionBacking == null &&
        !moving &&
        (!overlapping || joinedChoices != null) &&
        !current.confirming &&
        free &&
        strength == 1 &&
        developerColors.isEmpty &&
        fixed == null &&
        geometry.tint == null &&
        !request.disabled) {
      LegibilityPlan? option(final bool dark) {
        final ink = dark ? darkeningOverlay : lighteningOverlay;
        if (bare(ink) < contrastFloor) return null;
        return planFirmInk(
          dark: dark,
          target: contrastFloor,
          bareContrast: bare,
          film: choose,
        );
      }

      final prefersDark = request.platformBrightness == Brightness.light;
      final preferred = option(prefersDark);
      final alternative = option(!prefersDark);
      if (preferred != null || alternative != null) {
        final choice = _RestingInkChoice(
          member,
          geometry,
          prefersDark,
          preferred,
          alternative,
        );
        if (joinedChoices != null) {
          joinedChoices[geometry.identifier] = choice;
          return false;
        }
        if (sharedRegularInk && !overlapping) {
          restingChoices.add(choice);
          return false;
        }
      }
    }
    if (!settledRegularBody &&
        free &&
        developerColors.isEmpty &&
        strength == 1 &&
        fixed == null &&
        ((_host.paintsFlutter && geometry.style == GlassStyle.clear) ||
            motionBacking != null ||
            !isLayerForeground(current.plan.foreground)) &&
        _canFollowBackdrop(geometry)) {
      final dark = current.plan.overlayColor == lighteningOverlay;
      final stoppedNative = !_host.paintsFlutter && motionBacking == null;
      // A compact piece cannot squeeze a live film around its word.
      // Keep the full contrast margin until the next motion reading.
      final compact =
          motionBacking != null &&
          _host.paintsFlutter &&
          (geometry.style == GlassStyle.regular ||
              geometry.appearance.look == GlassLook.classicClear) &&
          !geometry.appearance.look.backdropRim &&
          !needsWordFilm(geometry.bounds, glyphRects);
      var target = () {
        if (sharedRegularInk) return contrastFloor;
        if (followingOverlap || compact) return normalTarget;
        final lift = stoppedNative ? _stoppedNativeLift : _followingLift;
        return normalTarget - contrastTargetMargin + lift;
      }();
      if (!sharedRegularInk &&
          compact &&
          (_sparseFrames ||
              geometry.appearance.look == GlassLook.classicClear)) {
        target += _compactTurnReserve;
      }
      final blackContrast = bare(darkeningOverlay);
      final whiteContrast = bare(lighteningOverlay);
      final heldBare = dark ? blackContrast : whiteContrast;
      final otherBare = dark ? whiteContrast : blackContrast;
      final last = _previousMotionRead[member];
      final lastChange = _lastBackdropChangeFrame;
      final hasRecentMotion =
          last != null &&
          last.run == _motionRun &&
          lastChange != null &&
          _observedFrame - lastChange <= _motionEvidenceFrames;
      final stillFollowing =
          hasRecentMotion &&
          _pageNow() - last.receivedAt <
              _clearMotionReadInterval * _staleIntervals;
      final guardedClear =
          (motionTiming != null || stillFollowing) &&
          member.hasLiveWordGuard &&
          !overlapping &&
          geometry.appearance.look == GlassLook.clear;
      if (motionTiming != null) {
        _previousMotionRead[member] = (
          run: _motionRun,
          time: motionTiming.sampledAt,
          receivedAt: _pageNow(),
          dark: blackContrast,
          light: whiteContrast,
        );
      }
      if (guardedClear &&
          _clearFieldReads(rings, current.plan.foreground, normalTarget)) {
        // A narrow feature can take over the worst sample without the
        // surrounding glass changing sides. The live guard covers it.
        final plan = current.plan;
        return plan.overlayOpacity > 0 &&
            _applyChange(
              member,
              GlassLegibilityState(
                plan: LegibilityPlan(
                  foreground: plan.foreground,
                  overlayColor: plan.overlayColor,
                  overlayOpacity: 0,
                  expectedContrast: bare(plan.foreground),
                ),
                labelOpacity: current.labelOpacity,
              ),
            );
      }
      LegibilityPlan withBacking(final Color ink) => planLegibility(
        backgrounds: rings.first,
        additionalRings: rings.skip(1),
        target: target,
        fixedForeground: ink,
      );
      LegibilityPlan firm(final bool dark) => planFirmInk(
        dark: dark,
        target: target,
        bareContrast: bare,
        film: withBacking,
      );
      final held = firm(dark);
      final other = firm(!dark);
      // Our own Regular in a scroll keeps one side. Its ink gets firmer,
      // then the backing helps, and it changes side only when even that
      // can't reach the target for longer than a road takes to cross
      // under the word, or at once under the floor. That the other side
      // is cheaper isn't a reason by itself.
      final keepsSide =
          _host.paintsFlutter &&
          geometry.style == GlassStyle.regular &&
          !overlapping;
      // Counted in the page's own frames, so a phone that draws slowly
      // and a test in fake time see the same crossing.
      final pageTime =
          motionTiming?.sampledAt ?? _previousFrameTime ?? _pageNow();
      if (!keepsSide || held.expectedContrast >= target) {
        _inkShortSince[member] = null;
      } else if (_inkShortSince[member]?.run != _motionRun) {
        _inkShortSince[member] = (run: _motionRun, since: pageTime);
      }
      final shortSince = _inkShortSince[member]?.since;
      final sideMayChange =
          held.expectedContrast < contrastFloor ||
          (shortSince != null && pageTime - shortSince >= _roadCrossingTime);
      final otherReadsBare =
          !overlapping &&
          held.overlayOpacity >= overlayOpacityChangeThreshold &&
          heldBare < contrastFloor &&
          otherBare >= normalTarget;
      const crossoverMargin = .08;
      final shouldSwitch =
          (!keepsSide || sideMayChange) &&
          (!sharedRegularInk || heldBare < contrastFloor) &&
          other.expectedContrast >= target &&
          (!sharedRegularInk ||
              other.expectedContrast >= bare(current.plan.foreground)) &&
          // A side that keeps itself only gets here short of its target, so
          // the first of these holds for it already.
          (held.expectedContrast < target ||
              other.overlayOpacity + _motionSwitchMargin <
                  held.overlayOpacity ||
              (!stoppedNative &&
                  ((held.overlayOpacity > 0 && other.overlayOpacity == 0) ||
                      (held.overlayOpacity == 0 &&
                          other.overlayOpacity == 0 &&
                          otherBare > heldBare + crossoverMargin))));
      // The compact reserve protects between samples. It must not paint a
      // plate when the new side already has the normal margin on bare glass.
      var turns = otherReadsBare || shouldSwitch;
      // Our letters on Apple's Clear: while the page moves one reading
      // isn't enough to change side. A light marker under the word would
      // turn it black for a moment. The reading that proposes it
      // asks for the next one at once, and the side changes if that one
      // agrees.
      if (!_host.paintsFlutter &&
          geometry.style == GlassStyle.clear &&
          motionTiming != null) {
        if (!turns || _proposedTurn[member] == _motionRun) {
          _proposedTurn[member] = null;
        } else {
          _proposedTurn[member] = _motionRun;
          _readOnNextFrame();
          turns = false;
        }
      }
      final LegibilityPlan next;
      if (turns && otherReadsBare) {
        next = planFirmInk(
          dark: !dark,
          target: normalTarget,
          bareContrast: bare,
          film: withBacking,
        );
      } else if (turns) {
        next = other;
      } else {
        next = _firmForNextRead(
          held: held,
          dark: dark,
          heldBare: heldBare,
          previous: last,
          timing: motionTiming,
          target: normalTarget,
          bareContrast: bare,
        );
      }
      final needsInkHold =
          geometry.style == GlassStyle.clear && !member.hasLiveWordGuard;
      final inkInterval = _host.paintsFlutter
          ? _clearMotionReadInterval
          : _nativeMotionReadInterval;
      final plan = needsInkHold
          ? _holdUnguardedClearInk(
              member: member,
              identifier: geometry.identifier,
              next: next,
              moving:
                  motionTiming != null ||
                  (hasRecentMotion &&
                      _pageNow() - last.receivedAt <
                          inkInterval * _staleIntervals),
              sampledAt:
                  motionTiming?.sampledAt ??
                  _previousFrameTime ??
                  Duration.zero,
              interval: motionTiming?.interval ?? inkInterval,
              contrastFloor: contrastFloor,
              bareContrast: bare,
              film: withBacking,
            )
          : next;
      if (!needsInkHold) forgetClearInk(geometry.identifier);
      if (plan == null) return false;
      return _applyChange(
        member,
        GlassLegibilityState(plan: plan, labelOpacity: 1),
      );
    }
    // Explicit inks keep the overlap backing calculated with the full
    // range. A narrow, fast ring can read through the joined edge and
    // take away backing those inks cannot compensate for by switching.
    if (motionBacking != null) return false;
    final tint = geometry.tint;
    // UIKit normally supplies the saturated color. Under accessibility
    // frost the plate itself must carry the color on both paths.
    final painted =
        (_host.paintsFlutter || request.frosted) &&
        tint != null &&
        tint.a >= paintOpacity &&
        (request.fixedForeground != null ||
            (tintAtLookStrength(tint, geometry.appearance.look)?.a ?? 0) >=
                paintOpacity) &&
        fixed != null;
    var plan = painted
        ? paintForContrast(
            tint: tint,
            foreground: fixed,
            inks: [
              if (free) fixed.withValues(alpha: fixed.a * strength),
              ...developerColors,
            ],
            backgrounds: rings.first,
            additionalRings: rings.skip(1),
            target: protectEntry ? entryTarget : normalTarget,
            frosted: request.frosted,
            waiting: false,
            measured: true,
          )
        : choose(fixed);
    if (settledRegularBody &&
        !plan.usesDarkForeground &&
        plan.overlayOpacity > 0) {
      // Exhaust white's contrast before changing the glass itself.
      plan = planFirmInk(
        dark: false,
        target: normalTarget,
        bareContrast: bare,
        film: choose,
      );
    }
    final intervals = _reversalIntervals[member] ?? 0;
    _reversalIntervals[member] = null;
    // Brief excursions across the cost boundary aren't a stable change.
    // Wait only while the old ink still reaches the floor.
    if (free &&
        fixed == null &&
        !moving &&
        !current.confirming &&
        plan.foreground != current.plan.foreground &&
        (!settledRegularBody ||
            plan.usesDarkForeground != current.plan.usesDarkForeground) &&
        intervals < _confirmationIntervals) {
      final held = choose(current.plan.foreground);
      // The old side only appears to hold if the already painted plate is
      // counted as acceptable. A compact control can drop the whole plate
      // on this read when the new side clears the ordinary margin bare.
      final canDropPlate =
          _host.paintsFlutter &&
          !overlapping &&
          !request.disabled &&
          !member.hasLiveWordGuard &&
          developerColors.isEmpty &&
          strength == 1 &&
          current.plan.overlayOpacity >= overlayOpacityChangeThreshold &&
          plan.overlayOpacity == 0 &&
          plan.usesDarkForeground != current.plan.usesDarkForeground &&
          plan.expectedContrast >= normalTarget &&
          bare(current.plan.foreground) < contrastFloor &&
          !needsWordFilm(geometry.bounds, glyphRects);
      if (!canDropPlate &&
          held.expectedContrast >= normalTarget &&
          (held.overlayOpacity - current.plan.overlayOpacity).abs() <
              overlayOpacityChangeThreshold) {
        _reversalIntervals[member] = intervals + 1;
        plan = held;
      }
    }
    // A slow gradient can lower contrast before the opacity delta is
    // large enough for a normal repaint. Allow one byte of rounding
    // when checking the strength of the retained backing.
    const opacityStep = 1 / 255;
    final before = current.plan;
    final underFloor =
        (plan.overlayOpacity > before.overlayOpacity ||
            painted && plan.overlayColor != before.overlayColor) &&
        plan.overlayOpacity - before.overlayOpacity <
            overlayOpacityChangeThreshold &&
        glyphs.any((final glyph) {
          final color = glyph.color ?? before.foreground;
          final ratio = worstCaseContrast(
            foreground: color,
            backgrounds: rings.first,
            additionalRings: rings.skip(1),
            overlay: before.overlayColor,
            opacity: math.max(0, before.overlayOpacity - opacityStep),
          );
          return ratio < normalTarget - contrastTargetMargin;
        });
    assert(() {
      if (plan.expectedContrast < normalTarget - contrastTargetMargin &&
          !current.provisional &&
          _warned[member] != true) {
        _warned[member] = true;
        String? specific;
        for (final glyph in glyphs) {
          final color = glyph.color;
          if (color == null || !glyph.hasDeveloperColor) continue;
          specific ??= describeBeyondRescue(
            ink: color,
            backgrounds: rings.first,
            additionalRings: rings.skip(1),
            floor: normalTarget - contrastTargetMargin,
            frosted: request.frosted,
          );
        }
        debugPrint(specific ?? _cannotReachMessage);
      }
      return true;
    }());
    final disabledTarget = overlapping
        ? textContrastTarget + contrastTargetMargin
        : request.disabledTarget;
    final next = GlassLegibilityState(
      plan: plan,
      confirming: current.provisional,
      labelOpacity: !request.disabled
          ? 1
          : rings
                .map(
                  (final List<Color> ring) => disabledLabelOpacity(
                    plan: plan,
                    backgrounds: ring,
                    target: protectEntry ? entryTarget : disabledTarget,
                    developerColors: developerColors,
                  ),
                )
                .reduce(math.max),
    );
    return _applyChange(member, next, underFloor: underFloor);
  }

  static bool _clearFieldReads(
    final List<List<Color>> rings,
    final Color ink,
    final double target,
  ) {
    var samples = 0;
    var readable = 0;
    var minimum = double.infinity;
    double maximum = 0;
    for (final ring in rings) {
      for (final background in ring) {
        samples++;
        final contrast = contrastRatio(
          relativeLuminance(labelOver(background, ink)),
          relativeLuminance(background),
        );
        minimum = math.min(minimum, contrast);
        maximum = math.max(maximum, contrast);
        if (contrast >= target) readable++;
      }
    }
    // Leave the current ink to the per-pixel guard when at least three
    // quarters already clear the planning margin without it. Keep the
    // ordinary turn and settling behavior on a broadly uniform backdrop.
    return maximum - minimum >= contrastTargetMargin &&
        readable >= samples * _guardedShare;
  }

  LegibilityPlan _firmForNextRead({
    required final LegibilityPlan held,
    required final bool dark,
    required final double heldBare,
    required final _MotionContrastReading? previous,
    required final ({Duration sampledAt, Duration interval})? timing,
    required final double target,
    required final double Function(Color) bareContrast,
  }) {
    if (held.overlayOpacity > 0 ||
        previous == null ||
        previous.run != _motionRun ||
        timing == null) {
      return held;
    }
    return firmForNextReading(
      held: held,
      dark: dark,
      heldBare: heldBare,
      previousBare: dark ? previous.dark : previous.light,
      sincePrevious: timing.sampledAt - previous.time,
      interval: timing.interval,
      target: target,
      bareContrast: bareContrast,
    );
  }

  LegibilityPlan? _holdUnguardedClearInk({
    required final GlassLayerMember member,
    required final int identifier,
    required final LegibilityPlan next,
    required final bool moving,
    required final Duration sampledAt,
    required final Duration interval,
    required final double contrastFloor,
    required final double Function(Color) bareContrast,
    required final LegibilityPlan Function(Color) film,
  }) {
    final dark = next.usesDarkForeground;
    final soft = dark ? darkForeground : lightForeground;
    final extreme = dark ? darkeningOverlay : lighteningOverlay;
    final current = member.legibilityState.plan;
    var hold = _clearInkHolds[identifier];
    if (hold != null && hold.dark != dark) {
      forgetClearInk(identifier);
      hold = null;
    }
    if (hold == null && !moving) return next;

    final softReads =
        next.foreground == soft &&
        next.overlayOpacity == 0 &&
        bareContrast(soft) >= contrastFloor;
    if (!softReads) {
      hold ??= _clearInkHolds[identifier] = _ClearInkHold(dark, extreme);
      hold.firm = extreme;
      hold.safeSince = null;
      hold.lastSafeRead = null;
      hold.release?.dispose();
      hold.release = null;
      return next.overlayOpacity > 0
          ? film(extreme)
          : _clearInkPlan(extreme, bareContrast(extreme));
    }

    if (hold == null) {
      if (current.usesDarkForeground != dark || current.foreground == soft) {
        return next;
      }
      hold = _clearInkHolds[identifier] = _ClearInkHold(
        dark,
        current.foreground,
      );
    }
    if (hold.release != null) return null;
    if (hold.lastSafeRead != null &&
        sampledAt - hold.lastSafeRead! > interval * _staleIntervals) {
      hold.safeSince = null;
    }
    hold.safeSince ??= sampledAt;
    hold.lastSafeRead = sampledAt;
    const safeFor = Duration(seconds: 1);
    if (moving && sampledAt - hold.safeSince! < safeFor) {
      return _clearInkPlan(hold.firm, bareContrast(hold.firm));
    }
    if (SchedulerBinding
        .instance
        .platformDispatcher
        .accessibilityFeatures
        .disableAnimations) {
      forgetClearInk(identifier);
      return next;
    }
    const releaseTime = Duration(milliseconds: 300);
    final from = current.foreground;
    hold.release = Ticker((final elapsed) {
      if (!_isSamplingAllowed ||
          !_host.isSeenAsItIs ||
          !member.canFollowBackdrop ||
          member.hasLiveWordGuard ||
          _host.memberFor(identifier) != member) {
        forgetClearInk(identifier);
        return;
      }
      final progress = (elapsed.inMicroseconds / releaseTime.inMicroseconds)
          .clamp(0, 1)
          .toDouble();
      final ink = Color.lerp(from, soft, progress)!;
      _ignoreInkRepaint |= _applyChange(
        member,
        GlassLegibilityState(
          plan: _clearInkPlan(ink, next.expectedContrast),
          labelOpacity: 1,
        ),
      );
      if (progress == 1) forgetClearInk(identifier);
    })..start();
    return null;
  }

  static LegibilityPlan _clearInkPlan(final Color ink, final double contrast) =>
      LegibilityPlan(
        foreground: ink,
        overlayColor: overlayFor(ink),
        overlayOpacity: 0,
        expectedContrast: contrast,
      );

  /// Discards a contrast hold and its animation when the member goes away.
  void forgetClearInk(final int identifier) {
    _clearInkHolds.remove(identifier)?.release?.dispose();
  }

  void _clearInkHoldsNow() {
    for (final hold in _clearInkHolds.values) {
      hold.release?.dispose();
    }
    _clearInkHolds.clear();
  }

  bool _applyChange(
    final GlassLayerMember member,
    final GlassLegibilityState? next, {
    final bool underFloor = false,
  }) {
    if (next == null) return false;
    final current = member.legibilityState;
    final changed = underFloor || isMaterialLegibilityChange(current, next);
    if (changed || (current.confirming && !next.confirming)) {
      member.applyLegibility(next);
    }
    return changed;
  }

  // What is behind [focus]: the ring around them inside the glass, with
  // the overlay [painted] taken out. Glass too tight for that ring (a label
  // 3 pt or less from the edge) is read just outside, through the imitation's
  // tinted appearance. This also serves as an estimate for Apple's glass.
  List<Color> _backgroundsAround({
    required final List<Rect> glyphRects,
    required final Rect focus,
    required final GlassMemberGeometry geometry,
    required final GlassPixelSample sample,
    required final Color painted,
    required final List<Rect> neighbors,
  }) {
    final RRect outline = geometry.roundedRectangle;

    final List<Color> inside = backgroundSamplesBehindGlyphs(
      restoreNativeBlur: !_host.paintsFlutter,
      sample: sample,
      outline: outline,
      glyphRects: glyphRects,
      focus: focus,
      visibleClip: geometry.visibleClip,
      neighboringLabels: neighbors,
      overlayColor: painted,
      overlayOpacity: painted.a,
    );
    if (inside.isNotEmpty) return inside;
    final GlassImitationAppearance appearance = geometry.appearance;
    return <Color>[
      for (final Color backdrop in backgroundSamplesAroundGlass(
        sample: sample,
        outline: outline,
        glyphRects: glyphRects,
        focus: focus,
        visibleClip: geometry.visibleClip,
      ))
        ...appearance.glassColorsNearEdgeOver(backdrop, tint: geometry.tint),
    ];
  }

  // The colors the developer gave labels, each once.
  static List<Color> _developerColors(final List<GlassGlyph> glyphs) {
    return <Color>{
      for (final GlassGlyph glyph in glyphs)
        if (glyph.hasDeveloperColor) ?glyph.color,
    }.toList();
  }

  // How faintly a theme draws the layer's color on the free labels (1 when
  // nothing fades it).
  static double _faintestFreeLabel(final List<GlassGlyph> glyphs) {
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
    final GlassLegibilityRequest request,
    final GlassLegibilityState current,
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

class _ClearInkHold {
  _ClearInkHold(this.dark, this.firm);

  final bool dark;
  Color firm;
  Duration? safeSince;
  Duration? lastSafeRead;
  Ticker? release;
}

typedef _MotionContrastReading = ({
  int run,
  Duration time,
  Duration receivedAt,
  double dark,
  double light,
});

class _RestingInkChoice {
  const _RestingInkChoice(
    this.member,
    this.geometry,
    this.prefersDark,
    this.preferred,
    this.alternative,
  );

  final GlassLayerMember member;
  final GlassMemberGeometry geometry;
  final bool prefersDark;
  final LegibilityPlan? preferred;
  final LegibilityPlan? alternative;
}

class _PaintedArrivalRead {
  const _PaintedArrivalRead(this.color, this.check);

  final (double, double, double) color;
  final Timer check;
}

class _NativeMaterialTurn {
  _NativeMaterialTurn(this.event);

  final GlassMaterialTraitEvent event;
  Timer? crossover;
  Timer? settle;
  bool needsReading = false;
  bool didSwitch = false;
}
