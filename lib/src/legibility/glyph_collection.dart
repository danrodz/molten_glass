import 'package:flutter/rendering.dart';

import '../glass_layer_member.dart';
import 'label_classification.dart';
import 'legibility_math.dart';

/// The labels drawn under [element] (its descendants, not itself), as glyphs
/// in [layerBox]'s coordinates. The walk doesn't enter a node [isNestedGlass]
/// accepts: nested glass plans its own labels.
List<GlassGlyph> collectGlyphs(
  final RenderObject element,
  final RenderBox layerBox, {
  required final bool Function(RenderObject node) isNestedGlass,
  final Color? inheritedInk,
}) {
  final List<GlassGlyph> glyphs = <GlassGlyph>[];
  _visitParagraphs(element, isNestedGlass, (final RenderParagraph paragraph) {
    glyphs.add(_glyphOf(paragraph, layerBox, inheritedInk: inheritedInk));
  });
  return glyphs;
}

/// Collects the ink that is already laid out before the first sample.
({Set<Color> inks, bool allLarge}) collectOpeningInks(
  final RenderObject element,
  final RenderBox layerBox, {
  required final bool Function(RenderObject node) isNestedGlass,
  required final Color inheritedInk,
  required final Rect? visibleClip,
}) {
  final Set<Color> inks = <Color>{};
  bool allLarge = true;
  _visitParagraphs(element, isNestedGlass, (final RenderParagraph paragraph) {
    if (visibleClip != null &&
        !visibleClip.overlaps(_glyphOf(paragraph, layerBox).rect)) {
      return;
    }
    _visitSpanInks(paragraph.text, inheritedInk, (final Color? ink) {
      if (ink == null || ink.a == 0) return;
      inks.add(ink);
      allLarge = allLarge && _largeLabel(paragraph, isIconText(paragraph.text));
    });
  });
  return (inks: inks, allLarge: allLarge);
}

bool _largeLabel(final RenderParagraph paragraph, final bool isIcon) =>
    isIcon ||
    isLargeText(paragraph.text.style, textScaler: paragraph.textScaler);

void _visitSpanInks(
  final InlineSpan span,
  final Color? inherited,
  final void Function(Color?) onInk,
) {
  if (span is! TextSpan) return;
  final Paint? foreground = span.style?.foreground;
  final Color? color = foreground != null && foreground.shader == null
      ? foreground.color
      : span.style?.color ?? inherited;
  if (span.text?.isNotEmpty ?? false) onInk(color);
  for (final InlineSpan child in span.children ?? const <InlineSpan>[]) {
    _visitSpanInks(child, color, onInk);
  }
}

void _visitParagraphs(
  final RenderObject element,
  final bool Function(RenderObject node) isNestedGlass,
  final void Function(RenderParagraph paragraph) onParagraph,
) {
  void visit(final RenderObject node) {
    if (isNestedGlass(node)) return;
    // A word on its own solid color, a red dot with a white 3, asks nothing
    // of the glass and doesn't count for the piece it sits in.
    if (_paintsOwnGround(node)) return;
    if (node is RenderParagraph &&
        node.hasSize &&
        node.text
            .toPlainText(
              includeSemanticsLabels: false,
              includePlaceholders: false,
            )
            .isNotEmpty) {
      onParagraph(node);
    }
    node.visitChildren((final RenderObject child) {
      if (node.paintsChild(child)) visit(child);
    });
  }

  element.visitChildren(visit);
}

bool _paintsOwnGround(final RenderObject node) {
  if (node is RenderDecoratedBox &&
      node.position == DecorationPosition.background) {
    final decoration = node.decoration;
    if (decoration is BoxDecoration &&
        decoration.gradient == null &&
        decoration.image == null &&
        (decoration.color?.a ?? 0) == 1) {
      return true;
    }
    if (decoration is ShapeDecoration &&
        decoration.gradient == null &&
        decoration.image == null &&
        (decoration.color?.a ?? 0) == 1) {
      return true;
    }
  }
  return node is RenderPhysicalShape && node.color.a == 1 ||
      node is RenderPhysicalModel && node.color.a == 1;
}

GlassGlyph _glyphOf(
  final RenderParagraph paragraph,
  final RenderBox layerBox, {
  final Color? inheritedInk,
}) {
  final TextStyle? style = paragraph.text.style;
  final Set<Color?> inks = <Color?>{};
  _visitSpanInks(paragraph.text, null, inks.add);
  final Color? color = inks.length == 1 ? inks.single : style?.color;
  final bool isIcon = isIconText(paragraph.text);
  return GlassGlyph(
    rect: MatrixUtils.transformRect(
      paragraph.getTransformTo(layerBox),
      _laidOutTextBounds(paragraph),
    ),
    color: color,
    hasDeveloperColor: inks.any(
      (final ink) =>
          ink != null &&
          ink != inheritedInk &&
          !isLayerForeground(ink, mayBeFaded: isIcon),
    ),
    isLarge: _largeLabel(paragraph, isIcon),
  );
}

// Where the text actually is inside its paragraph box. A Text stretched to
// fill its glass has a box covering the whole element, which would leave no
// backdrop around it to sample.
Rect _laidOutTextBounds(final RenderParagraph paragraph) {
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
