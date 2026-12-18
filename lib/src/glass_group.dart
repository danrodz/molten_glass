import 'package:flutter/widgets.dart';

import 'glass_layer.dart';
import 'glass_look.dart';
import 'glass_style.dart';

/// The default distance at which grouped glass starts to merge.
const double defaultGlassGroupSpacing = 16;

/// The default layout gap between the elements of a [GlassGroup].
const double defaultGlassGroupGap = 8;

/// Renders several glass elements as one container, so they share light and
/// flow into each other when they get close, like `UIGlassContainerEffect`.
///
/// [spacing] is Apple's merging parameter. The Flutter renderer joins
/// adjacent pieces at up to half that distance and joins intersecting glass.
/// The layout gap between [children] is [gap]. The default layout is a
/// single [Flex] row (or column), which can overflow like any `Row` when the
/// text gets large; to let a row of glass wrap onto more lines, use
/// [GlassGroup.custom] with a [Wrap] (merging works the same).
///
/// Every [GlassSurface] and [GlassButton] below the group, at any depth,
/// joins it. Use [GlassGroup.custom] to lay them out yourself.
class GlassGroup extends StatelessWidget {
  /// Lays [children] out in a row (or a column) and renders their glass as
  /// one container.
  const GlassGroup({
    required List<Widget> this.children,
    this.spacing = defaultGlassGroupSpacing,
    this.direction = Axis.horizontal,
    this.gap = defaultGlassGroupGap,
    this.mainAxisAlignment = MainAxisAlignment.start,
    this.crossAxisAlignment = CrossAxisAlignment.center,
    this.renderMode = GlassRenderMode.automatic,
    this.look,
    super.key,
  }) : child = null;

  /// Renders every glass element inside [child] as one container, wherever
  /// [child] places them.
  const GlassGroup.custom({
    required Widget this.child,
    this.spacing = defaultGlassGroupSpacing,
    this.renderMode = GlassRenderMode.automatic,
    this.look,
    super.key,
  }) : children = null,
       direction = Axis.horizontal,
       gap = 0,
       mainAxisAlignment = MainAxisAlignment.start,
       crossAxisAlignment = CrossAxisAlignment.center;

  /// The glass elements, for the default row or column layout.
  final List<Widget>? children;

  /// The content, for [GlassGroup.custom].
  final Widget? child;

  /// Distance at which elements start to merge
  /// (`UIGlassContainerEffect.spacing`). The Flutter renderer joins aligned
  /// neighbors within half of it.
  final double spacing;

  /// Row or column, for the default layout.
  final Axis direction;

  /// Layout gap between [children].
  final double gap;

  /// Main-axis alignment of [children].
  final MainAxisAlignment mainAxisAlignment;

  /// Cross-axis alignment of [children].
  final CrossAxisAlignment crossAxisAlignment;

  /// Which renderer to use for every element in the group.
  final GlassRenderMode renderMode;

  /// A default for this group. An individual piece can override it.
  final GlassLook? look;

  @override
  Widget build(final BuildContext context) {
    final layer = GlassLayer(
      containerSpacing: spacing,
      renderMode: renderMode,
      child: child ?? _buildFlex(children!),
    );
    if (look == null) return layer;
    return GlassLook.scope(look: look!, child: layer);
  }

  Widget _buildFlex(final List<Widget> items) {
    return Flex(
      direction: direction,
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: mainAxisAlignment,
      crossAxisAlignment: crossAxisAlignment,
      spacing: gap,
      children: items,
    );
  }
}
