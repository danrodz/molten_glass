// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:molten_glass/molten_glass.dart';

import 'look_gallery.dart';
import 'backdrop.dart';

String _color(final Color color) =>
    'Color(0x${color.toARGB32().toRadixString(16).padLeft(8, '0')})';

/// A complete button expression for the current settings.
String glassCode(final GlassLook look, final Color tint) {
  final s = look.shadow;
  return '''GlassButton(
  renderMode: GlassRenderMode.flutter,
  tint: const ${_color(tint)},
  look: const GlassLook(
    style: GlassStyle.${look.style.name},
    blur: ${look.blur},
    saturation: ${look.saturation},
    brightness: ${look.brightness},
    gain: ${look.gain},
    lift: ${look.lift},
    followHeight: ${look.followHeight},
    backdropRim: ${look.backdropRim},
    rimBrightness: ${look.rimBrightness},
    softBend: ${look.softBend},
    tintStrength: ${look.tintStrength},
    rimLight: ${look.rimLight},
    rimShade: ${look.rimShade},
    rimWidth: ${look.rimWidth},
    pressGlow: ${look.pressGlow},
    pressGrowth: ${look.pressGrowth},
    glowRadius: ${look.glowRadius},
    glowEdge: ${look.glowEdge},
    rimMiddle: ${look.rimMiddle},
    rimFade: ${look.rimFade},
    bend: ${look.bend},
    bendWidth: ${look.bendWidth},
    nightVeil: ${look.nightVeil},
    fill: ${_color(look.fill)},
    shadow: BoxShadow(
      color: ${_color(s.color)},
      blurRadius: ${s.blurRadius},
      offset: Offset(${s.offset.dx}, ${s.offset.dy}),
    ),
  ),
  onPressed: () {},
  child: const Text('Save route', style: TextStyle(fontSize: 16)),
)''';
}

/// Interactive settings with a pinned live example.
class LookEditor extends StatefulWidget {
  /// Opens the editor with the stock material.
  const LookEditor({this.onClose, super.key});

  /// Returns to the demo.
  final VoidCallback? onClose;
  @override
  State<LookEditor> createState() => _LookEditorState();
}

class _LookEditorState extends State<LookEditor> {
  GlassLook look = GlassLook.regular;
  Color tint = const Color(0x000a84ff);
  bool map = true;
  bool copied = false;
  void update(final GlassLook next) => setState(() {
    look = next;
    copied = false;
  });

  /// What an edit starts from. The look is kept as chosen, so a preset that
  /// turns at night (Frost) is copied as it is. Editing a setting the night
  /// veil replaces, while the veil shows, fixes what's on screen and turns
  /// the veil off, so the copy is that same look by day and at night.
  GlassLook editable(final Brightness brightness, {final bool veiled = false}) {
    if (!veiled || !look.nightVeil || brightness != Brightness.dark) {
      return look;
    }
    return look.forBrightness(brightness).copyWith(nightVeil: false);
  }

  Future<void> copy() async {
    final source = glassCode(look, tint);
    try {
      await Clipboard.setData(ClipboardData(text: source));
      if (mounted && source == glassCode(look, tint)) {
        setState(() => copied = true);
      }
    } on PlatformException {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (final context) => AlertDialog(
          title: const Text('Select and copy the code'),
          content: SingleChildScrollView(child: SelectableText(source)),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    }
  }

  Widget slider(
    final String title,
    final double value,
    final double min,
    final double max,
    final ValueChanged<double> change,
  ) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 16),
    child: Column(
      children: [
        Row(
          children: [
            Expanded(child: Text(title)),
            Text(
              value.toStringAsFixed(2),
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ],
        ),
        Slider(
          key: ValueKey(title),
          min: min,
          max: max,
          value: value.clamp(min, max),
          semanticFormatterCallback: (final n) =>
              '$title ${n.toStringAsFixed(2)}',
          onChanged: (final n) => change(double.parse(n.toStringAsFixed(2))),
        ),
      ],
    ),
  );

