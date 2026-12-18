## 0.0.2

- Builds on iOS with Flutter's default setup: the Swift Package Manager product is now named `molten-glass`, the name Flutter looks for.
- Compiles on Flutter 3.32, the oldest version the package supports.
- On iOS 26, glass comes in with the page behind it, so a dark screen no longer opens with light buttons now and then.
- Labels keep up with a page that moves. A button's label could stay unreadable for a moment when the page behind it went from dark to light, on both renderers.
- Labels are readable from the first frame, including text inside inline widgets.
- The Flutter renderer's blur is smooth on phones, with no visible squares.

- `GlassLook` customizes the glass of one button, a group or the whole app: blur, color, brightness, fill, tint, edge light, press, shadow and bend. It has seven presets: Regular, Clear, Classic Clear, Frost, Smoke, Vivid and Thick Lens. Use `GlassRenderMode.flutter` for the complete look on every device; around Apple's glass some settings are experimental.
- `GlassLook.nightVeil` gives a look Frost's gray at night, and `copyWith` keeps it.
- `GlassLook.regularOver` is an experimental Regular for small pieces over a page color you know.
- Enabled glass buttons take keyboard focus and activate with Enter or Space.
- `GlassRenderMode.flutter` and `GlassRenderPath.flutter` replace `.imitation`, which still compiles and is deprecated. Its name stays `'imitation'`, so a mode saved by name in 0.0.1 reads back with `values.byName`.

- The Flutter renderer uses one continuous blur and a thin rim, without the band that bent the edges of every piece.
- Clear on the Flutter renderer is brighter, with a curved edge that bends what is behind it as the page moves. `GlassLook.classicClear` keeps a flat edge and a light veil.
- On the Flutter renderer, pieces in a group join when the gap is within half the `spacing`. In 0.0.1 they joined across the whole of it.
- Overlapping pieces stack like colored glass: the last child is on top on both renderers, the color is deeper where two tinted pieces overlap, and the two share one outline. In 0.0.1 the Flutter renderer put the first child on top.
- A tint that is at least half opaque chooses its label color, light or dark, and keeps it in both appearances.
- A label's backing stays near the words when there is room around them, instead of covering the whole piece.
- With Increase Contrast, pieces that adapt their labels are solid and don't join on the Flutter renderer. With Reduce Transparency alone they join, and the frost covers the join.
- Debug builds report a label that can't reach its contrast target and settings that have no effect.

- The example runs on Android, shows glass over a scrolling coastal map, and has a look editor that copies the button's code.

## 0.0.1

- First version: `GlassSurface`, `GlassButton` and `GlassGroup`.
- iOS 26 and later render Apple's `UIGlassEffect` and `UIGlassContainerEffect` through a platform view.
- Every other platform (and older iOS) renders a Flutter imitation driven by the same parameters.
- Adaptive legibility targets WCAG AA contrast and 7:1 for enabled labels with Increase Contrast. Each element samples around its labels, chooses a soft dark or light label color, and dims or lifts the glass as needed. `adaptiveLegibility` turns it off per element. `foregroundColor` fixes the label color.
- Reduce Transparency (iOS) and Increase Contrast frost the glass, following the light or dark appearance.
- `GlassLegibilityTesting.sampleNow` for widget tests that check contrast.
- The README shows the same example with Apple's native glass and the Flutter imitation on iOS 26.5.
