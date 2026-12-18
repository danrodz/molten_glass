import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/glass_member_geometry.dart';
import 'package:molten_glass/src/imitation/glass_merging.dart';

GlassMemberGeometry _circleAt(final int identifier, final double left) {
  return GlassMemberGeometry(
    identifier: identifier,
    bounds: Rect.fromLTWH(left, 0, 44, 44),
    shape: const GlassShape.circle(),
    style: GlassStyle.regular,
    tint: null,
    interactive: true,
    tappable: true,
  );
}

void main() {
  test('distance between rectangles is the empty gap, zero when touching', () {
    const Rect first = Rect.fromLTWH(0, 0, 10, 10);
    expect(
      distanceBetweenRectangles(first, const Rect.fromLTWH(15, 0, 10, 10)),
      5,
    );
    expect(
      distanceBetweenRectangles(first, const Rect.fromLTWH(10, 0, 10, 10)),
      0,
    );
    expect(
      distanceBetweenRectangles(first, const Rect.fromLTWH(13, 14, 5, 5)),
      5,
    );
  });

  test('a close pair merges while a distant neighbor stays apart', () {
    final List<GlassMemberGeometry> members = <GlassMemberGeometry>[
      _circleAt(1, 0),
      _circleAt(2, 50),
      _circleAt(3, 200),
    ];
    final List<List<int>> clusters = buildGlassClusters(members, 16);
    expect(clusters, <List<int>>[
      <int>[0, 1],
      <int>[2],
    ]);
  });

  test('a 10 point gap stays open at spacing 16', () {
    List<List<int>> clustersAtGap(final double gap) {
      return buildGlassClusters(<GlassMemberGeometry>[
        _circleAt(1, 0),
        _circleAt(2, 44 + gap),
      ], 16);
    }

    expect(clustersAtGap(8), hasLength(1));
    expect(clustersAtGap(10), hasLength(2));
    expect(clustersAtGap(16), hasLength(2));
    expect(clustersAtGap(20), hasLength(2));
    expect(clustersAtGap(31), hasLength(2));
  });

  test('without a container nothing merges', () {
    final List<GlassMemberGeometry> members = <GlassMemberGeometry>[
      _circleAt(1, 0),
      _circleAt(2, 44),
    ];
    expect(buildGlassClusters(members, null), hasLength(2));
  });

  test('merging is transitive along a row', () {
    final List<GlassMemberGeometry> members = <GlassMemberGeometry>[
      _circleAt(1, 0),
      _circleAt(2, 48),
      _circleAt(3, 96),
    ];
    expect(buildGlassClusters(members, 10), hasLength(1));
  });

  test('a bridge appears only for close, side-by-side elements', () {
    final RRect left = RRect.fromRectAndRadius(
      const Rect.fromLTWH(0, 0, 44, 44),
      const Radius.circular(22),
    );
    final RRect near = left.shift(const Offset(50, 0));
    final RRect far = left.shift(const Offset(100, 0));
    final RRect diagonal = left.shift(const Offset(50, 50));
    final RRect below = left.shift(const Offset(0, 50));
    expect(buildMergeBridge(left, near, 16), isNotNull);
    expect(buildMergeBridge(left, far, 16), isNull);
    expect(buildMergeBridge(left, diagonal, 16), isNull);
    expect(buildMergeBridge(left, below, 16), isNotNull);
  });

  test('a closer pair gets a thicker neck', () {
    final RRect left = RRect.fromRectAndRadius(
      const Rect.fromLTWH(0, 0, 44, 44),
      const Radius.circular(22),
    );
    double neckHeightAtGap(final double gap) {
      final Path bridge = buildMergeBridge(
        left,
        left.shift(Offset(44 + gap, 0)),
        20,
      )!;
      final double middleX = 44 + gap / 2;
      double top = double.infinity;
      double bottom = double.negativeInfinity;
      for (double y = -30; y <= 74; y += 0.25) {
        if (!bridge.contains(Offset(middleX, y))) continue;
        if (y < top) top = y;
        if (y > bottom) bottom = y;
      }
      return bottom - top;
    }

    expect(neckHeightAtGap(2), greaterThan(neckHeightAtGap(9)));
  });
}
