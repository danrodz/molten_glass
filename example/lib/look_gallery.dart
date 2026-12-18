import 'package:flutter/widgets.dart';
import 'package:molten_glass/molten_glass.dart';
import 'backdrop.dart';

/// The labels on the sample sheet and the web controls.
const looks = <String, GlassLook>{
  'Regular': GlassLook.regular,
  'Clear': GlassLook.clear,
  'Classic Clear': GlassLook.classicClear,
  'Frost': GlassLook.frost,
  'Smoke': GlassLook.smoke,
  'Vivid': GlassLook.vivid,
  'Thick Lens': GlassLook.thickLens,
};

/// A map or an even sky behind the same control.
class LookPreview extends StatelessWidget {
  /// Uses Flutter for direct comparisons on every device.
  const LookPreview({
    required this.look,
    required this.map,
    this.tint,
    this.wide = false,
    super.key,
  });

  /// Selected optical values.
  final GlassLook look;

  /// Whether to show the streets.
  final bool map;

  /// Optional color applied to the control.
  final Color? tint;

  /// Center the full editor window over the route.
  final bool wide;
  @override
  Widget build(final BuildContext context) {
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    return ClipRect(
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (map)
            Positioned(
              left: wide ? -52 : -205,
              top: wide ? -320 : -370,
              child: CustomPaint(
                size: const Size(390, 1688),
                painter: Coast(dark),
              ),
            )
          else
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: dark
                        ? const [Color(0xff182039), Color(0xff574063)]
                        : const [Color(0xff8ecbfe), Color(0xffffead1)],
                  ),
                ),
              ),
            ),
          GlassButton(
            look: look,
            tint: tint,
            renderMode: GlassRenderMode.flutter,
            onPressed: () {},
            child: const Text('Save route', style: TextStyle(fontSize: 16)),
          ),
        ],
      ),
    );
  }
}

/// Two backgrounds per material, in the current system appearance.
class LookGallery extends StatelessWidget {
  /// Show every preset.
  const LookGallery({super.key});
  @override
  Widget build(final BuildContext context) {
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    return ColoredBox(
      color: Color(dark ? 0xff161b24 : 0xfffafafa),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 14),
          child: Column(
            children: [
              for (final entry in looks.entries) ...[
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (final map in [true, false])
                      Flexible(
                        child: SizedBox(
                          width: 178,
                          height: 79,
                          child: LookPreview(look: entry.value, map: map),
                        ),
                      ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(
                    entry.key,
                    style: TextStyle(
                      fontSize: 15,
                      color: Color(dark ? 0xffeeeeee : 0xff111111),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
