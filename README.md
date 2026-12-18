# molten_glass

Liquid Glass for Flutter, with Apple's own controls.

- **On iOS 26 and later** the package hosts Apple's own glass: a
  `UIVisualEffectView` with `UIGlassEffect` (and `UIGlassContainerEffect` for
  groups) in a platform view behind your Flutter content, configured with the
  parameters below.
- **Everywhere else** (Android, older iOS, web, desktop) a Flutter imitation
  draws the same element from the same parameters: blurred and brightened
  backdrop, an edge band that bends the content behind it inward, tint,
  specular rim, press feedback and liquid merging.

One API for both, so you write the button once.

> **Status: early, unreleased.** The native path has been built with Xcode
> 26.5 and run on the iOS 26.5 simulator (not yet on a physical device): the
> glass refracts the Flutter content behind it, merges in groups and reacts
> to touch. The imitation has been run on the iOS 26.5 simulator (Impeller)
> and on Flutter web (CanvasKit). Android, iOS below 26 and desktop have not
> been run.

## Preview the two renderers

| Apple's glass on iOS 26+ | Flutter imitation on web, Android and older iOS | Apple's glass on a calm background |
|---|---|---|
| ![Apple's glass hosted under Flutter content on a busy page](doc/screenshots/native_demo.png) | ![The Flutter imitation of the same screen](doc/screenshots/imitation_demo.png) | ![The same controls over a quiet sky](doc/screenshots/native_calm.png) |

Both paths are shown in the example app on the iOS 26.5 simulator. The
middle column uses the example's **Imitation** switch to show the Flutter
renderer used on web, Android and older iOS.

## Usage

```dart
import 'package:molten_glass/molten_glass.dart';

// `Icons` comes from your icon set: on Flutter 3.50 and later, from the
// material_ui package (the package itself depends on neither material nor
// cupertino). Any IconData works.

GlassButton(
  onPressed: () {},
  child: const Text('Continue'),
);

GlassButton(
  shape: const GlassShape.circle(),
  tint: const Color(0xFFFF2D55),
  onPressed: () {},
  child: const Icon(Icons.favorite),
);

GlassSurface(
  style: GlassStyle.clear,
  padding: const EdgeInsets.all(16),
  child: const Text('Anything on glass'),
);

// Elements in a group share one glass container and flow into each other
// when they are closer than `spacing`.
GlassGroup(
  spacing: 20,
  gap: 4,
  children: [
    GlassButton(shape: const GlassShape.circle(), onPressed: () {}, child: const Icon(Icons.add)),
    GlassButton(shape: const GlassShape.circle(), onPressed: () {}, child: const Icon(Icons.share)),
  ],
);
```

## Parameters

The glass parameters map to what UIKit exposes, and do the visible
equivalent on the imitation; `adaptiveLegibility` and `foregroundColor` are
this package's own, and work the same on both.

| Parameter | Widgets | iOS 26+ (native) | Imitation |
|---|---|---|---|
| `style`: `regular` / `clear` | Surface, Button | `UIGlassEffect(style:)` | Strong blur and brightening / light blur, mostly see-through |
| `tint` | Surface, Button | `UIGlassEffect.tintColor` | Colored glass; the color's opacity sets the strength |
| `interactive` | Surface, Button | `UIGlassEffect.isInteractive` | Grows and brightens under the finger, springs back |
| `shape`: capsule, circle, rounded rectangle | Surface, Button | `cornerConfiguration` (`.capsule()`, `.corners(radius: .fixed(r))`) | Same outline |
| `spacing` | Group | `UIGlassContainerEffect.spacing` | Elements closer than `spacing` grow a liquid bridge and become one piece |
| `onPressed` | Button | Taps reported by the native view | Taps via Flutter gestures |
| `adaptiveLegibility` (default `true`) | Surface, Button | Adapts label contrast to the sampled backdrop (see Accessibility) | Same |
| `foregroundColor` | Surface, Button | Fixes the label color while the layer still adapts the glass beneath it | Same |
| `renderMode`: `automatic` / `native` / `imitation` | all | Choose the renderer; `imitation` forces the Flutter version even on iOS 26 | |

Layout-only parameters: `padding` (Surface, Button), `minimumSize`,
`semanticLabel` (Button), and `direction`, `gap`, alignment (Group). `GlassGroup.custom(child: ...)` lets you place the glass elements
yourself; every `GlassSurface` and `GlassButton` below a group joins it.

## How the native path is built

Each glass layer (a lone surface or button, or a whole `GlassGroup`) hosts one
`UiKitView` behind its Flutter child. The layer measures where each glass
element sits and sends the frames, shapes and parameters to the native view,
which keeps one `UIVisualEffectView` per element (nested in a
`UIGlassContainerEffect` view for groups, which is how UIKit merges glass).
Only changes are sent. The Flutter content of each element is drawn on top of
the platform view.

The glass picks up what Flutter renders behind the platform view (observed on
the iOS 26.5 simulator: text and stripes behind a surface show through it
blurred and bent at the edges), since a platform view is composited as a real
UIKit view between Flutter's layers. Apple's interactive glass grows about 14%
under the finger; the Flutter content on it scales by the same amount.

Touches on tappable glass are routed to the native view, so that UIKit's
interactive glass gets real touches; the view reports presses and taps back
to Flutter. Touches between glass elements are left to whatever is behind.

## Things to know

- **Each standalone glass element is one platform view.** Put rows of buttons
  in a `GlassGroup`: the group uses a single platform view for all of them (and
  that is also what lets them merge).
- **An interactive glass element owns its touches.** On a `GlassButton` that
  is the point. On a `GlassSurface` with `interactive: true` the child doesn't
  receive pointer events; put interactive widgets inside a non-interactive
  surface.
- **A drag that starts on native glass belongs to the glass.** Glass buttons
  inside a scroll view won't start a scroll on iOS 26.
- **Don't put your own tappable widget over tappable glass of the same
  group.** On iOS 26 the native view claims every touch inside a tappable
  outline, so a widget drawn over it (inside the group's child, but not inside
  the glass element) gets no taps there, while the imitation still delivers
  them. Put the widget inside a non-interactive element, or outside the glass.
- **Apps built with an Xcode older than 26** can't compile `UIGlassEffect`; the
  native view falls back to a system material blur. Use
  `MoltenGlassSupport.isGlassEffectCompiledIn()` to check at runtime.
- **Glass follows its element at any depth**, including inside scroll views,
  `ListView` items and `RepaintBoundary`s below a group. While any element of
  a layer sits behind a repaint boundary, that layer repaints its glass on
  every frame the app draws anyway (it never requests frames itself).
- **An element partly scrolled out of view shows only its visible part.** On
  iOS 26 such an element is moved into its own clipping view, so it doesn't
  merge with its neighbors while it is cut off; the imitation draws no merge
  bridge to it either.
- **A group mixing regular and clear glass** keeps each element's own style
  for the body (blur, fill, tint). In the imitation, the rim, edge light and
  shadow of a merged piece follow the first element in it.
- **A disabled `GlassButton` takes the tap and does nothing**, so the tap
  doesn't reach what is behind it.
- **Inside glass, use `IconTheme.merge`, not a plain `IconTheme`.** A plain
  `IconTheme` replaces the whole theme, so the glass's label color never
  reaches the icons and they fall back to flat black.
- **Labels are colored by the glass unless you color them.** A `Text` or
  `Icon` with its own color keeps it; the glass then adjusts itself under that
  label instead. Pass `foregroundColor` to fix the color of a whole element.
- The imitation's refraction is an approximation (an edge band that samples
  the backdrop squeezed toward the center), not a ray-traced lens. Rendering
  backends read the band's transform in different coordinates (Impeller in
  the band's own bounds, Skia and CanvasKit in painting coordinates); the
  package handles both, measured on iOS Impeller and web CanvasKit.

