import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:molten_glass/molten_glass.dart';

import 'accessibility_dump.dart';
import 'backdrop.dart';
import 'build_defines.dart';
import 'calm_screen.dart';
import 'caption.dart';
import 'checks_screen.dart';
import 'demo_icons.dart';
import 'demo_style.dart';
import 'demo_tab_bar.dart';
import 'launch_environment.dart';
import 'legibility_switch.dart';
import 'refraction_probe_screen.dart';

/// Turns Flutter's semantics tree on from the start, for accessibility
/// tools: the iOS UI tests set [LaunchVariable.uiTest]; web audits build
/// with [BuildDefine.enableSemantics] set to `true`.
const bool _semanticsRequestedAtBuild = bool.fromEnvironment(
  BuildDefine.enableSemantics,
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await LaunchEnvironment.load();
  runApp(const MoltenGlassExampleApp());
  AccessibilityDumper.startIfEnabled();
  final bool requestedByUiTest =
      LaunchEnvironment.value(LaunchVariable.uiTest) == LaunchVariable.uiTestOn;
  if (_semanticsRequestedAtBuild || requestedByUiTest) {
    SemanticsBinding.instance.ensureSemantics();
  }
}

const double _separatedGroupGap = 22;
const double _touchingGroupGap = 2;
const double _demoGroupMergeSpacing = 20;
const Duration _mergeAnimationDuration = Duration(milliseconds: 650);
const EdgeInsets _demoRowsPadding = EdgeInsets.only(top: 12, bottom: 20);

/// The example app.
class MoltenGlassExampleApp extends StatelessWidget {
  /// Creates the example app.
  const MoltenGlassExampleApp({super.key});

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      title: 'molten_glass',
      color: DemoColors.background,
      debugShowCheckedModeBanner: false,
      textStyle: const TextStyle(
        color: DemoColors.white,
        fontSize: DemoFontSize.body,
      ),
      builder: (BuildContext context, Widget? child) => const GlassDemoScreen(),
    );
  }
}

/// One screen with every kind of glass over a scrolling, colorful page.
class GlassDemoScreen extends StatefulWidget {
  /// Creates the demo screen.
  const GlassDemoScreen({super.key});

  @override
  State<GlassDemoScreen> createState() => _GlassDemoScreenState();
}

class _GlassDemoScreenState extends State<GlassDemoScreen> {
  // The starting state can be set from the launch environment
  // ([LaunchVariable]), so a script can capture any screen without taps.
  late final String? _startScreen = LaunchEnvironment.value(
    LaunchVariable.startScreen,
  );
  late bool _isShowingChecks = _startScreen == LaunchVariable.checksScreen;
  GlassRenderMode _renderMode = _initialRenderMode();
  bool _isGroupMerged =
      LaunchEnvironment.value(LaunchVariable.merged) ==
      LaunchVariable.trueValue;
  int _favoriteCount = 0;

  static GlassRenderMode _initialRenderMode() {
    if (LaunchEnvironment.value(LaunchVariable.renderMode) ==
        LaunchVariable.imitationRenderMode) {
      return GlassRenderMode.imitation;
    }
    return GlassRenderMode.automatic;
  }

  void _showChecks(bool isShowing) {
    setState(() => _isShowingChecks = isShowing);
  }

  void _toggleMerge() => setState(() => _isGroupMerged = !_isGroupMerged);

  void _addFavorite() => setState(() => _favoriteCount += 1);

  void _selectRenderMode(GlassRenderMode mode) {
    setState(() => _renderMode = mode);
  }

