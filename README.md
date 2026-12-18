# Molten Glass

Liquid Glass for Flutter, with Apple's own controls.

- **On iOS 26 and later**, in the default automatic mode, the package hosts Apple's own glass: a
  `UIVisualEffectView` with `UIGlassEffect` (and `UIGlassContainerEffect` for
  groups) in a platform view behind your Flutter content, configured with the
  parameters below.
- **Everywhere else** (Android, older iOS, web, desktop) a Flutter renderer
  draws a continuous blurred backdrop, blended tint, a thin rim, press feedback and liquid merging.

One API for both, so you write the button once.

Tested on the iOS 26.5 and iOS 18.6 simulators, an Android 16 emulator
(software rendering) and Flutter web (CanvasKit). Not yet tested on physical
phones, with Vulkan or on desktop.

## Choose the look

Use `GlassRenderMode.flutter` for the same settings on every phone. Leave the renderer on automatic to keep Apple's system material on supported iPhones. The group chooses the renderer for a joined piece.

```dart
GlassButton(
  renderMode: GlassRenderMode.flutter,
  look: GlassLook.clear.copyWith(blur: 5, saturation: 1.1),
  tint: const Color(0x660070dd),
  onPressed: () {},
  child: const Text('Save route'),
)
```

| Start from | What you see |
|---|---|
| `GlassLook.regular` | A frosted backdrop and a thin rim |
| `GlassLook.clear` | More detail in the map or photo, brighter color and a curved edge that follows the piece's size |
| `GlassLook.classicClear` | A flatter Clear with a light veil, no curved edge and a simpler rendering |
| `GlassLook.frost` | A soft white veil in light mode and a dark one at night |
| `GlassLook.smoke` | Dark glass for a bright, busy page |
| `GlassLook.vivid` | Stronger color without a cast shadow |
| `GlassLook.thickLens` | A bright rim and a pronounced bend |

Set one default with `GlassLook.scope(look: GlassLook.smoke, child: app)`. A group's `look` overrides that default. A button's or surface's own `look` overrides the group. The nearest complete value wins, including its base style. Start with a preset and call `copyWith` to keep its other values. Without a look the original `style` still selects Regular or Clear. Changes between looks animate for 220 ms, or 300 ms with `rimBrightness` set, unless animations are disabled or the look is removed. Apple exposes only two base styles, so the base switches halfway through.

In the example, open More and select **Customize glass**, or run the example on the web and add `?MOLTEN_GLASS_START_SCREEN=looks` to its address. Choose Map or Sky, hold the button to check its glow, and use **Copy code** to copy the button expression. Import `package:flutter/widgets.dart` and `package:molten_glass/molten_glass.dart`, then supply the action. Tint needs a nonzero opacity before its strength is visible.

### Settings and limits

Distances use logical pixels. The renderer clamps values and uses the base material for nonfinite numeric inputs. Zero blur skips the blur step. For a flat, unfiltered backdrop set saturation and gain to 1, brightness, lift and bend to 0, and backdropRim to false.

