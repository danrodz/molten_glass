import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../glass_member_geometry.dart';
import 'kept_shapes.dart';

// A 10-point gap at spacing 16 stays open in UIKit. Half the spacing is
// the imitation's join distance.
const double _joinFraction = 0.5;
const double _minimumNeckFraction = 0.18;
const double _maximumNeckFraction = 0.64;
// The neck of two frosted pieces (Reduce Transparency): its thinnest height
// over the pieces' shared height is 0.09 + 0.485 x closeness^0.6.
const double _frostedNeckBase = 0.09;
const double _frostedNeckRise = 0.485;
const double _frostedNeckPower = 0.6;
const int _curveControlDivisor = 3;
const double _cornerHandleFraction = 0.5;

/// Horizontal and vertical components of a 45-degree unit vector.
const double unitDiagonalCoordinate = 0.7071067811865476;

/// The empty distance between two rectangles; zero when they touch or overlap.
double distanceBetweenRectangles(final Rect first, final Rect second) {
  final double horizontalGap = math.max(
    0,
    math.max(first.left - second.right, second.left - first.right),
  );
  final double verticalGap = math.max(
    0,
    math.max(first.top - second.bottom, second.top - first.bottom),
  );
  return math.sqrt(horizontalGap * horizontalGap + verticalGap * verticalGap);
}

bool _withinBridgeDistance(
  final Rect first,
  final Rect second,
  final double mergeSpacing,
) {
  if (mergeSpacing <= 0) return false;
  final bool sharesRow = first.top < second.bottom && second.top < first.bottom;
  final bool sharesColumn =
      first.left < second.right && second.left < first.right;
  return (sharesRow || sharesColumn) &&
      distanceBetweenRectangles(first, second) <= mergeSpacing * _joinFraction;
}

bool _visiblyJoined(
  final GlassMemberGeometry first,
  final GlassMemberGeometry second,
  final RRect firstOutline,
  final RRect secondOutline,
  final double mergeSpacing,
) {
  if (firstOutline.outerRect.overlaps(secondOutline.outerRect)) {
    Path overlap = Path.combine(
      PathOperation.intersect,
      Path()..addRRect(firstOutline),
      Path()..addRRect(secondOutline),
    );
    for (final Rect? clip in <Rect?>[first.visibleClip, second.visibleClip]) {
      if (clip == null) continue;
      overlap = Path.combine(
        PathOperation.intersect,
        overlap,
        Path()..addRect(clip),
      );
    }
    return !overlap.getBounds().isEmpty;
  }
  return !first.isPartlyClipped &&
      !second.isPartlyClipped &&
      _withinBridgeDistance(
        firstOutline.outerRect,
        secondOutline.outerRect,
        mergeSpacing,
      );
}

/// Groups members into clusters that render as one piece of glass. Returns
/// lists of indexes into [members], each cluster in member order.
///
/// [mergeSpacing] null means no container: every member is its own piece.
List<List<int>> buildGlassClusters(
  final List<GlassMemberGeometry> members,
  final double? mergeSpacing,
) {
  final List<int> parents = List<int>.generate(
    members.length,
    (final int memberIndex) => memberIndex,
  );

  int findRoot(final int index) {
    int root = index;
    while (parents[root] != root) {
      root = parents[root];
    }
    return root;
  }

  if (mergeSpacing != null) {
    final List<RRect> outlines = <RRect>[
      for (final GlassMemberGeometry member in members)
        member.displayedRoundedRectangle,
    ];
    for (int first = 0; first < members.length; first++) {
      for (int second = first + 1; second < members.length; second++) {
        if (!_visiblyJoined(
          members[first],
          members[second],
          outlines[first],
          outlines[second],
          mergeSpacing,
        )) {
          continue;
        }
        parents[findRoot(second)] = findRoot(first);
      }
    }
  }

  final Map<int, List<int>> clustersByRoot = <int, List<int>>{};
  for (int index = 0; index < members.length; index++) {
    clustersByRoot.putIfAbsent(findRoot(index), () => <int>[]).add(index);
  }
  return clustersByRoot.values.toList();
}

