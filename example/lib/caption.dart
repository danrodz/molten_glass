import 'package:flutter/widgets.dart';

import 'demo_style.dart';

// Black at 62% keeps white text above 5.8:1 even over pure white, so the
// captions stay readable over any part of the busy backdrop.
const Color _captionScrim = Color(0x9E000000);
const double _captionCornerRadius = 8;
const EdgeInsets _captionPadding = EdgeInsets.symmetric(
  horizontal: 8,
  vertical: 3,
);
const double _captionLetterSpacing = 0.3;

/// A small label that sits directly on the busy backdrop (not on glass), on a
/// dark scrim so it always meets WCAG AA.
class Caption extends StatelessWidget {
  /// Creates a caption.
  const Caption(this.text, {this.bold = true, super.key});

  /// The caption text.
  final String text;

  /// Bold (section captions) or regular (counters).
  final bool bold;

  FontWeight get _fontWeight {
    if (bold) return FontWeight.w700;
    return FontWeight.w500;
  }

  @override
  Widget build(final BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: _captionScrim,
        borderRadius: BorderRadius.circular(_captionCornerRadius),
      ),
      child: Padding(
        padding: _captionPadding,
        child: Text(
          text,
          style: TextStyle(
            fontSize: DemoFontSize.caption,
            fontWeight: _fontWeight,
            color: DemoColors.white,
            letterSpacing: _captionLetterSpacing,
          ),
        ),
      ),
    );
  }
}
