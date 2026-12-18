import Flutter
import UIKit

/// Creates one `GlassLayerPlatformView` per Dart glass layer.
final class GlassLayerViewFactory: NSObject, FlutterPlatformViewFactory {
  private let messenger: FlutterBinaryMessenger

  init(messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    super.init()
  }

  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return GlassLayerPlatformView(
      frame: frame,
      viewIdentifier: viewId,
      messenger: messenger,
      arguments: args
    )
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

/// The platform view behind one Dart glass layer. Dart sends the elements'
/// frames and parameters on `molten_glass/glass_layer_<id>`; touches on
/// tappable glass go back on the same channel.
final class GlassLayerPlatformView: NSObject, FlutterPlatformView {
  private let rootView: GlassLayerRootView
  private let channel: FlutterMethodChannel

  // Flutter creates platform views and delivers channel messages on the main
  // thread; assumeIsolated states that to the compiler (and traps if it ever
  // stops being true).
  init(
    frame: CGRect,
    viewIdentifier viewId: Int64,
    messenger: FlutterBinaryMessenger,
    arguments: Any?
  ) {
    rootView = MainActor.assumeIsolated { GlassLayerRootView(frame: frame) }
    channel = FlutterMethodChannel(
      name: GlassChannelName.viewChannel(forViewId: viewId),
      binaryMessenger: messenger
    )
    super.init()

    let initialConfiguration = GlassLayerConfiguration(arguments: arguments)
    MainActor.assumeIsolated {
      rootView.onEvent = { [weak self] method, arguments in
        self?.channel.invokeMethod(method, arguments: arguments)
      }
      rootView.apply(initialConfiguration)
    }
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case GlassChannelMethod.update:
        let configuration = GlassLayerConfiguration(arguments: call.arguments)
        MainActor.assumeIsolated {
          self.rootView.apply(configuration)
        }
        result(nil)
      case GlassChannelMethod.sample:
        // Dart always sends the scale; without one there is nothing to read.
        let arguments = call.arguments as? [String: Any]
        guard let scale = channelCGFloat(arguments?[GlassChannelKey.scale])
        else {
          result(nil)
          return
        }
        let area = CGRect(channelMap: arguments?[GlassChannelKey.area])
        MainActor.assumeIsolated {
          result(self.rootView.captureScreenPixels(scale: scale, screenArea: area))
        }
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  deinit {
    channel.setMethodCallHandler(nil)
  }

  func view() -> UIView {
    return rootView
  }

}

/// Holds the glass views of one layer. With a container spacing they are
/// nested in a `UIVisualEffectView` configured with `UIGlassContainerEffect`,
/// which is what lets them merge; without one they sit directly here.
final class GlassLayerRootView: UIView {
  // Less than a point across has nothing to read.
  private static let minimumCaptureSide: CGFloat = 1

  // The pixel layout Dart decodes: 8-bit RGBA, premultiplied.
  private static let bytesPerPixel = 4
  private static let bitsPerComponent = 8

  var onEvent: ((String, [String: Any]) -> Void)?

  private var containerView: UIVisualEffectView?
  private var appliedContainerSpacing: CGFloat?
  private var elementsByIdentifier: [Int: GlassElementView] = [:]

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    isOpaque = false
  }

  required init?(coder: NSCoder) {
    fatalError("GlassLayerRootView is created in code only")
  }

  func apply(_ configuration: GlassLayerConfiguration) {
    let hostView = resolveHostView(containerSpacing: configuration.containerSpacing)
    let incomingIdentifiers = Set(configuration.shapes.map { $0.identifier })

    for (identifier, element) in elementsByIdentifier
    where !incomingIdentifiers.contains(identifier) {
      element.removeFromHierarchy()
      elementsByIdentifier[identifier] = nil
    }

    for shape in configuration.shapes {
      let element = elementsByIdentifier[shape.identifier] ?? makeElement(for: shape)
      element.apply(shape)
      // A clipped element sits in its own clipping view, outside the glass
      // container, so it can't merge with its neighbors while clipped.
      let targetHost = shape.visibleClip == nil ? hostView : self
      if element.hostedView.superview !== targetHost {
        targetHost.addSubview(element.hostedView)
      }
    }
  }

  /// What is on screen over this layer's area right now (native glass, the
  /// Flutter content behind it and the Flutter labels over it), as RGBA at
  /// [scale] pixels per point, for the Dart legibility layer.
  ///
  /// The requested screen area takes precedence over this view's bounds.
  /// While detached, the app's key window supplies the pixels.
  func captureScreenPixels(scale: CGFloat, screenArea: CGRect?) -> [String: Any]? {
    guard let window = window ?? Self.keyWindow() else { return nil }
    guard let areaInWindow = captureArea(in: window, screenArea: screenArea) else { return nil }
    guard let cgImage = snapshot(of: window, area: areaInWindow, scale: scale) else { return nil }
    guard let pixels = rgbaPixels(of: cgImage) else { return nil }
    return GlassChannelSampleResult.make(
      width: cgImage.width,
      height: cgImage.height,
      scale: Double(cgImage.width) / Double(areaInWindow.width),
      pixels: pixels
    )
  }