/// The liquid neck between two nearby elements, or null when they are too
/// far apart, already overlap, or sit diagonally to each other.
///
/// The neck thickens as the elements approach. Its two sides meet the
/// facing corners along the corners' tangents.
Path? buildMergeBridge(
  final RRect first,
  final RRect second,
  final double mergeSpacing, {
  final bool frosted = false,
}) {
  final Rect firstRect = first.outerRect;
  final Rect secondRect = second.outerRect;
  if (firstRect.overlaps(secondRect)) return null;
  if (!_withinBridgeDistance(firstRect, secondRect, mergeSpacing)) return null;

  final double verticalOverlap =
      math.min(firstRect.bottom, secondRect.bottom) -
      math.max(firstRect.top, secondRect.top);
  if (verticalOverlap > 0) {
    return _buildHorizontalBridge(
      first,
      second,
      mergeSpacing,
      frosted: frosted,
    );
  }
  return _buildHorizontalBridge(
    _transposeRRect(first),
    _transposeRRect(second),
    mergeSpacing,
    frosted: frosted,
  ).transform(_transposeMatrix);
}

Path _buildHorizontalBridge(
  final RRect first,
  final RRect second,
  final double mergeSpacing, {
  final double neckScale = 1,
  final bool frosted = false,
}) {
  final RRect left = first.center.dx <= second.center.dx ? first : second;
  final RRect right = identical(left, first) ? second : first;
  const int halves = 2;
  final double gap = right.left - left.right;
  final double closeness = math.min(
    1 - gap / (mergeSpacing * _joinFraction),
    1,
  );
  final double overlapTop = math.max(left.top, right.top);
  final double overlapBottom = math.min(left.bottom, right.bottom);
  final double neckFraction = frosted
      ? _frostedNeckBase +
            _frostedNeckRise *
                math.pow(math.max(closeness, 0), _frostedNeckPower)
      : _minimumNeckFraction +
            (_maximumNeckFraction - _minimumNeckFraction) * closeness;
  final double halfHeight =
      (overlapBottom - overlapTop) * neckFraction / halves * neckScale;
  final double middleX = (left.right + right.left) / halves;
  final double middleY = (overlapTop + overlapBottom) / halves;

  final Offset topNeck = Offset(middleX, middleY - halfHeight);
  final Offset bottomNeck = Offset(middleX, middleY + halfHeight);
  final _ArcContact leftTop = _ArcContact(
    left.right,
    left.top,
    left.trRadius,
    horizontal: 1,
    vertical: -1,
  );
  final _ArcContact rightTop = _ArcContact(
    right.left,
    right.top,
    right.tlRadius,
    horizontal: -1,
    vertical: -1,
  );
  final _ArcContact rightBottom = _ArcContact(
    right.left,
    right.bottom,
    right.blRadius,
    horizontal: -1,
    vertical: 1,
  );
  final _ArcContact leftBottom = _ArcContact(
    left.right,
    left.bottom,
    left.brRadius,
    horizontal: 1,
    vertical: 1,
  );
  final Path bridge = Path()..moveTo(leftTop.point.dx, leftTop.point.dy);
  _curveToNeck(bridge, leftTop, topNeck);
  _curveFromNeck(bridge, topNeck, rightTop);
  bridge.lineTo(rightBottom.point.dx, rightBottom.point.dy);
  _curveToNeck(bridge, rightBottom, bottomNeck);
  _curveFromNeck(bridge, bottomNeck, leftBottom);
  return bridge..close();
}

class _ArcContact {
  _ArcContact(
    final double side,
    final double edge,
    final Radius radius, {
    required final int horizontal,
    required final int vertical,
  }) : point = Offset(
         side - horizontal * radius.x * (1 - unitDiagonalCoordinate),
         edge - vertical * radius.y * (1 - unitDiagonalCoordinate),
       ),
       tangent = Offset(horizontal * radius.x, -vertical * radius.y);

  final Offset point;
  final Offset tangent;

  Offset handleToward(final Offset neck) {
    final double horizontalReach =
        (neck.dx - point.dx).abs() / _curveControlDivisor;
    if (tangent.dx == 0) {
      return Offset(
        point.dx + (neck.dx - point.dx) / _curveControlDivisor,
        point.dy,
      );
    }
    final double fraction = math.min(
      _cornerHandleFraction,
      horizontalReach / tangent.dx.abs(),
    );
    return point + tangent * fraction;
  }
}

void _curveToNeck(
  final Path path,
  final _ArcContact contact,
  final Offset neck,
) {
  final Offset handle = contact.handleToward(neck);
  final double neckHandle =
      neck.dx - (neck.dx - contact.point.dx) / _curveControlDivisor;
  path.cubicTo(handle.dx, handle.dy, neckHandle, neck.dy, neck.dx, neck.dy);
}

