import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

import 'color_math.dart';
import 'glass_element.dart';
import 'glass_shape.dart';
import 'glass_look.dart';
import 'glass_style.dart';

/// Apple's minimum touch target (Human Interface Guidelines), in points.
const double _appleMinimumTouchTarget = 44;

/// Android's minimum touch target (Material accessibility), in dp.
const double _androidMinimumTouchTarget = 48;

const EdgeInsets _capsuleContentPadding = EdgeInsets.symmetric(
  horizontal: 20,
  vertical: 12,
);
const EdgeInsets _iconContentPadding = EdgeInsets.all(12);

const double _labelFontSize = 17;
const FontWeight _labelFontWeight = FontWeight.w600;
const double _iconSize = 22;

/// The label color when the legibility layer is off and no
/// [GlassButton.foregroundColor] is given.
const Color _unmanagedForeground = opaqueWhite;

/// A Liquid Glass button: a [GlassSurface] that reports taps.
///
/// With the automatic renderer on iOS 26 and later the glass is a
/// `UIGlassEffect` with `isInteractive`
/// set when [interactive] is true, and its touches go to UIKit. Elsewhere
/// Flutter grows and brightens the glass under the finger.
///
/// A circle button sizes itself to a square around [child]:
///
/// ```dart
/// GlassButton(
///   shape: const GlassShape.circle(),
///   onPressed: () {},
///   child: const Icon(CupertinoIcons.heart_fill),
/// )
/// ```
class GlassButton extends StatelessWidget {
  /// Creates a glass button.
  const GlassButton({
    required this.onPressed,
    required this.child,
    this.shape = const GlassShape.capsule(),
    this.style = GlassStyle.regular,
    this.look,
    this.tint,
    this.interactive = true,
    this.padding,
    this.foregroundColor,
    this.minimumSize,
    this.renderMode = GlassRenderMode.automatic,
    this.semanticLabel,
    this.adaptiveLegibility = true,
    super.key,
  });

  /// Called when the button is tapped. Null disables the button.
  final VoidCallback? onPressed;

  /// The label or icon.
  final Widget child;

  /// The glass outline. Capsule by default, like Apple's glass buttons.
  final GlassShape shape;

  /// Regular or clear glass. A [look], or one set around it with
  /// [GlassLook.scope], decides the material instead, its style included.
  final GlassStyle style;

  /// Overrides the nearest group or app look, including its base style.
  final GlassLook? look;

  /// Colors the glass, like `UIGlassEffect.tintColor`; use it for the
  /// prominent action.
  final Color? tint;

  /// Whether the glass reacts to the finger, like
  /// `UIGlassEffect.isInteractive`. On by default for buttons.
  final bool interactive;

  /// Space around [child]. Defaults to a capsule's label padding, or an even
  /// padding for circles.
  final EdgeInsetsGeometry? padding;

  /// Color for text and icons in [child]. By default the legibility layer
  /// picks light or dark from what is behind the button; with a color given,
  /// it keeps that color and only dims or lifts the glass under it.
  final Color? foregroundColor;

  /// Whether the label color and a dim or lift of the glass under it adapt
  /// to what is actually behind the button, aiming for WCAG AA contrast
  /// (7:1 with Increase Contrast; see the package README). On by
  /// default. Off, the label is [foregroundColor] (white by default) and a
  /// disabled label is dimmed by a fixed amount.
  final bool adaptiveLegibility;

  /// Smallest width and height of the button.
  ///
  /// Defaults to the platform's minimum touch target: 48 on Android and
  /// Fuchsia, 44 everywhere else.
  final double? minimumSize;