  private func captureArea(in window: UIWindow, screenArea: CGRect?) -> CGRect? {
    if let screenArea = screenArea {
      guard screenArea.width >= Self.minimumCaptureSide, screenArea.height >= Self.minimumCaptureSide
      else { return nil }
      return screenArea
    }
    guard self.window != nil, bounds.width >= Self.minimumCaptureSide, bounds.height >= Self.minimumCaptureSide
    else { return nil }
    return convert(bounds, to: window)
  }

  private func snapshot(of window: UIWindow, area: CGRect, scale: CGFloat) -> CGImage? {
    let format = UIGraphicsImageRendererFormat()
    format.scale = scale
    format.opaque = true
    let renderer = UIGraphicsImageRenderer(bounds: area, format: format)
    let image = renderer.image { _ in
      // afterScreenUpdates: false: true forces a screen update, which made
      // Flutter draw a frame, which scheduled the next sample, forever.
      window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
    }
    return image.cgImage
  }

  private func rgbaPixels(of cgImage: CGImage) -> Data? {
    let width = cgImage.width
    let height = cgImage.height
    var pixels = [UInt8](repeating: 0, count: width * height * Self.bytesPerPixel)
    let drawn: Bool = pixels.withUnsafeMutableBytes { buffer in
      guard
        let context = CGContext(
          data: buffer.baseAddress,
          width: width,
          height: height,
          bitsPerComponent: Self.bitsPerComponent,
          bytesPerRow: width * Self.bytesPerPixel,
          space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
      else { return false }
      context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
      return true
    }
    guard drawn else { return nil }
    return Data(pixels)
  }

  private static func keyWindow() -> UIWindow? {
    let windows = UIApplication.shared.connectedScenes
      .compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
    return windows.first(where: { $0.isKeyWindow }) ?? windows.first
  }

  private func makeElement(for shape: GlassShapeConfiguration) -> GlassElementView {
    let identifier = shape.identifier
    let element = GlassElementView()
    element.onPressChanged = { [weak self] pressed in
      self?.onEvent?(
        GlassChannelMethod.pressChanged,
        [GlassChannelKey.identifier: identifier, GlassChannelKey.pressed: pressed])
    }
    element.onTap = { [weak self] in
      self?.onEvent?(GlassChannelMethod.tap, [GlassChannelKey.identifier: identifier])
    }
    elementsByIdentifier[identifier] = element
    return element
  }

  /// The view the glass elements go into: the container's content view when
  /// there is a container (and the SDK has one), this view otherwise.
  private func resolveHostView(containerSpacing: CGFloat?) -> UIView {
    guard
      let spacing = containerSpacing,
      let containerEffect = GlassEffectFactory.makeContainerEffect(spacing: spacing)
    else {
      removeContainer()
      return self
    }
    if let existingContainer = containerView {
      if appliedContainerSpacing != spacing {
        existingContainer.effect = containerEffect
        appliedContainerSpacing = spacing
      }
      return existingContainer.contentView
    }
    let container = UIVisualEffectView(effect: containerEffect)
    container.frame = bounds
    container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    addSubview(container)
    containerView = container
    appliedContainerSpacing = spacing
    return container.contentView
  }

  private func removeContainer() {
    containerView?.removeFromSuperview()
    containerView = nil
    appliedContainerSpacing = nil
  }
}

/// One glass element: a `UIVisualEffectView` with the glass effect, and a
/// transparent control inside it that reports touches when the element is
/// tappable. The control lives inside the effect view so the glass sees the
/// touches too, which is what drives Apple's interactive press animation.
@MainActor
final class GlassElementView: NSObject {
  /// How long UIKit morphs the glass when its style or tint changes.
  private static let effectChangeDuration: TimeInterval = 0.25

  let effectView = UIVisualEffectView(effect: nil)
  /// Present only while the element is partly clipped.
  private let clipView = UIView()
  private var isClipped = false
  var onPressChanged: ((Bool) -> Void)?
  var onTap: (() -> Void)?

  private let touchControl = GlassTouchControl()
  private var appliedEffectSignature: String?

  override init() {
    super.init()
    touchControl.frame = effectView.contentView.bounds
    touchControl.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    effectView.contentView.addSubview(touchControl)
    clipView.clipsToBounds = true
    clipView.backgroundColor = .clear
    touchControl.onPressChanged = { [weak self] pressed in self?.onPressChanged?(pressed) }
    touchControl.onTap = { [weak self] in self?.onTap?() }
  }

  /// The view the layer places: the clipping view while clipped, the glass
  /// view itself otherwise.
  var hostedView: UIView {
    return isClipped ? clipView : effectView
  }

  func removeFromHierarchy() {
    effectView.removeFromSuperview()
    clipView.removeFromSuperview()
  }

  func apply(_ shape: GlassShapeConfiguration) {
    applyFrame(shape)
    applyCorners(shape)
    touchControl.isUserInteractionEnabled = shape.isTappable
    // Glass that owns no touches must not take them either, or it swallows
    // taps meant for a tappable element under it (it has no control).
    effectView.isUserInteractionEnabled = shape.isTappable
    clipView.isUserInteractionEnabled = shape.isTappable
    applyEffectIfChanged(shape)
  }

