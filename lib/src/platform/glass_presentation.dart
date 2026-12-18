import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'glass_channel_protocol.dart';

/// The raster and host signals for adding a platform view to an existing scene.
class GlassPresentation {
  static final _engine = GlassPresentation();

  /// A fake host can report frame delivery without a running iOS engine.
  @visibleForTesting
  static GlassPresentation? debugHost;

  /// The host serving this isolate.
  static GlassPresentation get instance {
    if (kDebugMode && debugHost != null) return debugHost!;
    return _engine;
  }

  /// Look for a previously laid-out background below the new member.
  /// Hidden tabs and new backgrounds need a visible raster of their own.
  bool hasBackdrop(final BuildContext context) {
    bool? established;
    RenderObject? branch;
    context.visitAncestorElements((final element) {
      if (element is! RenderObjectElement) return true;
      final render = element.renderObject;
      if (render is RenderIndexedStack ||
          (render is RenderOffstage && render.offstage) ||
          (render is RenderOpacity && render.opacity == 0) ||
          (render is RenderAnimatedOpacity && render.opacity.value == 0)) {
        established = false;
        return false;
      }
      if (render is RenderStack) {
        established ??= render.hasSize && _paintsBefore(render, branch);
      }
      if (element.widget is ColoredBox || element.widget is DecoratedBox) {
        established ??= render is RenderBox && render.hasSize;
      }
      branch = render;
      return true;
    });
    return established ?? false;
  }

  /// Whether a child of [stack] below [branch] is laid out and painted. A tab
  /// switcher keeps its other tabs in the same Stack, offstage: laid out,
  /// never painted, so they aren't a backdrop.
  static bool _paintsBefore(
    final RenderStack stack,
    final RenderObject? branch,
  ) {
    for (
      RenderBox? child = stack.firstChild;
      child != null && child != branch;
      child = stack.childAfter(child)
    ) {
      final hidden =
          (child is RenderOffstage && child.offstage) ||
          (child is RenderOpacity && child.opacity == 0) ||
          (child is RenderAnimatedOpacity && child.opacity.value == 0);
      if (!hidden && child.hasSize) return true;
    }
    return false;
  }

  /// The number of the frame being built, or -1 on a warm-up frame.
  int get frameNumber => ui.PlatformDispatcher.instance.frameData.frameNumber;

  /// Register before submitting the scene. Reports can arrive in batches.
  void listen(final ui.TimingsCallback callback) {
    WidgetsBinding.instance.addTimingsCallback(callback);
  }

  /// Stop receiving reports as soon as the frame arrives or the layer leaves.
  void stop(final ui.TimingsCallback callback) {
    WidgetsBinding.instance.removeTimingsCallback(callback);
  }

  bool _shown = false;

  /// Already past the embedder's launch cover.
  bool get shown => _shown;

  /// Rasterizing the first frame starts the iOS launch fade. Wait for
  /// FlutterViewController to finish removing the cover as well.
  late final Future<void> displayed = _waitForDisplay();

  /// Completes at the first raster submitted by the binding.
  Future<void> get firstRaster =>
      WidgetsBinding.instance.waitUntilFirstFrameRasterized;

  Future<void> _waitForDisplay() async {
    await firstRaster;
    const channel = MethodChannel(moltenGlassPluginChannelName);
    await channel.invokeMethod<void>(glassDisplayMethod);
    _shown = true;
  }
}
