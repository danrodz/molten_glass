import 'package:flutter/widgets.dart';
import 'package:molten_glass/molten_glass.dart';

import 'backdrop.dart';
import 'caption.dart';
import 'demo_style.dart';
import 'legibility_switch.dart';

const double _partlyScrolledOffset = 30;
const int _chipCount = 10;
const double _chipRowMinimumHeight = 56;
const EdgeInsets _mergedCapsulePadding = EdgeInsets.symmetric(
  horizontal: 20,
  vertical: 14,
);
const EdgeInsets _wrapperPadding = EdgeInsets.all(12);

// The plain glass covers this much of the button's right end; the button's
// label ends a little before it, so the cover only lies over glass.
const double _coverWidth = 110;
const double _labelClearanceFromCover = 10;
const EdgeInsets _coveredButtonPadding = EdgeInsets.fromLTRB(
  20,
  12,
  _coverWidth + _labelClearanceFromCover,
  12,
);

/// The tappable cases of the checks screen, each with its own tap counter.
enum _TapTarget { chips, wrapped, under, behind }

/// Edge cases worth seeing on a device: glass inside a scroll view, a merged
/// group mixing styles, glass inside an opaque wrapper, overlapping glass and
/// a disabled button over something tappable. Every tappable case counts its
/// taps so routing can be checked by eye.
class GlassChecksScreen extends StatefulWidget {
  /// Creates the checks screen.
  const GlassChecksScreen({
    required this.renderMode,
    required this.onBack,
    this.onCustomize,
    super.key,
  });

  /// The renderer every glass element on this screen uses.
  final GlassRenderMode renderMode;

  /// Leaves the screen.
  final VoidCallback onBack;

  /// Opens the material editor.
  final VoidCallback? onCustomize;

  @override
  State<GlassChecksScreen> createState() => _GlassChecksScreenState();
}

class _GlassChecksScreenState extends State<GlassChecksScreen> {
  final ScrollController _chipScrollController = ScrollController(
    initialScrollOffset: _partlyScrolledOffset,
  );
  final Map<_TapTarget, int> _tapCounts = <_TapTarget, int>{};

  @override
  void dispose() {
    _chipScrollController.dispose();
    super.dispose();
  }

  void _count(final _TapTarget target) {
    setState(() => _tapCounts[target] = (_tapCounts[target] ?? 0) + 1);
  }

  String _countLabel(final _TapTarget target) {
    return '${target.name}: ${_tapCounts[target] ?? 0}';
  }

  @override
  Widget build(final BuildContext context) {
    final GlassRenderMode mode = widget.renderMode;
    return Stack(
      children: <Widget>[
        const Positioned.fill(child: ColorfulScrollingBackdrop()),
        SafeArea(
          child: SingleChildScrollView(
            padding: DemoMetrics.screenPadding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: DemoMetrics.sectionSpacing,
              children: <Widget>[
                GlassButton(
                  adaptiveLegibility: exampleLegibility,
                  renderMode: mode,
                  onPressed: widget.onBack,
                  child: const Text('Back'),
                ),
                if (_wrapChips)
                  const Caption('Chips')
                else
                  const Caption('Chips in a scroll view (first one cut off)'),
                _buildChipRow(mode),
                Caption(_countLabel(_TapTarget.chips), bold: false),
                const Caption('Regular and clear, merged'),
                _buildMergedStyles(mode),
                const Caption('Button inside an opaque wrapper'),
                _buildWrappedButton(mode),
                const Caption('Plain glass overlapping a button'),
                _buildCoveredButton(mode),
                const Caption('Disabled button over a tappable area'),
                _buildDisabledOverTappable(mode),
                if (widget.onCustomize != null)
                  GlassButton(
                    renderMode: mode,
                    onPressed: widget.onCustomize,
                    child: const Text('Customize glass'),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  bool get _wrapChips => MediaQuery.textScalerOf(context).scale(16) > 16;

  Widget _buildChipRow(final GlassRenderMode mode) {
    final chips = <Widget>[
      for (int index = 0; index < _chipCount; index++)
        GlassButton(
          adaptiveLegibility: exampleLegibility,
          onPressed: () => _count(_TapTarget.chips),
          child: Text('Chip $index'),
        ),
    ];
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: _chipRowMinimumHeight),
      child: GlassGroup.custom(
        renderMode: mode,
        child: _wrapChips
            ? Wrap(
                spacing: DemoMetrics.itemSpacing,
                runSpacing: DemoMetrics.itemSpacing,
                children: chips,
              )
            : SingleChildScrollView(
                controller: _chipScrollController,
                scrollDirection: Axis.horizontal,
                child: Row(spacing: DemoMetrics.itemSpacing, children: chips),
              ),
      ),
    );
  }

  Widget _buildMergedStyles(final GlassRenderMode mode) {
    return GlassGroup.custom(
      renderMode: mode,
      child: const Wrap(
        children: <Widget>[
          GlassSurface(
            adaptiveLegibility: exampleLegibility,
            shape: GlassShape.capsule(),
            padding: _mergedCapsulePadding,
            child: Text('Regular'),
          ),
          GlassSurface(
            adaptiveLegibility: exampleLegibility,
            shape: GlassShape.capsule(),
            style: GlassStyle.clear,
            padding: _mergedCapsulePadding,
            child: Text('Clear'),
          ),
        ],
      ),
    );
  }

  Widget _buildWrappedButton(final GlassRenderMode mode) {
    return GlassGroup.custom(
      renderMode: mode,
      child: Container(
        color: DemoColors.wrapperShade,
        padding: _wrapperPadding,
        child: GlassButton(
          adaptiveLegibility: exampleLegibility,
          onPressed: () => _count(_TapTarget.wrapped),
          child: Text(_countLabel(_TapTarget.wrapped)),
        ),
      ),
    );
  }

  Widget _buildCoveredButton(final GlassRenderMode mode) {
    return GlassGroup.custom(
      renderMode: mode,
      // The button sizes the stack (it grows with the text); the plain glass
      // covers its right end.
      child: Stack(
        children: <Widget>[
          GlassButton(
            adaptiveLegibility: exampleLegibility,
            padding: _coveredButtonPadding,
            onPressed: () => _count(_TapTarget.under),
            child: Text(_countLabel(_TapTarget.under)),
          ),
          const Positioned(
            right: 0,
            top: 0,
            bottom: 0,
            width: _coverWidth,
            child: GlassSurface(
              adaptiveLegibility: exampleLegibility,
              shape: GlassShape.capsule(),
              style: GlassStyle.clear,
              child: SizedBox.expand(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDisabledOverTappable(final GlassRenderMode mode) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _count(_TapTarget.behind),
      child: Container(
        color: DemoColors.wrapperShade,
        padding: _wrapperPadding,
        child: Wrap(
          spacing: DemoMetrics.sectionSpacing,
          runSpacing: DemoMetrics.itemSpacing,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: <Widget>[
            GlassButton(
              adaptiveLegibility: exampleLegibility,
              renderMode: mode,
              onPressed: null,
              child: const Text('Disabled'),
            ),
            Caption(_countLabel(_TapTarget.behind), bold: false),
          ],
        ),
      ),
    );
  }
}
