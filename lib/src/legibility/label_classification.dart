import 'package:flutter/painting.dart';

// WCAG 2.2 "large text": 18 pt (24 logical pixels) regular, or 14 pt
// (18.66 logical pixels) bold.
const double _largeTextFontSize = 24;
const double _largeBoldTextFontSize = 18.66;
const int _boldFontWeight = 700;

// Icon fonts (Material Icons, Cupertino Icons, most custom sets) put their
// glyphs in the Unicode Private Use Areas: the one in the Basic Multilingual
// Plane, and the two supplementary planes newer Material icons use.
const List<(int first, int last)> _privateUseAreas = <(int, int)>[
  (0xE000, 0xF8FF),
  (0xF0000, 0xFFFFD),
  (0x100000, 0x10FFFD),
];

/// Whether [text] is an icon: a single glyph from an icon font's Private
/// Use Area, as `Icon` draws it.
bool isIconText(final InlineSpan text) {
  final String plain = text.toPlainText(includeSemanticsLabels: false);
  if (plain.runes.length != 1) return false;
  final int codePoint = plain.runes.first;
  for (final (int first, int last) in _privateUseAreas) {
    if (codePoint >= first && codePoint <= last) return true;
  }
  return false;
}

/// Whether [style], drawn through [textScaler], is WCAG large text. WCAG
/// counts the size the reader sees, so a 17-point label at twice the text
/// size is large.
bool isLargeText(
  final TextStyle? style, {
  final TextScaler textScaler = TextScaler.noScaling,
}) {
  final double? styleFontSize = style?.fontSize;
  if (styleFontSize == null) return false;
  final double fontSize = textScaler.scale(styleFontSize);
  if (fontSize >= _largeTextFontSize) return true;
  final int weight = style?.fontWeight?.value ?? FontWeight.normal.value;
  return weight >= _boldFontWeight && fontSize >= _largeBoldTextFontSize;
}