## Accessibility

Glass changes what is behind a label all the time, so a fixed label color
can't stay readable. With `adaptiveLegibility` on (the default), each element
samples what is behind its labels and aims to reach the contrast target with
the smallest change. It picks a soft dark or a soft light label and dims or
lightens the glass as needed.

- Targets: 4.5:1 for text, 3:1 for icons and large text (judged at the size
  drawn, so system text size counts), 3:1 for a disabled label. With
  Increase Contrast on, 7:1 for labels and 4.5:1 for disabled ones, on
  frosted glass.
- With Reduce Transparency (iOS) or Increase Contrast on, the glass frosts,
  light in light mode and dark in dark mode.
- A label you color yourself keeps its color; the glass under it is adjusted
  instead. When one element mixes your colors with uncolored labels, the
  uncolored ones take the soft dark or light, and one adjustment of the glass
  serves all of them. A mid-luminance color (a medium red, say) may not reach
  4.5:1 on a mid-tone backdrop within the glass's limits; the glass then gets
  it as far as it can.
- Glass with nothing to read (an image, an empty surface) also frosts under
  Reduce Transparency or Increase Contrast.
- **Labels close to the edge.** With 4 pt or more between a label and the
  edge of its glass, the glass right around the label is read. With 3 pt or
  less there is no room for that, so what lies just outside the glass is
  read instead, as the glass shows it near its edge; this is an estimate,
  so give labels 4 pt where you can. The tight-glass estimate models the
  imitation's tint and edge light on both renderers.
  `GlassButton` pads its label; `GlassSurface` has no padding unless you
  give it one.
