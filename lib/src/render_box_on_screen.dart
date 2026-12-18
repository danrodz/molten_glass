import 'package:flutter/rendering.dart';

/// Where a render box is on screen, in logical pixels.
extension RenderBoxOnScreen on RenderBox {
  /// The view whose current scene contains this box.
  RenderView? get renderView {
    RenderObject root = this;
    while (root.parent != null) {
      root = root.parent!;
    }
    return root is RenderView ? root : null;
  }

  /// [localRect], given in this box's coordinates, on screen.
  Rect rectOnScreen(final Rect localRect) {
    return MatrixUtils.transformRect(getTransformTo(null), localRect);
  }

  /// This box's own area on screen.
  Rect get areaOnScreen => rectOnScreen(Offset.zero & size);

  /// [screenRect], given on screen, in this box's coordinates: the inverse
  /// of [rectOnScreen], so a scaled or moved box reads it in its own units.
  Rect rectFromScreen(final Rect screenRect) {
    final Matrix4 toScreen = getTransformTo(null);
    if (toScreen.determinant() == 0) return Rect.zero;
    return MatrixUtils.transformRect(Matrix4.inverted(toScreen), screenRect);
  }
}
