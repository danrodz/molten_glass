import UIKit

/// One glass element as described by the Dart side. The keys are a contract
/// with `GlassMemberGeometry.toChannelMap()` in Dart.
struct GlassShapeConfiguration: Equatable {
  let identifier: Int
  let frame: CGRect
  let kind: GlassChannelShapeKind
  let cornerRadius: CGFloat
  let style: GlassChannelStyle
  let tintARGB: Int64?
  let pressLight: [CGFloat]?
  let isInteractive: Bool
  let isTappable: Bool
  /// The visible part of the layer when something on the Flutter side (a
  /// scroll view) cuts this element off. Nil when it is fully visible.
  let visibleClip: CGRect?

  init?(dictionary: [String: Any]) {
    guard let identifier = (dictionary[GlassChannelKey.identifier] as? NSNumber)?.intValue else { return nil }
    self.identifier = identifier
    frame = CGRect(channelMap: dictionary) ?? .zero
    kind =
      (dictionary[GlassChannelKey.shape] as? String).flatMap(GlassChannelShapeKind.init(rawValue:))
      ?? .roundedRectangle
    cornerRadius = channelCGFloat(dictionary[GlassChannelKey.cornerRadius]) ?? 0
    style =
      (dictionary[GlassChannelKey.style] as? String).flatMap(GlassChannelStyle.init(rawValue:))
      ?? .regular
    tintARGB = (dictionary[GlassChannelKey.tint] as? NSNumber)?.int64Value
    let light = (dictionary[GlassChannelKey.pressLight] as? [NSNumber])?.map { CGFloat($0.doubleValue) }
    if let light, light.count == 3, light.allSatisfy({ $0.isFinite }) {
      pressLight = light
    } else {
      pressLight = nil
    }
    isInteractive = (dictionary[GlassChannelKey.interactive] as? NSNumber)?.boolValue ?? false
    isTappable = (dictionary[GlassChannelKey.tappable] as? NSNumber)?.boolValue ?? false
    visibleClip = CGRect(channelMap: dictionary[GlassChannelKey.clip])
  }

  /// The parts that need a new effect object when they change. Frame and
  /// corner changes don't: they are applied to the existing view.
  var effectSignature: String {
    let tintKey = tintARGB.map { String($0) } ?? Self.noTintSignature
    return [style.rawValue, tintKey, String(isInteractive)]
      .joined(separator: Self.signatureSeparator)
  }

  private static let noTintSignature = "none"
  private static let signatureSeparator = "|"

  var tintColor: UIColor? {
    guard let argb = tintARGB else { return nil }
    return UIColor(
      red: GlassChannelColor.channel(argb, shift: GlassChannelColor.redShift),
      green: GlassChannelColor.channel(argb, shift: GlassChannelColor.greenShift),
      blue: GlassChannelColor.channel(argb, shift: GlassChannelColor.blueShift),
      alpha: GlassChannelColor.channel(argb, shift: GlassChannelColor.alphaShift)
    )
  }
}

/// Everything one platform view renders: its elements, and whether they sit
/// in a `UIGlassContainerEffect` (and with what merge spacing).
struct GlassLayerConfiguration {
  let containerSpacing: CGFloat?
  let shapes: [GlassShapeConfiguration]

  static let empty = GlassLayerConfiguration(containerSpacing: nil, shapes: [])

  init(containerSpacing: CGFloat?, shapes: [GlassShapeConfiguration]) {
    self.containerSpacing = containerSpacing
    self.shapes = shapes
  }

  init(arguments: Any?) {
    guard let dictionary = arguments as? [String: Any] else {
      self = .empty
      return
    }
    containerSpacing = channelCGFloat(dictionary[GlassChannelKey.containerSpacing])
    let shapeDictionaries = dictionary[GlassChannelKey.shapes] as? [[String: Any]] ?? []
    shapes = shapeDictionaries.compactMap(GlassShapeConfiguration.init(dictionary:))
  }
}
