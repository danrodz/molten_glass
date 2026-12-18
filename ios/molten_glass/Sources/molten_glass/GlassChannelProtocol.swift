import Flutter
import UIKit

// The names the iOS side and the Dart side of molten_glass exchange over
// their method channels. The Dart side declares the same names in
// lib/src/platform/glass_channel_protocol.dart; test/channel_protocol_test.dart
// fails when the two disagree.

enum GlassChannelName {
  static let plugin = "molten_glass"
  static let viewType = "molten_glass/glass_layer"
  static let viewChannelPrefix = "molten_glass/glass_layer_"

  /// The channel of the glass layer shown by the platform view [viewId].
  static func viewChannel(forViewId viewId: Int64) -> String {
    "\(viewChannelPrefix)\(viewId)"
  }
}

/// The shape names Dart sends (`GlassShapeKind.name`).
enum GlassChannelShapeKind: String {
  case capsule = "capsule"
  case circle = "circle"
  case roundedRectangle = "roundedRectangle"
}

/// The style names Dart sends (`GlassStyle.name`).
enum GlassChannelStyle: String {
  case regular = "regular"
  case clear = "clear"
}

enum GlassChannelInterfaceStyle: String {
  case light = "light"
  case dark = "dark"

  init?(_ style: UIUserInterfaceStyle) {
    switch style {
    case .light: self = .light
    case .dark: self = .dark
    default: return nil
    }
  }
}

/// Colors travel as Dart's 32-bit ARGB (`Color.toARGB32()`).
enum GlassChannelColor {
  static let alphaShift: Int64 = 24
  static let redShift: Int64 = 16
  static let greenShift: Int64 = 8
  static let blueShift: Int64 = 0
  static let channelMask: Int64 = 0xFF
  static let channelMaximum: CGFloat = 255

  /// One channel of [argb], 0 to 1.
  static func channel(_ argb: Int64, shift: Int64) -> CGFloat {
    CGFloat((argb >> shift) & channelMask) / channelMaximum
  }
}

/// What the native view answers to `sample`: [pixels] are RGBA rows of
/// [width] by [height], [scale] pixels per point.
enum GlassChannelSampleResult {
  static func make(width: Int, height: Int, scale: Double, pixels: Data) -> [String: Any] {
    [
      GlassChannelKey.width: width,
      GlassChannelKey.height: height,
      GlassChannelKey.scale: scale,
      GlassChannelKey.pixels: FlutterStandardTypedData(bytes: pixels),
    ]
  }
}

/// A number sent over the channel, as a `CGFloat`; nil when it isn't one.
func channelCGFloat(_ value: Any?) -> CGFloat? {
  (value as? NSNumber).map { CGFloat($0.doubleValue) }
}

extension CGRect {
  /// A rectangle sent as `{x, y, width, height}`, or nil when one is missing.
  init?(channelMap value: Any?) {
    guard let map = value as? [String: Any] else { return nil }
    guard let x = channelCGFloat(map[GlassChannelKey.x]),
      let y = channelCGFloat(map[GlassChannelKey.y]),
      let width = channelCGFloat(map[GlassChannelKey.width]),
      let height = channelCGFloat(map[GlassChannelKey.height])
    else { return nil }
    self.init(x: x, y: y, width: width, height: height)
  }
}

enum GlassPresentationMethod {
  static let waitForDisplay = "waitForDisplay"
}

enum GlassChannelMethod {
  static let waitForMaterial = "waitForMaterial"
  static let update = "update"
  static let sample = "sample"
  static let pressChanged = "pressChanged"
  static let materialTraitChanged = "materialTraitChanged"
  static let tap = "tap"
  static let isGlassEffectAvailable = "isGlassEffectAvailable"
  static let accessibilitySettings = "accessibilitySettings"
  static let accessibilityChanged = "accessibilityChanged"
}

enum GlassChannelKey {
  static let identifier = "id"
  static let x = "x"
  static let y = "y"
  static let width = "width"
  static let height = "height"
  static let shape = "shape"
  static let cornerRadius = "cornerRadius"
  static let style = "style"
  static let interfaceStyle = "interfaceStyle"
  static let appearance = "appearance"
  static let eventMicros = "eventMicros"
  static let initial = "initial"
  static let tint = "tint"
  static let pressLight = "pressLight"
  static let interactive = "interactive"
  static let tappable = "tappable"
  static let clip = "clip"
  static let containerSpacing = "containerSpacing"
  static let shapes = "shapes"
  static let scale = "scale"
  static let area = "area"
  static let pixels = "pixels"
  static let pressed = "pressed"
  static let reduceTransparency = "reduceTransparency"
}