- While glass is held, its label keeps the color it had. Sampling waits while
  the app is in the background or the layer detects a covering screen or dialog.
  A brief popup that opens and closes between 250 ms checks can go undetected.
  After a detected cover clears, sampling typically resumes within about
  three quarters of a second.
- Glass that moves (scrolls, slides, is laid out again) is read again within
  a quarter of a second, or half a second when a change was just applied
  (it waits for the change to show). Content scrolling under glass that
  stays still (a feed under a tab bar) is read on a timer with up to 2 seconds
  between scheduled reads.
- Backdrop sampling maps positive horizontal and vertical scales independently.
  A rotated, reflected or skewed layer uses an axis-aligned bounding box
  for sampling, so its label plan can use pixels away from the drawn label.

What was measured, on the iOS 26.5 simulator (native and imitation) and on
Flutter web (imitation), with the example app:

- **Contrast of every label on glass**, from screenshots, on the busy demo
  screen, an edge-case screen and a calm screen, in light and dark
  appearance, with Increase Contrast, with Reduce Transparency and with
  accessibility text sizes: every label met its target. Each label is
  measured against the pixels 2 to 6 pt out from it, at the darkest (or
  lightest) 5% of them: the distances the glass plans from. The measuring
  tool skips the glass's outermost 2 pt, reads a rectangle rather than the
  rounded outline, and reports a label too close to the edge for that ring
  as not measured (which fails the round) rather than estimating it; a label
  more than half scrolled out of view is skipped.
- **Apple's accessibility audit** (`XCUIApplication.performAccessibilityAudit`,
  all audit types) on the demo and edge-case screens with both renderers, in
  light appearance at the default text size: no issue in the glass or its
  labels. Flutter itself exposes scroll views without a label, which the
  audit reports; that is outside this package.
- **axe-core** on the web build: one moderate finding (`region`: Flutter web
  has no landmark roles). **Lighthouse** accessibility score: 1.0.
- Flutter's `meetsGuideline` checks (text contrast, tap target sizes on iOS
  and Android, labeled tap targets) in widget tests; at twice the text size,
  the tap-target and label checks. Flutter's text-contrast check can't see
  labels inside `MergeSemantics` (every `GlassButton` label), and it judges
  text by its unscaled size, which is why the contrast above was measured
  from pixels.

Not measured: Android, iOS below 26 and desktop devices; VoiceOver by ear.

## Platform support

| Platform | Renderer |
|---|---|
| iOS 26+ | Native `UIGlassEffect` (run on the iOS 26.5 simulator) |
| iOS 13 to 18 | Imitation (not yet run; the same imitation runs on the iOS 26.5 simulator when forced) |
| Android | Imitation (not yet run) |
| Web | Imitation (run, CanvasKit) |
| macOS, Windows, Linux | Imitation (not yet run) |

Requires Flutter 3.32 or later (Dart 3.8).
