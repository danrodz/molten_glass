import 'package:flutter/widgets.dart';
import 'package:molten_glass/molten_glass.dart';

import 'demo_style.dart';
import 'demo_tab_bar.dart';
import 'legibility_switch.dart';

const double _sunDiameter = 180;
const Color _sunColor = Color(0x66FFF4D6);

// The sun sits partly off the right edge, behind the buttons' row.
const double _sunTop = 120;
const double _sunRight = -40;

/// The calm-background screen: a soft sky, the counterpart of the busy demo,
/// to check that glass tuned for loud backgrounds doesn't look washed out
/// over a quiet one.
class CalmScreen extends StatelessWidget {
  /// Creates the calm screen.
  const CalmScreen({required this.renderMode, super.key});

  /// The renderer every glass element on this screen uses.
  final GlassRenderMode renderMode;

  @override
  Widget build(final BuildContext context) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: DemoGradients.sky,
        ),
      ),
      child: Stack(
        children: <Widget>[
          const Positioned(
            top: _sunTop,
            right: _sunRight,
            child: SizedBox.square(
              dimension: _sunDiameter,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: _sunColor,
                  shape: BoxShape.circle,
                ),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: DemoMetrics.calmScreenPadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: DemoMetrics.calmSectionSpacing,
                children: <Widget>[
                  _buildButtons(),
                  GlassSurface(
                    adaptiveLegibility: exampleLegibility,
                    renderMode: renderMode,
                    padding: DemoMetrics.surfacePadding,
                    child: const Text(
                      'The same glass over a quiet sky: frosted, light, and '
                      'the label still easy to read.',
                    ),
                  ),
                  const Spacer(),
                  DemoTabBar(renderMode: renderMode),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildButtons() {
    return Wrap(
      spacing: DemoMetrics.rowSpacing,
      runSpacing: DemoMetrics.rowSpacing,
      children: <Widget>[
        GlassButton(
          adaptiveLegibility: exampleLegibility,
          renderMode: renderMode,
          onPressed: () {},
          child: const Text('Regular'),
        ),
        GlassButton(
          adaptiveLegibility: exampleLegibility,
          renderMode: renderMode,
          style: GlassStyle.clear,
          onPressed: () {},
          child: const Text('Clear'),
        ),
        GlassButton(
          adaptiveLegibility: exampleLegibility,
          renderMode: renderMode,
          onPressed: null,
          child: const Text('Disabled'),
        ),
      ],
    );
  }
}
