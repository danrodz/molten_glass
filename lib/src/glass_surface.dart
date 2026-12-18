import 'package:flutter/widgets.dart';

import 'glass_element.dart';
import 'glass_shape.dart';
import 'glass_look.dart';
import 'glass_style.dart';

/// The corner radius of a [GlassSurface] when no shape is given.
const double defaultGlassSurfaceCornerRadius = 24;

/// A piece of Liquid Glass with [child] drawn on top.
///
/// On iOS 26 and later this is Apple's `UIGlassEffect` in a
/// `UIVisualEffectView`; elsewhere it is a Flutter renderer driven by the
/// same parameters.
///
/// The glass takes the size of [child] (plus [padding]). Inside a
/// [GlassGroup] it joins the group's container and can merge with its
/// neighbors; on its own it renders independently.
///
/// An [interactive] surface owns the touches on it (the glass reacts to the
/// finger), so [child] does not receive pointer events. Put interactive
/// Flutter widgets inside a non-interactive surface, or use [GlassButton].
class GlassSurface extends StatelessWidget {
  /// Creates a glass surface.
  const GlassSurface({
    required this.child,
    this.shape = const GlassShape.roundedRectangle(
      cornerRadius: defaultGlassSurfaceCornerRadius,
    ),
    this.style = GlassStyle.regular,
    this.look,
    this.tint,
    this.interactive = false,
    this.padding = EdgeInsets.zero,
    this.renderMode = GlassRenderMode.automatic,
    this.foregroundColor,
    this.adaptiveLegibility = true,
    super.key,
  });

  /// Content drawn on top of the glass.
  final Widget child;

  /// The glass outline: capsule, circle or rounded rectangle.
  final GlassShape shape;

  /// Regular (blurred, legible) or clear (see-through) glass. A [look], or
  /// one set around it with [GlassLook.scope], decides the material
  /// instead, its style included.
  final GlassStyle style;

  /// Overrides the nearest group or app look, including its base style.
  final GlassLook? look;

  /// Colors the glass, like `UIGlassEffect.tintColor`. The color's opacity
  /// sets how strongly it tints.
  final Color? tint;

  /// Whether the glass reacts to touch, like `UIGlassEffect.isInteractive`.
  final bool interactive;

  /// Space between the glass edge and [child].
  final EdgeInsetsGeometry padding;

  /// Which renderer to use when this surface is not inside a [GlassGroup]
  /// (inside one, the group's mode applies).
  final GlassRenderMode renderMode;

  /// Color for text and icons in [child]. By default the legibility layer
  /// picks light or dark from what is behind the surface. Colors set
  /// directly on a `Text` style always win.
  final Color? foregroundColor;

  /// Whether the label color and a dim or lift of the glass under it adapt
  /// to what is actually behind, aiming for WCAG AA contrast. On by
  /// default; off leaves the inherited text color and the glass as is.
  final bool adaptiveLegibility;

  @override
  Widget build(final BuildContext context) {
    return GlassElement(
      shape: shape,
      style: style,
      look: look,
      tint: tint,
      interactive: interactive,
      renderMode: renderMode,
      adaptiveLegibility: adaptiveLegibility,
      foregroundColor: foregroundColor,
      child: Padding(padding: padding, child: child),
    );
  }
}
