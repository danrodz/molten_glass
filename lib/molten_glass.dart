/// Apple's Liquid Glass for Flutter: the real `UIGlassEffect` on iOS 26 and
/// later, a matching Flutter imitation everywhere else, one API.
library;

export 'src/glass_button.dart' show GlassButton;
export 'src/glass_group.dart'
    show GlassGroup, defaultGlassGroupGap, defaultGlassGroupSpacing;
export 'src/glass_shape.dart' show GlassShape, GlassShapeKind;
export 'src/glass_style.dart' show GlassRenderMode, GlassRenderPath, GlassStyle;
export 'src/glass_surface.dart'
    show GlassSurface, defaultGlassSurfaceCornerRadius;
export 'src/legibility/glass_legibility_testing.dart'
    show GlassLegibilityTesting;
export 'src/platform/molten_glass_accessibility.dart'
    show MoltenGlassAccessibility;
export 'src/platform/molten_glass_support.dart' show MoltenGlassSupport;