| Setting | Range and effect | iOS 26 with Apple glass |
|---|---|---|
| `blur` | 0 to 24. Higher values mix a larger area and require a larger capture. | Extra blur can be applied behind the view. The system blur cannot be removed. |
| `saturation` | 0 to 2. Gray at 0, unchanged at 1. Stronger gains clip bright colors. | Color adjustment behind the view. |
| `brightness` | −100 to 100 channel levels, keeping midtones in reach. | Added behind the view. |
| `gain`, `lift` | Brightness multiplier from 0 to 2 and offset from −1 to 1 in normalized RGB. The offset spans the whole channel. Higher gains clip bright colors. Saturation controls the color component separately. | Experimental adjustments behind the system view. |
| `backdropRim`, `rimBrightness` | Reflect the backdrop in the outer stroke. Choose a light or dark reflection, or leave the palette unset to follow the phone. | Apple supplies the reflections. |
| `fill` | A color with 0 to 1 opacity, from transparent to solid. | Adds a veil over the system material. |
| `tintStrength` | 0 to 1 of the supplied tint's opacity. | Adjusts the tint relative to the base style, up to full opacity. |
| `rimLight`, `rimShade` | 0 to 1 opacity for the bright and shaded ends. | Adds an edge over Apple's reflections. |
| `rimWidth` | 0 to 6. Zero hides the stroke and six leaves room for the label. | Width of the additional stroke only. |
| `pressGrowth` | Extra size while held, 0 to 0.25 of the starting size. The cap limits movement away from the hit area. | Apple controls its own scale. |
| `rimMiddle`, `rimFade` | Middle intensity from 0 to 1. Fade positions from 0 to 0.5 keep the stops in order. | Control the added stroke. |
| `pressGlow`, `glowEdge`, `glowRadius` | Peak opacity and edge fraction from 0 to 1. Radius from 0.1 to 2 times the long side keeps the glow from shrinking to a point. | Adds a highlight to Apple's own feedback. |
| `shadow` | A BoxShadow with blur from 0 to 24 and offsets within ±24 to limit overflow. Use transparent ink to remove it. Spread and alternative blur styles are ignored. | Extra shadow under the view. |
| `bend`, `bendWidth` | Inward sample distance at the rim, 0 to 60, and depth, 0 to 24. The limits bound the sampled area and preserve an even center. | UIKit owns the lens. Choose the Flutter renderer for a custom bend. |
| `followHeight`, `softBend` | Use fixed distances or cap them by the short side. Thick Lens uses a softer bulge inside the edge, capped at one fifth of its reach. | These controls affect the Flutter path. |

**Apple glass keeps its own blur, bend strength, bend width and press growth.** You can add blur but cannot turn the original blur down. Added blur, saturation, brightness, fill, tint, edge light and shadow show around it; some light changes are subtle in dark mode. The extra shadow sits beside Apple's. The custom press highlight travels inside the native control. Debug builds flag limits on this path.

On the Flutter path Clear bends a live Flutter backdrop using a filtered crop of preceding layers during composition. The bend is strongest at the rim. The short side sets the strength and 36% of that side sets the reach, capped at 60 and 20. Regular uses 80% and 25% when height following is selected. The crop costs an extra render and is capped at 3,072 pixels per side. Joined clusters, external textures and embedded views can fall back to the ordinary material without this bend or reflected rim. Use `GlassLook.classicClear` for a Clear without the bend and with a simpler rendering.

For a small Regular control over a **known** background, try `GlassLook.regularOver(background: pageColor, shortSide: 48, brightness: brightness, previous: lastLook)`. Supply the average color behind the piece and retain its previous result to avoid repeated switches at the threshold. The optional palette change takes 300 ms. This experimental helper returns stock Regular above 60 points.

For an isolated word with space around it the label correction fades out inside its own outline. Separate labels can leave the page visible between them. Compact controls, prominent tints, shared overlaps and accessibility frost take a backing across the whole piece. Flutter can guard moving dark and light detail while the measured correction catches up.

Adaptive legibility reads the rendered pixels and can add backing even with a transparent fill. Fixed ink, very low opacity or competing label colors can defeat the available backing. A debug message reports an unmet target. Set `adaptiveLegibility: false` only if you provide the contrast yourself.

## Preview the two renderers

Run the example locally with `flutter run` inside `example/`.

