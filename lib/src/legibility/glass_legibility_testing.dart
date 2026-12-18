import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';

import '../glass_layer.dart';

/// Test helpers for the legibility layer, for apps that check their own
/// screens' contrast in widget tests.
abstract final class GlassLegibilityTesting {
  /// Samples what is on screen under every glass element and applies the
  /// resulting label colors and overlays. In widget tests the automatic
  /// sampling never completes (it is async under fake time), so call this
  /// inside `tester.runAsync` and pump afterwards:
  ///
  /// ```dart
  /// await tester.runAsync(GlassLegibilityTesting.sampleNow);
  /// await tester.pump();
  /// ```
  @visibleForTesting
  static Future<void> sampleNow() async {
    final List<RenderGlassLayer> layers = <RenderGlassLayer>[];
    void visit(final RenderObject node) {
      if (node is RenderGlassLayer) layers.add(node);
      node.visitChildren(visit);
    }

    for (final RenderView view in RendererBinding.instance.renderViews) {
      visit(view);
    }
    await Future.wait(
      layers.map((final layer) => layer.controller.sampleLegibilityNow()),
    );
  }
}
