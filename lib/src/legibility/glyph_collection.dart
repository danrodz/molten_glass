import 'package:flutter/rendering.dart';

import '../glass_layer_member.dart';
import 'label_classification.dart';
import 'legibility_math.dart';

/// The labels drawn under [element] (its descendants, not itself), as glyphs
/// in [layerBox]'s coordinates. The walk doesn't enter a node [isNestedGlass]
/// accepts: nested glass plans its own labels.
List<GlassGlyph> collectGlyphs(
  RenderObject element,
  RenderBox layerBox, {
  required bool Function(RenderObject node) isNestedGlass,
}) {
  final List<GlassGlyph> glyphs = <GlassGlyph>[];
  void visit(RenderObject node) {
    if (isNestedGlass(node)) return;
    if (node is RenderParagraph && node.hasSize) {
      glyphs.add(_glyphOf(node, layerBox));
      return;
    }
    node.visitChildren(visit);
  }

  element.visitChildren(visit);
  return glyphs;
}

GlassGlyph _glyphOf(RenderParagraph paragraph, RenderBox layerBox) {
  final TextStyle? style = paragraph.text.style;
  final Color? color = style?.color;
  final bool isIcon = isIconText(paragraph.text);
  return GlassGlyph(
    rect: MatrixUtils.transformRect(
      paragraph.getTransformTo(layerBox),
      _laidOutTextBounds(paragraph),
    ),
    color: color,
    hasDeveloperColor:
        color != null && !isLayerForeground(color, mayBeFaded: isIcon),
    isLarge: isIcon || isLargeText(style, textScaler: paragraph.textScaler),
  );
}

// Where the text actually is inside its paragraph box. A Text stretched to
// fill its glass has a box covering the whole element, which would leave no
// backdrop around it to sample.
Rect _laidOutTextBounds(RenderParagraph paragraph) {
  final int length = paragraph.text
      .toPlainText(includeSemanticsLabels: false)
      .length;
  final List<TextBox> boxes = paragraph.getBoxesForSelection(
    TextSelection(baseOffset: 0, extentOffset: length),
  );
  if (boxes.isEmpty) return Offset.zero & paragraph.size;
  Rect bounds = boxes.first.toRect();
  for (final TextBox box in boxes.skip(1)) {
    bounds = bounds.expandToInclude(box.toRect());
  }
  return bounds;
}