| Apple's glass on iOS 26+ | Flutter renderer on web, Android and older iOS | Apple's glass on a calm background |
|---|---|---|
| ![Apple's glass hosted under Flutter content on a busy page](doc/screenshots/native_demo.png) | ![The Flutter renderer over a coastal map](doc/screenshots/imitation_demo.png) | ![The same controls over a quiet sky](doc/screenshots/native_calm.png) |

All three images come from the iOS 26.5 simulator. The first two show the
coastal map with Auto and the Flutter renderer selected respectively.

- On a white background, the Flutter renderer’s edge can disappear even when the label is readable.
- In dark mode, the Flutter renderer’s Regular glass can look lighter than Apple’s glass.

- Near a crossing or point of contact, the Flutter renderer softens the tint on both sides to avoid a sharp seam.
- If labels physically overlap, the top label gets priority and can obscure the one beneath it.
- A dialog interrupting a nested page can leave the opening backing in place after dismissal.

## Usage

Install with `flutter pub add molten_glass`.

```dart
import 'package:flutter/widgets.dart';
import 'package:molten_glass/molten_glass.dart';

// Any IconData works. These are from the Material icon font, which an app
// includes with `uses-material-design: true` in its pubspec.
const heart = IconData(0xe25b, fontFamily: 'MaterialIcons');
const add = IconData(0xe047, fontFamily: 'MaterialIcons');
const share = IconData(0xe593, fontFamily: 'MaterialIcons');

GlassButton(
  onPressed: () {},
  child: const Text('Continue'),
);

GlassButton(
  shape: const GlassShape.circle(),
  tint: const Color(0xFFFF2D55),
  onPressed: () {},
  child: const Icon(heart),
);

GlassSurface(
  style: GlassStyle.clear,
  padding: const EdgeInsets.all(16),
  child: const Text('Anything on glass'),
);

// Elements in a group share one glass container and flow into each other
// as they approach at a distance governed by `spacing`.
GlassGroup(
  spacing: 20,
  gap: 4,
  children: [
    GlassButton(shape: const GlassShape.circle(), onPressed: () {}, child: const Icon(add)),
    GlassButton(shape: const GlassShape.circle(), onPressed: () {}, child: const Icon(share)),
  ],
);
```

## Parameters

The glass parameters map to what UIKit exposes, and do the visible
equivalent on the Flutter renderer; `adaptiveLegibility` and `foregroundColor` are
this package's own, and work the same on both.

| Parameter | Widgets | iOS 26+ (native) | Flutter |
|---|---|---|---|
| `style`: `regular` / `clear` | Surface, Button | `UIGlassEffect(style:)` | Strong blur and brightening / light blur, mostly see-through |
| `tint` | Surface, Button | `UIGlassEffect.tintColor` | Colored glass; the color's opacity sets the strength |
| `interactive` | Surface, Button | `UIGlassEffect.isInteractive` | Grows and brightens under the finger, springs back |
| `shape`: capsule, circle, rounded rectangle | Surface, Button | `cornerConfiguration` (`.capsule()`, `.corners(radius: .fixed(r))`) | Same outline |
| `spacing` | Group | `UIGlassContainerEffect.spacing` | Adjacent pieces within half this distance grow a liquid neck. Intersecting glass shares one perimeter. With Increase Contrast, pieces with adaptive legibility on are solid and don't join. |
| `onPressed` | Button | Taps reported by the native view | Taps via Flutter gestures |
| `adaptiveLegibility` (default `true`) | Surface, Button | Adapts label contrast to the sampled backdrop (see Accessibility) | Same |
| `foregroundColor` | Surface, Button | Fixes the label color while the layer still adapts the glass beneath it | Same |
| `look` | all | Use the closest material, with experimental adjustments | Draw every setting |
| `renderMode` | all | Automatic uses Apple glass where available. Choose `flutter` to draw the full look everywhere. | The Flutter renderer also handles fallback. |

Layout-only parameters: `padding` (Surface, Button), `minimumSize`,
`semanticLabel` (Button), and `direction`, `gap`, alignment (Group). `GlassGroup.custom(child: ...)` lets you place the glass elements
yourself; each `GlassSurface` and `GlassButton` joins the nearest group above it.

## How the native path is built

Each glass layer (a lone surface or button, or a whole `GlassGroup`) hosts one
`UiKitView` behind its Flutter child. The layer measures where each glass
element sits and sends the frames, shapes and parameters to the native view,
which keeps one `UIVisualEffectView` per element (nested in a
`UIGlassContainerEffect` view for groups, which is how UIKit merges glass).
Only changes are sent. The Flutter content of each element is drawn on top of
the platform view.

The glass picks up what Flutter renders behind the platform view, blurred and
bent at the edges, since a platform view is composited as a real UIKit view
between Flutter's layers. Apple's interactive glass grows about 14%
under the finger; the Flutter content on it scales by the same amount.

On a new page Flutter draws the glass until Apple's effect is mounted.
The shape, labels and tap targets stay in place when the material switches.
At launch the plugin waits for Flutter's first raster and the iOS launch
cover to clear. Later frame reports can arrive in batches.
A tap that starts while the native view is loading finishes in Flutter.
Once the view is ready, UIKit handles new presses and taps. Touches between
glass elements are left to whatever is behind.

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
  the glass element) gets no taps there, while the Flutter renderer still delivers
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
  merge with its neighbors while it is cut off; the Flutter renderer draws no merge
  bridge to it either.
