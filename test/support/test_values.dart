import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Bytes per pixel in an RGBA capture, one per channel.
const int bytesPerPixel = 4;

/// Offsets of the channels inside one RGBA pixel.
const int redByte = 0;
const int greenByte = 1;
const int blueByte = 2;
const int alphaByte = 3;

/// A grey light enough that a plan over it needs no overlay (a fake
/// capture is plain color, without the overlay a real one would show).
const Color lightGlassGrey = Color(0xFFF2F2F2);

/// A near-black backdrop, dark enough to flip a label to the light side.
const Color darkBackdrop = Color(0xFF15171C);

/// The step sample-timing tests advance the clock by.
const Duration sampleTimingStep = Duration(milliseconds: 50);

/// How long a pixel read-back takes to finish on the real clock.
const Duration readBackTime = Duration(milliseconds: 60);

/// A page route's transition, and a dialog's, as the route tests use them.
const Duration pageTransition = Duration(milliseconds: 350);
const Duration dialogTransition = Duration(milliseconds: 150);

/// A channel at full strength.
const int opaqueByte = 255;

const Color white = Color(0xFFFFFFFF);
const Color black = Color(0xFF000000);

/// A Material icon (add), drawn from the private-use code points the
/// package treats as icons.
const IconData addIcon = IconData(0xe047, fontFamily: 'MaterialIcons');

/// Long enough for a held press to finish growing (the press-in animation
/// is shorter), and how far along it counts as grown.
const Duration pressSettleTime = Duration(milliseconds: 200);
const double pressSettledProgress = 0.9;

/// The growth of held interactive glass as measured on Apple's glass. It is
/// written out here, not read from the package, so a change to the
/// package's constant fails the tests that use it.
const double applePressedScale = 1.14;

/// Writes [color], opaque, into the pixel at [byte] of an RGBA buffer.
void writeOpaquePixel(Uint8List rgba, int byte, Color color) {
  rgba[byte + redByte] = (color.r * opaqueByte).round();
  rgba[byte + greenByte] = (color.g * opaqueByte).round();
  rgba[byte + blueByte] = (color.b * opaqueByte).round();
  rgba[byte + alphaByte] = opaqueByte;
}

/// An RGBA buffer of [width] by [height] pixels, every one [color].
Uint8List solidRgba(int width, int height, Color color) {
  final Uint8List rgba = Uint8List(width * height * bytesPerPixel);
  for (int index = 0; index < width * height; index++) {
    writeOpaquePixel(rgba, index * bytesPerPixel, color);
  }
  return rgba;
}

/// The glass layer's render widget (a private type).
Finder findGlassLayerRenderWidget() {
  return find.byWidgetPredicate(
    (Widget widget) =>
        widget.runtimeType.toString() == '_GlassLayerRenderWidget',
  );
}
