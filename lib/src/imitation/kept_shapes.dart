import 'dart:collection';
import 'dart:ui';

import 'package:flutter/foundation.dart' show listEquals;

// Coordinates are compared to a 4096th of a point: a group that moved by a
// fraction of a point gives the same numbers back, measured from its
// corner, give or take the last bits, and a difference that small draws
// nothing.
const double _keyStep = 1 / 4096;

/// What a shape is made of, measured from [origin], so a shape that only
/// moved is recognized as the one it was.
final class MovedShapeKey {
  MovedShapeKey._(this._numbers, this._others)
    : hashCode = Object.hash(Object.hashAll(_numbers), Object.hashAll(_others));

  /// Builds the key from [rectangles] and [clips] measured from [origin],
  /// plus [others] compared by their own equality.
  factory MovedShapeKey({
    required final Offset origin,
    required final List<RRect> rectangles,
    final List<Rect?> clips = const <Rect?>[],
    final List<Object?> others = const <Object?>[],
  }) {
    int step(final double value) => (value / _keyStep).round();
    final numbers = <int>[];
    for (final RRect shape in rectangles) {
      numbers
        ..add(step(shape.left - origin.dx))
        ..add(step(shape.top - origin.dy))
        ..add(step(shape.right - origin.dx))
        ..add(step(shape.bottom - origin.dy))
        ..add(step(shape.tlRadiusX))
        ..add(step(shape.tlRadiusY));
    }
    final List<Object?> rest = <Object?>[...others];
    for (final Rect? clip in clips) {
      if (clip == null) {
        rest.add(null);
        continue;
      }
      numbers
        ..add(step(clip.left - origin.dx))
        ..add(step(clip.top - origin.dy))
        ..add(step(clip.right - origin.dx))
        ..add(step(clip.bottom - origin.dy));
      rest.add(true);
    }
    return MovedShapeKey._(numbers, rest);
  }

  final List<int> _numbers;
  final List<Object?> _others;

  @override
  final int hashCode;

  /// Two keys are equal when every number and every other part are.
  @override
  bool operator ==(final Object other) =>
      other is MovedShapeKey &&
      other.hashCode == hashCode &&
      listEquals(other._numbers, _numbers) &&
      listEquals(other._others, _others);
}

/// The last [capacity] shapes asked for, each with where it was, so a
/// shape asked for again is moved instead of built.
final class KeptShapes<V> {
  /// Keeps up to [capacity] shapes; [forget] lets go of what each one holds
  /// when it's dropped.
  KeptShapes(this.capacity, {this.forget});

  /// How many shapes are kept.
  final int capacity;

  /// Called with each shape that's dropped.
  final void Function(V)? forget;

  final LinkedHashMap<MovedShapeKey, (V, Offset)> _kept =
      LinkedHashMap<MovedShapeKey, (V, Offset)>();

  /// The shape kept under [key], with the corner it was built at, or null.
  (V, Offset)? find(final MovedShapeKey key) {
    final (V, Offset)? found = _kept.remove(key);
    if (found == null) return null;
    _kept[key] = found;
    return found;
  }

  /// Keeps [value], built with its corner at [origin].
  void keep(final MovedShapeKey key, final V value, final Offset origin) {
    final (V, Offset)? replaced = _kept.remove(key);
    if (replaced != null) forget?.call(replaced.$1);
    _kept[key] = (value, origin);
    while (_kept.length > capacity) {
      // Removed first: a call through a missing callback never evaluates
      // its argument, and the loop would never end.
      final (V, Offset) oldest = _kept.remove(_kept.keys.first)!;
      forget?.call(oldest.$1);
    }
  }

  /// Forgets every shape.
  void clear() {
    for (final (V, Offset) kept in _kept.values) {
      forget?.call(kept.$1);
    }
    _kept.clear();
  }
}