  double get _resolvedMinimumSize {
    final double? customMinimum = minimumSize;
    if (customMinimum != null) return customMinimum;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
      case TargetPlatform.fuchsia:
        return _androidMinimumTouchTarget;
      case TargetPlatform.iOS:
      case TargetPlatform.macOS:
      case TargetPlatform.linux:
      case TargetPlatform.windows:
        return _appleMinimumTouchTarget;
    }
  }

  /// Which renderer to use when the button is not inside a [GlassGroup].
  final GlassRenderMode renderMode;

  /// Accessibility label, when [child] has no text of its own.
  final String? semanticLabel;

  bool get _isEnabled => onPressed != null;

  static void _ignoreTap() {}

  bool get _isCircle => shape.kind == GlassShapeKind.circle;

  EdgeInsetsGeometry get _resolvedPadding {
    final EdgeInsetsGeometry? customPadding = padding;
    if (customPadding != null) return customPadding;
    if (_isCircle) return _iconContentPadding;
    return _capsuleContentPadding;
  }

  @override
  Widget build(final BuildContext context) {
    Widget content = DefaultTextStyle.merge(
      style: const TextStyle(
        fontSize: _labelFontSize,
        fontWeight: _labelFontWeight,
      ),
      child: IconTheme.merge(
        data: const IconThemeData(size: _iconSize),
        child: Padding(
          padding: _resolvedPadding,
          child: Center(widthFactor: 1, heightFactor: 1, child: child),
        ),
      ),
    );
    if (!_isEnabled) {
      // A disabled button still occupies its spot: it takes the tap and
      // does nothing, so the tap doesn't land on whatever is behind it.
      content = GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: _ignoreTap,
        child: content,
      );
    }
    content = ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: _resolvedMinimumSize,
        minHeight: _resolvedMinimumSize,
      ),
      child: content,
    );
    if (_isCircle) content = _SquareAroundChild(child: content);

    // The button's own text becomes its accessible label: one node, read
    // as "Continue, button", not a button plus a separate text.
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: _isEnabled,
        label: semanticLabel,
        onTap: onPressed,
        child: _ButtonFocus(
          shape: shape,
          onPressed: onPressed,
          child: GlassElement(
            shape: shape,
            style: style,
            look: look,
            tint: tint,
            interactive: interactive && _isEnabled,
            renderMode: renderMode,
            onTap: onPressed,
            enabled: _isEnabled,
            adaptiveLegibility: adaptiveLegibility,
            foregroundColor: foregroundColor,
            unmanagedForeground: _unmanagedForeground,
            child: content,
          ),
        ),
      ),
    );
  }
}

class _ButtonFocus extends StatelessWidget {
  const _ButtonFocus({
    required this.shape,
    required this.onPressed,
    required this.child,
  });
  final GlassShape shape;
  final VoidCallback? onPressed;
  final Widget child;

  KeyEventResult _key(final FocusNode node, final KeyEvent event) {
    if (!node.hasPrimaryFocus || onPressed == null) {
      return KeyEventResult.ignored;
    }
    final LogicalKeyboardKey key = event.logicalKey;
    if (key != LogicalKeyboardKey.enter &&
        key != LogicalKeyboardKey.numpadEnter &&
        key != LogicalKeyboardKey.space) {
      return KeyEventResult.ignored;
    }
    // Consume repeats too, so the surrounding app cannot activate twice.
    if (event is KeyDownEvent) {
      Actions.invoke(node.context!, const ActivateIntent());
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(final BuildContext context) {
    return Actions(
      actions: <Type, Action<Intent>>{
        ActivateIntent: CallbackAction<ActivateIntent>(
          onInvoke: (final intent) {
            onPressed?.call();
            return null;
          },
        ),
      },
      child: Focus(
        canRequestFocus: onPressed != null,
        skipTraversal: onPressed == null,
        descendantsAreFocusable: false,
        onKeyEvent: _key,
        child: Builder(
          builder: (final context) {
            final bool focused = Focus.of(context).hasPrimaryFocus;
            return CustomPaint(
              foregroundPainter: focused ? _FocusOutline(shape) : null,
              child: child,
            );
          },
        ),
      ),
    );
  }
}

// The two strokes remain distinguishable over light and dark material.
// A foreground painter leaves both UIKit and Flutter hit testing intact.
class _FocusOutline extends CustomPainter {
  const _FocusOutline(this.shape);
  final GlassShape shape;
  @override
  void paint(final Canvas canvas, final Size size) {
    const double inset = 2;
    const double width = 3;
    final RRect ring = shape
        .toRoundedRectangle(Offset.zero & size)
        .deflate(inset);
    final Paint paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = width
      ..color = opaqueWhite;
    canvas.drawRRect(ring, paint);
    canvas.drawRRect(
      ring,
      paint
        ..strokeWidth = 1
        ..color = opaqueBlack,
    );
  }

  @override
  bool shouldRepaint(final _FocusOutline oldDelegate) =>
      shape != oldDelegate.shape;
}

/// Sizes itself to a square whose side is the child's longer side, with the
/// child centered, so a circle fits the content.
class _SquareAroundChild extends SingleChildRenderObjectWidget {
  const _SquareAroundChild({required super.child});

  @override
  RenderObject createRenderObject(final BuildContext context) =>
      _RenderSquareAroundChild();
}

class _RenderSquareAroundChild extends RenderShiftedBox {
  _RenderSquareAroundChild() : super(null);

  @override
  Size computeDryLayout(final BoxConstraints constraints) {
    final RenderBox? content = child;
    if (content == null) return constraints.smallest;
    final Size contentSize = content.getDryLayout(constraints.loosen());
    final double side = contentSize.longestSide;
    return constraints.constrain(Size.square(side));
  }

  @override
  void performLayout() {
    final RenderBox? content = child;
    if (content == null) {
      size = constraints.smallest;
      return;
    }
    content.layout(constraints.loosen(), parentUsesSize: true);
    size = constraints.constrain(Size.square(content.size.longestSide));
    final BoxParentData parentData = content.parentData! as BoxParentData;
    parentData.offset = Alignment.center.alongOffset(
      size - content.size as Offset,
    );
  }
}