  @override
  Widget build(BuildContext context) {
    if (_startScreen == LaunchVariable.refractionProbeScreen) {
      return RefractionProbeScreen(renderMode: _renderMode);
    }
    if (_startScreen == LaunchVariable.calmScreen) {
      return CalmScreen(renderMode: _renderMode);
    }
    if (_isShowingChecks) {
      return GlassChecksScreen(
        renderMode: _renderMode,
        onBack: () => _showChecks(false),
      );
    }
    return Stack(
      children: <Widget>[
        const Positioned.fill(child: ColorfulScrollingBackdrop()),
        SafeArea(
          child: Padding(
            padding: DemoMetrics.screenPadding,
            child: KeyedSubtree(
              key: ValueKey<GlassRenderMode>(_renderMode),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _buildTopBar(),
                  Expanded(
                    // Scrolls only when large text makes the rows taller
                    // than the screen. Its empty space lets touches through
                    // (deferToChild), so a drag between the glass scrolls
                    // the page behind it; the default (opaque) would take
                    // every touch over its whole area.
                    child: SingleChildScrollView(
                      reverse: true,
                      hitTestBehavior: HitTestBehavior.deferToChild,
                      padding: _demoRowsPadding,
                      child: _buildDemoRows(),
                    ),
                  ),
                  DemoTabBar(renderMode: _renderMode),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTopBar() {
    return Column(
      spacing: DemoMetrics.itemSpacing,
      children: <Widget>[
        Row(
          children: <Widget>[
            GlassButton(
              adaptiveLegibility: exampleLegibility,
              shape: const GlassShape.circle(),
              renderMode: _renderMode,
              semanticLabel: 'Back',
              onPressed: () {},
              child: const Icon(DemoIcons.back),
            ),
            const Spacer(),
            GlassGroup(
              renderMode: _renderMode,
              gap: 0,
              children: <Widget>[
                GlassButton(
                  adaptiveLegibility: exampleLegibility,
                  shape: const GlassShape.circle(),
                  semanticLabel: 'Share',
                  onPressed: () {},
                  child: const Icon(DemoIcons.share),
                ),
                GlassButton(
                  adaptiveLegibility: exampleLegibility,
                  shape: const GlassShape.circle(),
                  semanticLabel: 'More',
                  onPressed: () => _showChecks(true),
                  child: const Icon(DemoIcons.more),
                ),
              ],
            ),
          ],
        ),
        // A Wrap, so at large text sizes the chips go onto two lines.
        GlassGroup.custom(
          renderMode: _renderMode,
          child: Wrap(
            alignment: WrapAlignment.center,
            children: <Widget>[
              _RenderModeChip(
                label: 'Auto',
                isSelected: _renderMode == GlassRenderMode.automatic,
                onPressed: () => _selectRenderMode(GlassRenderMode.automatic),
              ),
              _RenderModeChip(
                label: 'Imitation',
                isSelected: _renderMode == GlassRenderMode.imitation,
                onPressed: () => _selectRenderMode(GlassRenderMode.imitation),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDemoRows() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: DemoMetrics.rowSpacing,
      children: <Widget>[
        const Caption('Regular · Clear · Disabled'),
        Wrap(
          spacing: DemoMetrics.rowSpacing,
          runSpacing: DemoMetrics.rowSpacing,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            GlassButton(
              adaptiveLegibility: exampleLegibility,
              renderMode: _renderMode,
              onPressed: () {},
              child: const Text('Regular'),
            ),
            GlassButton(
              adaptiveLegibility: exampleLegibility,
              style: GlassStyle.clear,
              renderMode: _renderMode,
              onPressed: () {},
              child: const Text('Clear'),
            ),
            GlassButton(
              adaptiveLegibility: exampleLegibility,
              renderMode: _renderMode,
              onPressed: null,
              child: const Text('Disabled'),
            ),
          ],
        ),
        const Caption('Tinted'),
        Wrap(
          spacing: DemoMetrics.rowSpacing,
          runSpacing: DemoMetrics.rowSpacing,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            GlassButton(
              adaptiveLegibility: exampleLegibility,
              tint: DemoColors.blue,
              renderMode: _renderMode,
              onPressed: () {},
              child: const Text('Continue'),
            ),
            GlassButton(
              adaptiveLegibility: exampleLegibility,
              shape: const GlassShape.circle(),
              tint: DemoColors.pink,
              renderMode: _renderMode,
              semanticLabel: 'Favorite',
              onPressed: _addFavorite,
              child: const Icon(DemoIcons.favorite),
            ),
            GlassSurface(
              adaptiveLegibility: exampleLegibility,
              shape: const GlassShape.capsule(),
              style: GlassStyle.clear,
              renderMode: _renderMode,
              padding: DemoMetrics.capsulePadding,
              child: Text('$_favoriteCount likes'),
            ),
          ],
        ),
        const Caption('Group: glass that merges when close'),
        Wrap(
          spacing: DemoMetrics.sectionSpacing,
          runSpacing: DemoMetrics.sectionSpacing,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            TweenAnimationBuilder<double>(
              tween: Tween<double>(
                end: _isGroupMerged ? _touchingGroupGap : _separatedGroupGap,
              ),
              duration: _mergeAnimationDuration,
              curve: Curves.easeInOutCubic,
              builder: (BuildContext context, double gap, Widget? _) {
                return GlassGroup(
                  renderMode: _renderMode,
                  gap: gap,
                  spacing: _demoGroupMergeSpacing,
                  children: <Widget>[
                    for (final (IconData icon, String label)
                        in const <(IconData, String)>[
                          (DemoIcons.add, 'Add'),
                          (DemoIcons.bookmark, 'Bookmark'),
                          (DemoIcons.play, 'Play'),
                        ])
                      GlassButton(
                        adaptiveLegibility: exampleLegibility,
                        shape: const GlassShape.circle(),
                        semanticLabel: label,
                        onPressed: () {},
                        child: Icon(icon),
                      ),
                  ],
                );
              },
            ),
            GlassButton(
              adaptiveLegibility: exampleLegibility,
              style: GlassStyle.clear,
              renderMode: _renderMode,
              onPressed: _toggleMerge,
              child: Text(_isGroupMerged ? 'Separate' : 'Merge'),
            ),
          ],
        ),
        const Caption('Surface'),
        GlassSurface(
          adaptiveLegibility: exampleLegibility,
          renderMode: _renderMode,
          padding: DemoMetrics.surfacePadding,
          child: const SizedBox(
            width: double.infinity,
            child: Text(
              'A rounded-rectangle surface. Its child stays interactive; the '
              'glass takes the size of the content.',
              style: TextStyle(
                fontSize: DemoFontSize.body,
                height: demoBodyLineHeight,
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _RenderModeChip extends StatelessWidget {
  const _RenderModeChip({
    required this.label,
    required this.isSelected,
    required this.onPressed,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onPressed;

  Color? get _tint {
    if (!isSelected) return null;
    return DemoColors.selectedChipTint;
  }

  @override
  Widget build(BuildContext context) {
    return GlassButton(
      adaptiveLegibility: exampleLegibility,
      style: GlassStyle.clear,
      tint: _tint,
      padding: DemoMetrics.chipPadding,
      onPressed: onPressed,
      child: Text(label, style: const TextStyle(fontSize: DemoFontSize.chip)),
    );
  }
}