void _curveFromNeck(
  final Path path,
  final Offset neck,
  final _ArcContact contact,
) {
  final Offset handle = contact.handleToward(neck);
  final double neckHandle =
      neck.dx - (neck.dx - contact.point.dx) / _curveControlDivisor;
  path.cubicTo(
    neckHandle,
    neck.dy,
    handle.dx,
    handle.dy,
    contact.point.dx,
    contact.point.dy,
  );
}

RRect _transposeRRect(final RRect source) {
  return RRect.fromLTRBAndCorners(
    source.top,
    source.left,
    source.bottom,
    source.right,
    topLeft: Radius.elliptical(source.tlRadiusY, source.tlRadiusX),
    topRight: Radius.elliptical(source.blRadiusY, source.blRadiusX),
    bottomLeft: Radius.elliptical(source.trRadiusY, source.trRadiusX),
    bottomRight: Radius.elliptical(source.brRadiusY, source.brRadiusX),
  );
}

// Mirrors across the diagonal: swaps x and y.
final Float64List _transposeMatrix = Float64List.fromList(<double>[
  0, 1, 0, 0, //
  1, 0, 0, 0, //
  0, 0, 1, 0, //
  0, 0, 0, 1, //
]);

// Apple fills the two notches of overlapping pieces in a container like
// a smooth minimum of their distance fields, about half the spacing wide.
// Spacing 0 leaves the notch.
const double _filletFraction = 0.5;
const int _filletRays = 360;
const int _filletBisections = 22;
const double _filletVisible = 0.01;
const double _filletInset = 2;
const double _deepestPointPrecision = 0.05;
const int _deepestPointSteps = 4;

const double _half = 0.5;
// A full turn and a quarter turn, in radians.
const double _fullTurn = 6.283185307179586;
const double _quarterTurn = 1.5707963267948966;

// Smoothstep, 3t² − 2t³.
const double _easeLift = 3;
const double _easeSlope = 2;

// A polynomial smooth minimum dips a quarter of its radius where the two
// distances are equal.
const double _smoothMinimumDepth = .25;

// A hull turn is judged on the last two points kept and the next one.
const int _turnPoints = 2;

/// Signed distance to a rounded rectangle with one uniform corner radius,
/// negative inside.
double roundedRectangleDistance(final RRect shape, final Offset point) {
  final double radius = shape.tlRadiusX;
  final double x =
      (point.dx - shape.center.dx).abs() - (shape.width * _half - radius);
  final double y =
      (point.dy - shape.center.dy).abs() - (shape.height * _half - radius);
  if (x > 0 && y > 0) return math.sqrt(x * x + y * y) - radius;
  return math.max(x, y) - radius;
}

/// The point deepest inside both shapes and how deep it is: positive when
/// they overlap, zero or less when they only touch or stand apart.
({Offset point, double depth}) deepestCommonPoint(
  final RRect first,
  final RRect second,
) {
  double outside(final Offset point) => math.max(
    roundedRectangleDistance(first, point),
    roundedRectangleDistance(second, point),
  );
  final Rect common = first.outerRect.intersect(second.outerRect);
  Offset best = common.width >= 0 && common.height >= 0
      ? common.center
      : Offset.lerp(first.center, second.center, _half)!;
  double value = outside(best);
  // The larger of two convex distance fields is convex: a pattern search
  // reaches the one minimum.
  double step =
      math.max(first.outerRect.longestSide, second.outerRect.longestSide) /
      _deepestPointSteps;
  const List<Offset> directions = <Offset>[
    Offset(1, 0),
    Offset(-1, 0),
    Offset(0, 1),
    Offset(0, -1),
    Offset(unitDiagonalCoordinate, unitDiagonalCoordinate),
    Offset(-unitDiagonalCoordinate, unitDiagonalCoordinate),
    Offset(unitDiagonalCoordinate, -unitDiagonalCoordinate),
    Offset(-unitDiagonalCoordinate, -unitDiagonalCoordinate),
  ];
  while (step > _deepestPointPrecision) {
    bool moved = false;
    for (final Offset direction in directions) {
      final Offset candidate = best + direction * step;
      final double candidateValue = outside(candidate);
      if (candidateValue < value) {
        best = candidate;
        value = candidateValue;
        moved = true;
      }
    }
    if (!moved) step *= _half;
  }
  return (point: best, depth: -value);
}

