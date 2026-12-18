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
  /// Apple's own glass on iOS 26 and later, the Flutter renderer everywhere
  /// else.
  automatic,

  /// Always request Apple's glass. On iOS before 26 UIKit's material blur
  /// stands in for it; anywhere but iOS the Flutter renderer draws, because
  /// there is no native view to host.
  native,

  /// Write [flutter]. This is its value, under the name 0.0.1 saved, so a
  /// mode stored by its name reads back.
  @Deprecated('Use GlassRenderMode.flutter.')
  imitation;

  /// Draw the complete Flutter look on every platform, including iOS 26,
  /// from the same settings everywhere. Also the way to compare the two
  /// renderers side by side. Its name is 'imitation', as in 0.0.1.
  // ignore: deprecated_member_use_from_same_package
  static const flutter = imitation;
}

/// The renderer a glass layer actually ended up using.
enum GlassRenderPath {
  /// A platform view hosting `UIVisualEffectView` with `UIGlassEffect`.
  native,

  /// Write [flutter]. This is its value, under the name 0.0.1 saved.
  @Deprecated('Use GlassRenderPath.flutter.')
  imitation;

  /// Flutter-side painting: backdrop blur, tint, specular rim. Its name is
  /// 'imitation', as in 0.0.1.
  // ignore: deprecated_member_use_from_same_package
  static const flutter = imitation;
}