  private func applyFrame(_ shape: GlassShapeConfiguration) {
    guard let clip = shape.visibleClip else {
      isClipped = false
      clipView.removeFromSuperview()
      effectView.frame = shape.frame
      return
    }
    isClipped = true
    clipView.frame = clip
    if effectView.superview !== clipView {
      clipView.addSubview(effectView)
    }
    effectView.frame = shape.frame.offsetBy(dx: -clip.minX, dy: -clip.minY)
  }

  private func applyEffectIfChanged(_ shape: GlassShapeConfiguration) {
    let signature = shape.effectSignature
    guard signature != appliedEffectSignature else { return }
    let isFirstEffect = appliedEffectSignature == nil
    appliedEffectSignature = signature

    let effect = GlassEffectFactory.makeGlassEffect(for: shape)
    let fallbackTint = GlassEffectFactory.fallbackTintColor(for: shape)
    if isFirstEffect {
      effectView.effect = effect
      effectView.contentView.backgroundColor = fallbackTint
      return
    }
    // Setting the effect inside an animation block lets UIKit morph the
    // glass from the old tint/style to the new one.
    UIView.animate(withDuration: Self.effectChangeDuration) {
      self.effectView.effect = effect
      self.effectView.contentView.backgroundColor = fallbackTint
    }
  }

  private func applyCorners(_ shape: GlassShapeConfiguration) {
    #if compiler(>=6.2)
      if #available(iOS 26.0, *) {
        effectView.cornerConfiguration = GlassEffectFactory.cornerConfiguration(for: shape)
        return
      }
    #endif
    effectView.layer.cornerRadius = shape.cornerRadius
    effectView.layer.cornerCurve = .continuous
    effectView.clipsToBounds = true
  }
}

/// Builds the UIKit effects, with a material blur where the glass APIs are
/// missing (an SDK older than iOS 26, or an older OS when native rendering
/// was forced).
@MainActor
enum GlassEffectFactory {
  private static let fallbackTintOpacityScale: CGFloat = 0.5

  static func makeGlassEffect(for shape: GlassShapeConfiguration) -> UIVisualEffect {
    #if compiler(>=6.2)
      if #available(iOS 26.0, *) {
        let style: UIGlassEffect.Style = shape.style == .clear ? .clear : .regular
        let glass = UIGlassEffect(style: style)
        glass.tintColor = shape.tintColor
        glass.isInteractive = shape.isInteractive
        return glass
      }
    #endif
    return makeFallbackBlur(for: shape)
  }

  static func makeContainerEffect(spacing: CGFloat) -> UIVisualEffect? {
    #if compiler(>=6.2)
      if #available(iOS 26.0, *) {
        let container = UIGlassContainerEffect()
        container.spacing = spacing
        return container
      }
    #endif
    return nil
  }

  /// Only the fallback blur needs a tint layer; real glass tints itself.
  static func fallbackTintColor(for shape: GlassShapeConfiguration) -> UIColor? {
    if GlassEffectAvailability.isGlassEffectAvailable { return nil }
    guard let tint = shape.tintColor else { return nil }
    var alpha: CGFloat = 0
    tint.getRed(nil, green: nil, blue: nil, alpha: &alpha)
    return tint.withAlphaComponent(alpha * fallbackTintOpacityScale)
  }

  #if compiler(>=6.2)
    @available(iOS 26.0, *)
    static func cornerConfiguration(for shape: GlassShapeConfiguration) -> UICornerConfiguration {
      switch shape.kind {
      case .capsule, .circle:
        return .capsule()
      case .roundedRectangle:
        return .corners(radius: .fixed(shape.cornerRadius))
      }
    }
  #endif

  private static func makeFallbackBlur(for shape: GlassShapeConfiguration) -> UIVisualEffect {
    switch shape.style {
    case .regular:
      return UIBlurEffect(style: .systemThinMaterial)
    case .clear:
      return UIBlurEffect(style: .systemUltraThinMaterial)
    }
  }
}

/// A transparent control that turns UIKit touch events into press and tap
/// callbacks.
final class GlassTouchControl: UIControl {
  var onPressChanged: ((Bool) -> Void)?
  var onTap: (() -> Void)?

  override init(frame: CGRect) {
    super.init(frame: frame)
    backgroundColor = .clear
    addTarget(self, action: #selector(handlePressBegan), for: [.touchDown, .touchDragEnter])
    addTarget(
      self,
      action: #selector(handlePressEnded),
      for: [.touchUpOutside, .touchDragExit, .touchCancel]
    )
    addTarget(self, action: #selector(handleTap), for: .touchUpInside)
  }

  required init?(coder: NSCoder) {
    fatalError("GlassTouchControl is created in code only")
  }

  @objc private func handlePressBegan() {
    onPressChanged?(true)
  }

  @objc private func handlePressEnded() {
    onPressChanged?(false)
  }

  @objc private func handleTap() {
    onPressChanged?(false)
    onTap?()
  }
}