// Overlap turning into touching is one motion: the neck the pieces have at
// contact shrinks away over the first points of overlap while the filled
// notches grow from nothing over the same points, so the outline never
// steps between two frames of a slide, either way.
const double _handoffDepth = 3;
// The filled notches of two frosted pieces (Reduce Transparency) need no
// contact neck: the smooth minimum's radius starts at 0.7625 of the spacing
// at contact, where the outline is as tall as the neck was, and falls by
// 0.0525 of the spacing per point of depth.
const double _frostedFilletAtContact = 0.7625;
const double _frostedFilletPerDepth = 0.0525;

double _ease(final double fraction) {
  final double t = fraction.clamp(0, 1);
  return t * t * (_easeLift - _easeSlope * t);
}

/// The neck two pieces in a row or a column had when they touched, shrinking
/// as they overlap, or null once it's gone or they don't share a row.
Path? buildContactNeck(
  final RRect first,
  final RRect second,
  final double mergeSpacing,
) {
  if (mergeSpacing <= 0) return null;
  final Rect firstRect = first.outerRect;
  final Rect secondRect = second.outerRect;
  if (!firstRect.overlaps(secondRect)) return null;
  final double depth = deepestCommonPoint(first, second).depth;
  final double neckScale = 1 - _ease(depth / _handoffDepth);
  if (neckScale <= 0) return null;
  final bool sharesRow =
      firstRect.top < secondRect.bottom && secondRect.top < firstRect.bottom;
  final bool sharesColumn =
      firstRect.left < secondRect.right && secondRect.left < firstRect.right;
  // Overlapping boxes share both; the row is the one they meet across.
  final double acrossRow =
      math.min(firstRect.right, secondRect.right) -
      math.max(firstRect.left, secondRect.left);
  final double acrossColumn =
      math.min(firstRect.bottom, secondRect.bottom) -
      math.max(firstRect.top, secondRect.top);
  if (!sharesRow && !sharesColumn) return null;
  if (acrossRow <= acrossColumn) {
    return _buildHorizontalBridge(
      first,
      second,
      mergeSpacing,
      neckScale: neckScale,
    );
  }
  return _buildHorizontalBridge(
    _transposeRRect(first),
    _transposeRRect(second),
    mergeSpacing,
    neckScale: neckScale,
  ).transform(_transposeMatrix);
}

// A pair that keeps its shape while it moves keeps its fillet: a group
// sliding, or the pairs a dragged piece isn't part of.
const int _filletsKept = 64;
final KeptShapes<Path?> _keptFillets = KeptShapes<Path?>(_filletsKept);

/// The fill for the two notches of overlapping shapes, or null when
/// they don't overlap or the spacing leaves the notch sharp.
///
/// The union of two convex shapes that overlap is star-shaped about any
/// common point, and so is its smooth minimum: one crossing per ray.
Path? buildOverlapFillet(
  final RRect first,
  final RRect second,
  final double mergeSpacing, {
  final bool frosted = false,
}) {
  // Boxes that don't overlap can't have shapes that do.
  if (!first.outerRect.overlaps(second.outerRect)) return null;
  final Offset origin = first.outerRect.topLeft;
  final key = MovedShapeKey(
    origin: origin,
    rectangles: <RRect>[first, second],
    others: <Object?>[mergeSpacing, frosted],
  );
  final kept = _keptFillets.find(key);
  if (kept != null) return kept.$1?.shift(origin - kept.$2);
  final Path? fillet = _buildOverlapFillet(
    first,
    second,
    mergeSpacing,
    frosted: frosted,
  );
  _keptFillets.keep(key, fillet, origin);
  return fillet?.shift(Offset.zero);
}

