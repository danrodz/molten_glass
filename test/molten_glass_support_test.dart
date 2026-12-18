import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:molten_glass/molten_glass.dart';
import 'package:molten_glass/src/platform/molten_glass_support.dart';

void main() {
  tearDown(() {
    MoltenGlassSupport.debugIsAvailableOverride = null;
    debugDefaultTargetPlatformOverride = null;
  });

  group('parseMajorOperatingSystemVersion', () {
    test('reads the iOS version string format', () {
      expect(
        parseMajorOperatingSystemVersion('Version 26.1 (Build 23B74)'),
        26,
      );
      expect(
        parseMajorOperatingSystemVersion('Version 18.6 (Build 22G86)'),
        18,
      );
    });

    test('reads a bare version', () {
      expect(parseMajorOperatingSystemVersion('26.0'), 26);
      expect(parseMajorOperatingSystemVersion('27'), 27);
    });

    test('returns null when there is no number', () {
      expect(parseMajorOperatingSystemVersion(null), isNull);
      expect(parseMajorOperatingSystemVersion('unknown'), isNull);
    });
  });

  group('resolveRenderPath', () {
    test('imitation is always honored', () {
      MoltenGlassSupport.debugIsAvailableOverride = true;
      expect(
        MoltenGlassSupport.resolveRenderPath(GlassRenderMode.imitation),
        GlassRenderPath.imitation,
      );
    });

    test('automatic follows availability', () {
      MoltenGlassSupport.debugIsAvailableOverride = true;
      expect(
        MoltenGlassSupport.resolveRenderPath(GlassRenderMode.automatic),
        GlassRenderPath.native,
      );
      MoltenGlassSupport.debugIsAvailableOverride = false;
      expect(
        MoltenGlassSupport.resolveRenderPath(GlassRenderMode.automatic),
        GlassRenderPath.imitation,
      );
    });

    test('off iOS there is nothing native to host, so it imitates', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      expect(MoltenGlassSupport.isAvailable, isFalse);
      expect(
        MoltenGlassSupport.resolveRenderPath(GlassRenderMode.native),
        GlassRenderPath.imitation,
      );
    });

    test('the test host (not iOS 26) imitates by default', () {
      expect(
        MoltenGlassSupport.resolveRenderPath(GlassRenderMode.automatic),
        GlassRenderPath.imitation,
      );
    });
  });
}
