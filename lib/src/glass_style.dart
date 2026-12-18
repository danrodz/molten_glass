/// The two glass materials Apple exposes through `UIGlassEffect.Style`.
enum GlassStyle {
  /// The standard glass: blurs and brightens what is behind it, so content on
  /// top stays legible over almost any background.
  regular,

  /// The clear glass: barely blurred, mostly see-through. Meant for surfaces
  /// over media, where the content behind is the point.
  clear,
}

/// Which renderer draws the glass.
enum GlassRenderMode {
  /// Apple's own glass on iOS 26 and later, the Flutter imitation everywhere
  /// else.
  automatic,

  /// Always request Apple's glass. On a platform without it (anything but iOS)
  /// this falls back to the imitation, because there is no native view to host.
  native,

  /// Always draw the Flutter imitation, even on iOS 26. Useful to compare the
  /// two renderers side by side.
  imitation,
}

/// The renderer a glass layer actually ended up using.
enum GlassRenderPath {
  /// A platform view hosting `UIVisualEffectView` with `UIGlassEffect`.
  native,

  /// Flutter-side painting: backdrop blur, tint, specular rim.
  imitation,
}
