import 'package:flutter/widgets.dart';
import 'package:molten_glass/molten_glass.dart';

import 'demo_icons.dart';
import 'demo_style.dart';
import 'legibility_switch.dart';

const double _tabIconSize = 26;
const double _tabIconSpacing = 34;
const EdgeInsets _tabsPadding = EdgeInsets.symmetric(
  horizontal: 22,
  vertical: 14,
);
const EdgeInsets _searchPadding = EdgeInsets.all(15);

/// A tab bar in Apple's style: a capsule of tabs and a separate search
/// button, as one glass group.
class DemoTabBar extends StatelessWidget {
  /// Creates the tab bar.
  const DemoTabBar({required this.renderMode, super.key});

  /// The renderer the tab bar's glass uses.
  final GlassRenderMode renderMode;

  @override
  Widget build(final BuildContext context) {
    return GlassGroup(
      renderMode: renderMode,
      gap: DemoMetrics.rowSpacing,
      children: <Widget>[
        GlassSurface(
          adaptiveLegibility: exampleLegibility,
          shape: const GlassShape.capsule(),
          padding: _tabsPadding,
          // merge, not a plain IconTheme: a plain one replaces the whole
          // theme, so the glass's label color never reaches the icons and they
          // fall back to flat black.
          child: IconTheme.merge(
            data: const IconThemeData(size: _tabIconSize),
            child: const Row(
              spacing: _tabIconSpacing,
              children: <Widget>[
                Icon(DemoIcons.home, semanticLabel: 'Home'),
                Icon(DemoIcons.explore, semanticLabel: 'Explore'),
                Icon(DemoIcons.music, semanticLabel: 'Music'),
                Icon(DemoIcons.person, semanticLabel: 'Profile'),
              ],
            ),
          ),
        ),
        GlassButton(
          adaptiveLegibility: exampleLegibility,
          shape: const GlassShape.circle(),
          padding: _searchPadding,
          semanticLabel: 'Search',
          onPressed: () {},
          child: const Icon(DemoIcons.search, size: _tabIconSize),
        ),
      ],
    );
  }
}