- **Put a badge after its host.** Within a group the last piece wins
  inside a fully nested overlap. The handoff takes three logical pixels
  of clearance. Partial overlaps stack too: the later piece is on top and
  the overlap is its color, deeper. Over a nearly black page Apple's glass
  shows no deeper overlap; the Flutter renderer still does.
- **A group mixing regular and clear glass** keeps each element's own style
  for the body (blur, fill, tint). The Flutter renderer blends tints and contrast
  overlays across the join. Regular supplies the shared base filter and
  bridge fill when the two styles differ.
- **A disabled `GlassButton` takes the tap and does nothing**, so the tap
  doesn't reach what is behind it.
- **Inside glass, use `IconTheme.merge`, not a plain `IconTheme`.** A plain
  `IconTheme` replaces the whole theme, so the glass's label color never
  reaches the icons and they fall back to flat black.
- **Labels are colored by the glass unless you color them.** A `Text` or
  `Icon` with its own color keeps it; the glass then adjusts itself under that
  label instead. Pass `foregroundColor` to fix the color of a whole element.
- At spacing 16, the Flutter renderer joins aligned, fully visible pieces up to
  8 logical pixels apart. At 10 they stay separate. Apple's glass can join at
  a slightly different distance.

## Accessibility

Glass changes what is behind a label all the time, so a fixed label color
can't stay readable. With `adaptiveLegibility` on (the default), each element
samples what is behind its labels and aims to reach the contrast target with
the smallest change. Each label is checked on its own, even when several
labels share one overlay. The element chooses soft dark
or light text and adjusts the glass as needed.

- Targets: 4.5:1 for text, 3:1 for icons and large text (judged at the size
  drawn, so system text size counts), 3:1 for a disabled label. With
  Increase Contrast on, 7:1 for labels and 4.5:1 for disabled ones, on
  frosted glass.
- On the Flutter renderer, a label can settle slightly under its target when
  something else on a still page repaints.
- With Reduce Transparency (iOS) or Increase Contrast on, glass with adaptive
  legibility on frosts,
  following the appearance unless the ink needs the opposite backing.
- With Increase Contrast, isolated labels in a group receive their backing after intervening
  decoration. Overlapping pieces share a backing to avoid seams. An
  opacity on the entire control also fades the label. Sufficiently low
  opacity can make the contrast target impossible.
- When the tint, as the look applies it, is at least 50% opaque, the tint chooses the same ink for icons
  and text in both appearances. We use soft off-white if it reaches 3:1
  on the tint's own RGB, soft near-black otherwise. Apple's prominent
  glass button uses light ink on system green and orange. We use dark ink
  because light ink falls below 3:1 on both. The backing still adapts to
  the real glass and the label's contrast target.