  Widget colors(
    final String title,
    final Color color,
    final ValueChanged<Color> change,
  ) => ExpansionTile(
    title: Text(title),
    trailing: Container(
      width: 26,
      height: 26,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.grey),
      ),
    ),
    children: [
      slider(
        '$title opacity',
        color.a,
        0,
        1,
        (final n) => change(color.withValues(alpha: n)),
      ),
      slider(
        '$title red',
        color.r,
        0,
        1,
        (final n) => change(color.withValues(red: n)),
      ),
      slider(
        '$title green',
        color.g,
        0,
        1,
        (final n) => change(color.withValues(green: n)),
      ),
      slider(
        '$title blue',
        color.b,
        0,
        1,
        (final n) => change(color.withValues(blue: n)),
      ),
    ],
  );

  Widget controls() {
    final s = look.shadow;
    final brightness = MediaQuery.platformBrightnessOf(context);
    final shown = look.forBrightness(brightness);
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: 12),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Wrap(
            spacing: 6,
            children: [
              for (final preset in looks.entries)
                ChoiceChip(
                  label: Text(preset.key),
                  selected: look == preset.value,
                  onSelected: (_) => update(preset.value),
                ),
            ],
          ),
        ),
        const Divider(),
        slider(
          'Blur',
          look.blur,
          0,
          24,
          (final n) => update(look.copyWith(blur: n)),
        ),
        slider(
          'Saturation',
          look.saturation,
          0,
          2,
          (final n) => update(look.copyWith(saturation: n)),
        ),
        slider(
          'Gain',
          shown.gain,
          0,
          2,
          (final n) =>
              update(editable(brightness, veiled: true).copyWith(gain: n)),
        ),
        slider(
          'Lift',
          look.lift,
          -1,
          1,
          (final n) => update(look.copyWith(lift: n)),
        ),
        slider(
          'Brightness',
          shown.brightness,
          -100,
          100,
          (final n) => update(
            editable(brightness, veiled: true).copyWith(brightness: n),
          ),
        ),
        slider(
          'Tint strength',
          look.tintStrength,
          0,
          1,
          (final n) => update(look.copyWith(tintStrength: n)),
        ),
        slider(
          'Light edge',
          look.rimLight,
          0,
          1,
          (final n) => update(look.copyWith(rimLight: n)),
        ),
        slider(
          'Shaded edge',
          look.rimShade,
          0,
          1,
          (final n) => update(look.copyWith(rimShade: n)),
        ),
        slider(
          'Rim width',
          look.rimWidth,
          0,
          6,
          (final n) => update(look.copyWith(rimWidth: n)),
        ),
        slider(
          'Press growth',
          look.pressGrowth,
          0,
          .25,
          (final n) => update(look.copyWith(pressGrowth: n)),
        ),
        slider(
          'Press glow',
          look.pressGlow,
          0,
          1,
          (final n) => update(look.copyWith(pressGlow: n)),
        ),
        slider(
          'Glow radius',
          look.glowRadius,
          0.1,
          2,
          (final n) => update(look.copyWith(glowRadius: n)),
        ),
        slider(
          'Glow edge',
          look.glowEdge,
          0,
          1,
          (final n) => update(look.copyWith(glowEdge: n)),
        ),
        slider(
          'Rim middle',
          look.rimMiddle,
          0,
          1,
          (final n) => update(look.copyWith(rimMiddle: n)),
        ),
        slider(
          'Rim fade',
          look.rimFade,
          0,
          0.5,
          (final n) => update(look.copyWith(rimFade: n)),
        ),
        SwitchListTile(
          title: const Text('Reflect the backdrop'),
          value: look.backdropRim,
          onChanged: (final value) => update(look.copyWith(backdropRim: value)),
        ),
        SwitchListTile(
          title: const Text('Follow control height'),
          value: look.followHeight,
          onChanged: (final value) =>
              update(look.copyWith(followHeight: value)),
        ),
        SwitchListTile(
          title: const Text('Soft interior bend'),
          value: look.softBend,
          onChanged: (final value) => update(look.copyWith(softBend: value)),
        ),
        slider(
          look.followHeight ? 'Bend limit' : 'Bend',
          look.bend,
          0,
          60,
          (final n) => update(look.copyWith(bend: n)),
        ),
        slider(
          'Bend width',
          look.bendWidth,
          0,
          24,
          (final n) => update(look.copyWith(bendWidth: n)),
        ),
        colors(
          'Fill',
          shown.fill,
          (final color) =>
              update(editable(brightness, veiled: true).copyWith(fill: color)),
        ),
        colors(
          'Tint',
          tint,
          (final color) => setState(() {
            tint = color;
            copied = false;
          }),
        ),
        colors(
          'Shadow',
          s.color,
          (final color) => update(
            look.copyWith(
              shadow: BoxShadow(
                color: color,
                blurRadius: s.blurRadius,
                offset: s.offset,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        slider(
          'Shadow blur',
          s.blurRadius,
          0,
          24,
          (final n) => update(
            look.copyWith(
              shadow: BoxShadow(
                color: s.color,
                blurRadius: n,
                offset: s.offset,
              ),
            ),
          ),
        ),
        slider(
          'Shadow X',
          s.offset.dx,
          -24,
          24,
          (final n) => update(
            look.copyWith(
              shadow: BoxShadow(
                color: s.color,
                blurRadius: s.blurRadius,
                offset: Offset(n, s.offset.dy),
              ),
            ),
          ),
        ),
        slider(
          'Shadow Y',
          s.offset.dy,
          -24,
          24,
          (final n) => update(
            look.copyWith(
              shadow: BoxShadow(
                color: s.color,
                blurRadius: s.blurRadius,
                offset: Offset(s.offset.dx, n),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: SelectableText(
            glassCode(look, tint),
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
      ],
    );
  }

  Widget sample() {
    final dark = MediaQuery.platformBrightnessOf(context) == Brightness.dark;
    Widget piece(
      final String text,
      final double height,
      final double width, {
      final bool circular = false,
    }) => ConstrainedBox(
      constraints: BoxConstraints(minHeight: height, minWidth: width),
      child: GlassButton(
        look: look,
        tint: tint.a == 0 ? null : tint,
        renderMode: GlassRenderMode.flutter,
        shape: circular
            ? const GlassShape.circle()
            : const GlassShape.capsule(),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        onPressed: () {},
        child: Text(text, style: TextStyle(fontSize: circular ? 26 : 16)),
      ),
    );
    return Stack(
      fit: StackFit.expand,
      children: [
        if (map)
          const ColorfulScrollingBackdrop(keepMapScale: true)
        else
          DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: dark
                    ? const [Color(0xff182039), Color(0xff574063)]
                    : const [Color(0xff8ecbfe), Color(0xffffead1)],
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 58),
          child: LayoutBuilder(
            builder: (final context, final box) {
              final compact = box.maxHeight < 310;
              final circle = piece('+', 60, 60, circular: true);
              final pill = piece('Save route', 48, 156);
              final bar = piece('Search', 60, box.maxWidth.clamp(0, 420));
              return Column(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  if (compact)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        circle,
                        Flexible(child: pill),
                      ],
                    )
                  else ...[
                    circle,
                    pill,
                  ],
                  bar,
                ],
              );
            },
          ),
        ),
        Align(
          alignment: Alignment.bottomCenter,
          child: Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: dark ? const Color(0xff1b2930) : const Color(0xfffafafa),
              shape: const StadiumBorder(),
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: true, label: Text('Map')),
                  ButtonSegment(value: false, label: Text('Sky')),
                ],
                selected: {map},
                onSelectionChanged: (final value) =>
                    setState(() => map = value.single),
              ),
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(final BuildContext context) => Theme(
    data: ThemeData(
      splashFactory: NoSplash.splashFactory,
      colorSchemeSeed: const Color(0xff006c72),
      brightness: MediaQuery.platformBrightnessOf(context),
    ),
    child: Scaffold(
      appBar: AppBar(
        title: const Text('Glass look'),
        leading: widget.onClose == null
            ? null
            : BackButton(onPressed: widget.onClose),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: copy,
              child: Text(copied ? 'Copied' : 'Copy code'),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints.expand(),
            child: LayoutBuilder(
              builder: (final context, final box) {
                if (box.maxWidth >= 740) {
                  return Row(
                    children: [
                      Expanded(child: sample()),
                      SizedBox(
                        width: box.maxWidth.clamp(740, 1160) * .41,
                        child: controls(),
                      ),
                    ],
                  );
                }
                return Column(
                  children: [
                    SizedBox(
                      height: (box.maxHeight * .41).clamp(196, 340),
                      child: sample(),
                    ),
                    Expanded(child: controls()),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    ),
  );
}