Path? _buildOverlapFillet(
  final RRect first,
  final RRect second,
  final double mergeSpacing, {
  final bool frosted = false,
}) {
  final common = deepestCommonPoint(first, second);
  if (common.depth <= 0) return null;
  final double radius = frosted
      ? mergeSpacing *
            (_frostedFilletAtContact - _frostedFilletPerDepth * common.depth)
      : mergeSpacing * _filletFraction * _ease(common.depth / _handoffDepth);
  if (radius <= 0) return null;
  double joined(final Offset point) {
    final double a = roundedRectangleDistance(first, point);
    final double b = roundedRectangleDistance(second, point);
    final double share = math.max(radius - (a - b).abs(), 0) / radius;
    return math.min(a, b) - share * share * radius * _smoothMinimumDepth;
  }

  final Rect around = first.outerRect
      .expandToInclude(second.outerRect)
      .inflate(radius);
  final double reach = <Offset>[
    around.topLeft,
    around.topRight,
    around.bottomLeft,
    around.bottomRight,
  ].map((final corner) => (corner - common.point).distance).reduce(math.max);
  double crossing(
    final double Function(Offset) field,
    final Offset ray, {
    final double limit = double.infinity,
  }) {
    double inside = 0;
    double outside = reach;
    for (int i = 0; i < _filletBisections; i++) {
      final double middle = (inside + outside) * _half;
      if (middle <= limit && field(common.point + ray * middle) <= 0) {
        inside = middle;
      } else {
        outside = middle;
      }
    }
    return inside;
  }

  final List<Offset> rays = <Offset>[
    for (int i = 0; i < _filletRays; i++)
      Offset.fromDirection(_fullTurn * i / _filletRays),
  ];
  // Both pieces hold the common point, so a ray leaves their union where it
  // leaves the farther of the two.
  final List<double> edge = <double>[
    for (final Offset ray in rays)
      math.max(
        _leavesRoundedRectangle(first, common.point, ray),
        _leavesRoundedRectangle(second, common.point, ray),
      ),
  ];
  // Where two straight edges run in line the smooth minimum bulges past
  // them, and the edge has to stay straight. A notch is inside the hull, so a ray
  // stops at the hull too. That only changes a ray whose joined edge stands
  // past the pieces' own: past its crossing the joined field is outside
  // anyway, so a crossing short of the hull is the same with it or without.
  List<Offset>? hull;
  double joinedCrossing(final int index) {
    final Offset ray = rays[index];
    final double free = crossing(joined, ray);
    if (free - edge[index] <= _filletVisible) return free;
    hull ??= _convexHull(<Offset>[
      ..._outlinePoints(first),
      ..._outlinePoints(second),
    ]);
    final double exit = _leavesConvex(hull!, common.point, ray);
    if (free <= exit) return free;
    return crossing(joined, ray, limit: exit);
  }

  final List<double> joinedEdge = <double>[
    for (int i = 0; i < _filletRays; i++) joinedCrossing(i),
  ];
  final List<bool> fills = <bool>[
    for (int i = 0; i < _filletRays; i++)
      joinedEdge[i] - edge[i] > _filletVisible,
  ];
  // Start the walk on a ray that adds nothing, so every run is whole.
  final int start = fills.indexOf(false);
  if (start < 0 || !fills.contains(true)) return null;
  final Path fillet = Path();
  int i = 0;
  while (i < _filletRays) {
    final int ray = (start + i) % _filletRays;
    if (!fills[ray]) {
      i++;
      continue;
    }
    // A crescent from one ray before the run to one after: the joined edge
    // outside, the pieces' own edge a little inside, so none of its edges
    // lies on theirs and cutting it against them leaves no sliver.
    final List<int> run = <int>[(ray - 1 + _filletRays) % _filletRays];
    while (i < _filletRays && fills[(start + i) % _filletRays]) {
      run.add((start + i) % _filletRays);
      i++;
    }
    run.add((run.last + 1) % _filletRays);
    fillet.addPolygon(<Offset>[
      ..._withoutStraightPoints(<Offset>[
        for (final int k in run) common.point + rays[k] * joinedEdge[k],
      ]),
      ..._withoutStraightPoints(<Offset>[
        for (final int k in run.reversed)
          common.point + rays[k] * math.max(edge[k] - _filletInset, 0),
      ]),
    ], true);
  }
  return fillet;
}

// A point of a fillet's edge closer than this to the line through the ones
// kept beside it adds nothing a screen shows (a 66th of a pixel at 3x), and
// every vertex makes the unions and differences over the body slower. One
// a degree, a notch's arc is about a thousandth of a point off straight.
const double _straightTolerance = .005;

