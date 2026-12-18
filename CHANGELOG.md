## 0.0.1

- First version: `GlassSurface`, `GlassButton` and `GlassGroup`.
- iOS 26 and later render Apple's `UIGlassEffect` and `UIGlassContainerEffect` through a platform view.
- Every other platform (and older iOS) renders a Flutter imitation driven by the same parameters.
- Adaptive legibility targets WCAG AA contrast and 7:1 for enabled labels with Increase Contrast. Each element samples around its labels, chooses a soft dark or light label color, and dims or lifts the glass as needed. `adaptiveLegibility` turns it off per element. `foregroundColor` fixes the label color.
- Reduce Transparency (iOS) and Increase Contrast frost the glass, following the light or dark appearance.
- `GlassLegibilityTesting.sampleNow` for widget tests that check contrast.
- The README shows the same example with Apple's native glass and the Flutter imitation on iOS 26.5.
