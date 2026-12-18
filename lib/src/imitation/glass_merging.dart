import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../glass_member_geometry.dart';

/// How much of the shorter element's thickness a fully closed bridge covers.
const double _bridgeFullThicknessFraction = 0.92;

/// Shapes the neck: above 1 the bridge stays thin until the elements are close.
const double _bridgeNeckExponent = 1.6;

// How far into each element (as a share of its end's corner radius) a bridge
// starts, so it joins the body rather than the rounded end.
const double _bridgeAttachDepth = 0.6;

/// The empty distance between two rectangles; zero when they touch or overlap.
double distanceBetweenRectangles(Rect first, Rect second) {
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

/// Whether two elements merge into one piece of glass, the way
/// `UIGlassContainerEffect.spacing` decides it: overlapping elements always
/// merge inside a container, and separate ones merge once the gap between
/// them is smaller than [mergeSpacing].
bool shouldMerge(Rect first, Rect second, double mergeSpacing) {
  if (first.overlaps(second)) return true;
  return distanceBetweenRectangles(first, second) < mergeSpacing;
}

/// Groups members into clusters that render as one piece of glass. Returns
/// lists of indexes into [members], each cluster in member order.
///
/// [mergeSpacing] null means no container: every member is its own piece.
List<List<int>> buildGlassClusters(
  List<GlassMemberGeometry> members,
  double? mergeSpacing,
) {
  final List<int> parents = List<int>.generate(
    members.length,
    (int memberIndex) => memberIndex,
  );

  int findRoot(int index) {
    int root = index;
    while (parents[root] != root) {
      root = parents[root];
    }
    return root;
  }

  if (mergeSpacing != null) {
    for (int first = 0; first < members.length; first++) {
      for (int second = first + 1; second < members.length; second++) {
        if (!shouldMerge(
          members[first].bounds,
          members[second].bounds,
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
/// The neck is thin when the gap is close to [mergeSpacing] and thickens as
/// the elements approach, with concave sides, like two drops reaching for
/// each other.
Path? buildMergeBridge(RRect first, RRect second, double mergeSpacing) {
  if (mergeSpacing <= 0) return null;
  final Rect firstRect = first.outerRect;
  final Rect secondRect = second.outerRect;
  if (firstRect.overlaps(secondRect)) return null;

  final double verticalOverlap =
      math.min(firstRect.bottom, secondRect.bottom) -
      math.max(firstRect.top, secondRect.top);
  if (verticalOverlap > 0) {
    return _buildHorizontalBridge(first, second, mergeSpacing);
  }
  final double horizontalOverlap =
      math.min(firstRect.right, secondRect.right) -
      math.max(firstRect.left, secondRect.left);
  if (horizontalOverlap > 0) {
    return _transposed(
      _buildHorizontalBridge(
        _transposeRRect(first),
        _transposeRRect(second),
        mergeSpacing,
      ),
    );
  }
  return null;
}

Path? _buildHorizontalBridge(RRect first, RRect second, double mergeSpacing) {
  final RRect left = first.center.dx <= second.center.dx ? first : second;
  final RRect right = identical(left, first) ? second : first;
  final double gap = right.left - left.right;
  if (gap >= mergeSpacing) return null;

  final double closeness = 1 - (gap / mergeSpacing).clamp(0.0, 1.0);
  final double overlapTop = math.max(left.top, right.top);
  final double overlapBottom = math.min(left.bottom, right.bottom);
  final double centerY = (overlapTop + overlapBottom) / 2;
  final double thinnerHeight = math.min(left.height, right.height);
  final double attachHalfHeight =
      thinnerHeight * _bridgeFullThicknessFraction / 2;
  final double neckHalfHeight =
      attachHalfHeight * math.pow(closeness, _bridgeNeckExponent);

  // Start and end inside each element, past its rounded end, so the bridge
  // joins the body instead of the corner.
  final double startX =
      left.right -
      math.min(left.tlRadiusX, left.width / 2) * _bridgeAttachDepth;
  final double endX =
      right.left +
      math.min(right.tlRadiusX, right.width / 2) * _bridgeAttachDepth;
  final double middleX = (startX + endX) / 2;

  return Path()
    ..moveTo(startX, centerY - attachHalfHeight)
    ..quadraticBezierTo(
      middleX,
      centerY - neckHalfHeight,
      endX,
      centerY - attachHalfHeight,
    )
    ..lineTo(endX, centerY + attachHalfHeight)
    ..quadraticBezierTo(
      middleX,
      centerY + neckHalfHeight,
      startX,
      centerY + attachHalfHeight,
    )
    ..close();
}

RRect _transposeRRect(RRect source) {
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

Path? _transposed(Path? path) => path?.transform(_transposeMatrix);