- Painted controls use their own color for contrast before adding black
  or white. The stronger tint hides more of the backdrop, especially under
  small text. A readable label needs no extra paint. Near-neutral tints
  take a lighter correction to preserve color from the backdrop.
- Below 50%, the glass can show through strongly enough that we let the
  backdrop decide. Close choices follow the phone's appearance at rest.
  During a fade the current ink holds on the translucent side until the
  tint clears or settles. Explicit label colors and `foregroundColor`
  take precedence.
- A label you color yourself keeps its color; the glass under it is adjusted
  instead. When one element mixes your colors with uncolored labels, the
  uncolored ones take the soft dark or light, and one adjustment of the glass
  serves all of them. A mid-luminance color (a medium red, say) may not reach
  4.5:1 on a mid-tone backdrop within the glass's limits; the glass then gets
  it as far as it can.
- Glass with nothing to read (an image, an empty surface) also frosts under
  Reduce Transparency or Increase Contrast, unless adaptive legibility is off.
- **Labels close to the edge.** With 4 pt or more between a label and the
  edge of its glass, the glass right around the label is read. With 3 pt or
  less there is no room for that, so what lies just outside the glass is
  read instead, as the glass shows it near its edge; this is an estimate,
  so give labels 4 pt where you can.
  `GlassButton` pads its label; `GlassSurface` has no padding unless you
  give it one.
- While glass is held, its label keeps the color it had. Sampling waits while
  the app is in the background or the layer detects a covering screen or dialog.
  A brief popup that opens and closes between 250 ms checks can go undetected.
  After a detected cover clears, sampling typically resumes within about
  three quarters of a second.
- Glass that moves (scrolls, slides, is laid out again) gets a reading scheduled within
  a quarter of a second, or half a second when a change was just applied
  (it waits for the change to show). Content scrolling under glass that
  stays still (a feed under a tab bar) is read on a timer with up to 2 seconds
  between scheduled reads.
- On a device that draws fewer than about 10 frames per second, a label can
  disappear for up to about 0.8 seconds after its backdrop stops.
- Backdrop sampling maps positive horizontal and vertical scales independently.
  A rotated, reflected or skewed layer uses an axis-aligned bounding box
  for sampling, so its label plan can use pixels away from the drawn label.

The contrast of the example's labels was checked on the iOS 26.5 and iOS 18.6
simulators, an Android 16 emulator and Flutter web, in light and dark
appearance and with large text, and on iOS 26.5 also with Increase Contrast
and Reduce Transparency. Apple's accessibility audit (light appearance,
default text size) finds no issue in the glass or its labels. Not checked:
real phones, desktop, and VoiceOver or TalkBack by ear.

In your own tests, Flutter's `textContrastGuideline` can't see the label of a
`GlassButton`, because it sits in merged semantics.

Enabled buttons support Tab, Shift+Tab, Enter and Space. Managed labels
start with a backing chosen for visible ink. A fixed mid-gray label can still fall below target before sampling. If fixed colors need
opposite backings, the material keeps its initial appearance until the
first reading. Accessibility settings that require frost still apply.

## Platform support

Apple’s glass follows the phone’s light or dark appearance even when the app forces its own.

Embedding a Flutter view inside a native screen is untested.

| Platform | Renderer in automatic mode |
|---|---|
| iOS 26+ | Native `UIGlassEffect` (run on the iOS 26.5 simulator) |
| iOS 13 to 18 | Flutter (run on the iOS 18.6 simulator) |
| Android | Flutter (run on an Android 16 emulator, software rendering) |
| Web | Flutter (run, CanvasKit) |
| macOS, Windows, Linux | Flutter (not yet run) |

Requires Flutter 3.32 or later (Dart 3.8). For iOS on Flutter 3.32 use
CocoaPods; that combination is untested. Swift Package Manager
needs the FlutterFramework package generated by Flutter 3.41 or later.
Tested with Flutter 3.50.1 and Swift Package Manager.