/// [points] without the ones that lie on the line between their neighbors,
/// to [_straightTolerance] (Ramer-Douglas-Peucker), ends kept.
List<Offset> _withoutStraightPoints(final List<Offset> points) {
  if (points.length <= _turnPoints) return points;
  final List<bool> keep = List<bool>.filled(points.length, false);
  keep[0] = true;
  keep[points.length - 1] = true;
  final List<(int, int)> spans = <(int, int)>[(0, points.length - 1)];
  while (spans.isNotEmpty) {
    final (int from, int to) = spans.removeLast();
    final Offset a = points[from];
    final Offset line = points[to] - a;
    final double length = line.distance;
    double farthest = 0;
    int at = -1;
    for (int i = from + 1; i < to; i++) {
      final Offset toPoint = points[i] - a;
      final double off = length == 0
          ? toPoint.distance
          : (line.dx * toPoint.dy - line.dy * toPoint.dx).abs() / length;
      if (off > farthest) {
        farthest = off;
        at = i;
      }
    }
    if (at < 0 || farthest <= _straightTolerance) continue;
    keep[at] = true;
    spans
      ..add((from, at))
      ..add((at, to));
  }
  return <Offset>[
    for (int i = 0; i < points.length; i++)
      if (keep[i]) points[i],
  ];
}

/// How far from [start], a point inside [shape], a ray along [direction]
/// (a unit vector) stays inside it. A rounded rectangle with one radius is
/// its inner rectangle grown by that radius: the ray leaves through a flat
/// side, or through the corner circle it reaches instead.
double _leavesRoundedRectangle(
  final RRect shape,
  final Offset start,
  final Offset direction,
) {
  final double radius = shape.tlRadiusX;
  final double innerX = shape.width * _half - radius;
  final double innerY = shape.height * _half - radius;
  final Offset from = start - shape.center;
  double toSide(
    final double position,
    final double heading,
    final double half,
  ) {
    if (heading == 0) return double.infinity;
    final double side = heading > 0 ? half : -half;
    return (side - position) / heading;
  }

  final double box = math.min(
    toSide(from.dx, direction.dx, innerX + radius),
    toSide(from.dy, direction.dy, innerY + radius),
  );
  final Offset atBox = from + direction * box;
  if (atBox.dx.abs() <= innerX || atBox.dy.abs() <= innerY) return box;
  // The corner circle on that side: the larger root of |from + t d - c| = r.
  final Offset corner = Offset(
    atBox.dx > 0 ? innerX : -innerX,
    atBox.dy > 0 ? innerY : -innerY,
  );
  final Offset away = from - corner;
  final double along = away.dx * direction.dx + away.dy * direction.dy;
  final double rest = away.distanceSquared - radius * radius;
  return -along + math.sqrt(math.max(along * along - rest, 0));
}

/// How far from [start], a point inside [hull], a ray along [direction]
/// stays inside it.
double _leavesConvex(
  final List<Offset> hull,
  final Offset start,
  final Offset direction,
) {
  double exit = double.infinity;
  for (int i = 0; i < hull.length; i++) {
    final a = hull[i];
    final b = hull[(i + 1) % hull.length];
    final edge = b - a;
    final turning = edge.dx * direction.dy - edge.dy * direction.dx;
    if (turning >= 0) continue;
    final room = edge.dx * (start.dy - a.dy) - edge.dy * (start.dx - a.dx);
    exit = math.min(exit, room / -turning);
  }
  return exit;
}

const int _outlineSamplesPerCorner = 32;

List<Offset> _outlinePoints(final RRect shape) {
  final double radius = shape.tlRadiusX;
  final Rect centers = shape.outerRect.deflate(radius);
  final List<Offset> corners = <Offset>[
    centers.bottomRight,
    centers.bottomLeft,
    centers.topLeft,
    centers.topRight,
  ];
  return <Offset>[
    for (int corner = 0; corner < corners.length; corner++)
      for (int i = 0; i <= _outlineSamplesPerCorner; i++)
        corners[corner] +
            Offset.fromDirection(
              _quarterTurn * (corner + i / _outlineSamplesPerCorner),
              radius,
            ),
  ];
}

// Monotone chain.
List<Offset> _convexHull(final List<Offset> points) {
  final sorted = [...points]
    ..sort((final a, final b) {
      final byX = a.dx.compareTo(b.dx);
      return byX != 0 ? byX : a.dy.compareTo(b.dy);
    });
  double turn(final Offset o, final Offset a, final Offset b) =>
      (a.dx - o.dx) * (b.dy - o.dy) - (a.dy - o.dy) * (b.dx - o.dx);
  List<Offset> half(final Iterable<Offset> ordered) {
    final chain = <Offset>[];
    for (final point in ordered) {
      while (chain.length >= _turnPoints &&
          turn(chain[chain.length - _turnPoints], chain.last, point) <= 0) {
        chain.removeLast();
      }
      chain.add(point);
    }
    return chain..removeLast();
  }

  return [...half(sorted), ...half(sorted.reversed)];
}
