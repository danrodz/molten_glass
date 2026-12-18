import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import 'test_values.dart';

/// Chroma (max minus min channel, 0 to 1): how colorful a pixel is. This is
/// what reads as "neon"; HSV saturation can drop while chroma rises (a milky
/// fill lowers the ratio even as a saturation boost makes the color glow).
double chroma(int red, int green, int blue) {
  final int maximum = <int>[red, green, blue].reduce(math.max);
  final int minimum = <int>[red, green, blue].reduce(math.min);
  return (maximum - minimum) / opaqueByte;
}

/// The mean [chroma] over [area] of an RGBA capture [width] pixels wide.
double meanChroma(ByteData pixels, int width, Rect area) {
  double total = 0;
  int count = 0;
  for (int y = area.top.toInt(); y < area.bottom.toInt(); y++) {
    for (int x = area.left.toInt(); x < area.right.toInt(); x++) {
      final int byte = (y * width + x) * bytesPerPixel;
      total += chroma(
        pixels.getUint8(byte + redByte),
        pixels.getUint8(byte + greenByte),
        pixels.getUint8(byte + blueByte),
      );
      count += 1;
    }
  }
  return total / count;
}
