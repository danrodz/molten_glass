// Flutter 3.32 provides MaterialApp through this library.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' show MaterialApp;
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
import 'look_editor.dart';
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
  runExample(const GlassDemoScreen());
}

/// Starts the example on [home] after loading its launch environment.
void runExample(final Widget home) {
  runApp(MoltenGlassExampleApp(home: home));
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
  const MoltenGlassExampleApp({this.home = const GlassDemoScreen(), super.key});

  /// The initial page.
  final Widget home;

  @override
  Widget build(final BuildContext context) {
    return WidgetsApp(
      title: 'Molten Glass',
      color: DemoColors.background,
      debugShowCheckedModeBanner: false,
      textStyle: const TextStyle(
        color: DemoColors.white,
        fontSize: DemoFontSize.body,
      ),
      builder: (final BuildContext context, final Widget? child) => home,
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
  bool _saved = false;
  late bool _editor = _startScreen == 'looks';

  static GlassRenderMode _initialRenderMode() {
    if (LaunchEnvironment.value(LaunchVariable.renderMode) ==
        LaunchVariable.imitationRenderMode) {
      return GlassRenderMode.flutter;
    }
    return GlassRenderMode.automatic;
  }

  void _showChecks(final bool isShowing) {
    setState(() => _isShowingChecks = isShowing);
  }

  void _toggleMerge() => setState(() => _isGroupMerged = !_isGroupMerged);

  void _addFavorite() => setState(() => _saved = !_saved);

  void _selectRenderMode(final GlassRenderMode mode) {
    setState(() => _renderMode = mode);
  }

  @override
  Widget build(final BuildContext context) {
    if (_editor) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        home: LookEditor(onClose: () => setState(() => _editor = false)),
      );
    }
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
        onCustomize: () => setState(() => _editor = true),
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
                crossAxisAlignment: CrossAxisAlignment.center,
                children: <Widget>[
                  _buildTopBar(),
                  Expanded(
                    // Scrolls only when large text makes the rows taller
                    // than the screen. Its empty space lets touches through
                    // (deferToChild), so a drag between the glass scrolls
                    // the page behind it; the default (opaque) would take
                    // every touch over its whole area.
                    child: SingleChildScrollView(
                      reverse: MediaQuery.textScalerOf(context).scale(16) <= 16,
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
                isSelected: _renderMode == GlassRenderMode.flutter,
                onPressed: () => _selectRenderMode(GlassRenderMode.flutter),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDemoRows() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      spacing: DemoMetrics.rowSpacing,
      children: <Widget>[
        const Caption('Materials'),
        Wrap(
          alignment: WrapAlignment.center,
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
          alignment: WrapAlignment.center,
          spacing: DemoMetrics.rowSpacing,
          runSpacing: DemoMetrics.rowSpacing,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            GlassButton(
              adaptiveLegibility: exampleLegibility,
              tint: MediaQuery.platformBrightnessOf(context) == Brightness.dark
                  ? const Color(0xff174475)
                  : DemoColors.blue,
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
              child: Text(_saved ? 'Saved' : 'Save route'),
            ),
          ],
        ),
        const Caption('Merge nearby controls'),
        Wrap(
          alignment: WrapAlignment.center,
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
              builder:
                  (final BuildContext context, final double gap, Widget? _) {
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
        const Caption('Coastal trail'),
        GlassSurface(
          adaptiveLegibility: exampleLegibility,
          renderMode: _renderMode,
          padding: DemoMetrics.surfacePadding,
          child: const SizedBox(
            width: double.infinity,
            child: Text(
              'Scroll the map to follow the blue path.',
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

  Color? _segmentTint(final bool dark) {
    if (!dark) return isSelected ? DemoColors.selectedChipTint : null;
    return isSelected ? const Color(0xff174475) : const Color(0x9905162e);
  }

  @override
  Widget build(final BuildContext context) {
    final bool dark =
        MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    return GlassButton(
      adaptiveLegibility: exampleLegibility,
      tint: _segmentTint(dark),
      padding: DemoMetrics.chipPadding,
      onPressed: onPressed,
      child: Semantics(
        selected: isSelected,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: <Widget>[
            SizedBox.square(
              dimension: 20,
              child: isSelected
                  ? CustomPaint(
                      key: const ValueKey<String>('selection'),
                      painter: _Selection(dark),
                    )
                  : null,
            ),
            Text(label, style: const TextStyle(fontSize: DemoFontSize.chip)),
          ],
        ),
      ),
    );
  }
}

class _Selection extends CustomPainter {
  const _Selection(this.dark);
  final bool dark;
  static const Color _navy = Color(0xff12345d);
  @override
  void paint(final Canvas canvas, final Size size) {
    final center = size.center(Offset.zero);
    canvas.drawCircle(
      center,
      size.shortestSide / 2,
      Paint()..color = (dark ? DemoColors.white : _navy),
    );
    canvas.drawPath(
      Path()
        ..moveTo(5, 10)
        ..lineTo(9, 14)
        ..lineTo(15, 7),
      Paint()
        ..color = (dark ? _navy : DemoColors.white)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(final _Selection oldDelegate) => dark != oldDelegate.dark;
}
