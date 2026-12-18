@preconcurrency import Flutter
import UIKit

/// Creates one `GlassLayerPlatformView` per Dart glass layer.
@MainActor
final class GlassLayerViewFactory: NSObject {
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
@MainActor
final class GlassLayerPlatformView: NSObject {
  private let rootView: GlassLayerRootView
  private let channel: FlutterMethodChannel

  init(
    frame: CGRect,
    viewIdentifier viewId: Int64,
    messenger: FlutterBinaryMessenger,
    arguments: Any?
  ) {
    rootView = GlassLayerRootView(frame: frame)
    channel = FlutterMethodChannel(
      name: GlassChannelName.viewChannel(forViewId: viewId),
      binaryMessenger: messenger
    )
    super.init()

    let initialConfiguration = GlassLayerConfiguration(arguments: arguments)
    rootView.onEvent = { [weak self] method, arguments in
      self?.channel.invokeMethod(method, arguments: arguments)
    }
    rootView.apply(initialConfiguration)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case GlassChannelMethod.waitForMaterial:
        // One answer per question: a second wait replaces the first, and a
        // view that goes away before it reaches a window still answers, or
        // the Dart side would wait for it, and keep its layer, forever.
        self.answerMountWait(false)
        self.pendingMountReply = result
        self.rootView.whenMounted = { [weak self] in
          self?.answerMountWait(true)
        }
        self.rootView.checkMount()
      case GlassChannelMethod.update:
        let configuration = GlassLayerConfiguration(arguments: call.arguments)
        self.rootView.apply(configuration)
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
        result(self.rootView.captureScreenPixels(scale: scale, screenArea: area))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  deinit {
    pendingMountReply?(false)
    channel.setMethodCallHandler(nil)
  }

  private var pendingMountReply: FlutterResult?

  private func answerMountWait(_ mounted: Bool) {
    guard let reply = pendingMountReply else { return }
    pendingMountReply = nil
    reply(mounted)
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
  var whenMounted: (() -> Void)?
  private var hasReportedMount = false

  // Creating a platform view does not put its effects in a window.
  func checkMount() {
    guard window != nil, !bounds.isEmpty, !elementsByIdentifier.isEmpty else { return }
    if let complete = whenMounted {
      hasReportedMount = true
      whenMounted = nil
      complete()
    }
    if hasReportedMount {
      for element in elementsByIdentifier.values { element.reportMaterialTrait() }
    }
  }

  override func didMoveToWindow() {
    super.didMoveToWindow()
    if window == nil {
      for element in elementsByIdentifier.values { element.resetMaterialTrait() }
    }
    checkMount()
  }

  override func layoutSubviews() {
    super.layoutSubviews()
    checkMount()
  }

  private var containers: [UIVisualEffectView] = []
  private var orderedShapes: [GlassShapeConfiguration] = []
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
    orderedShapes = configuration.shapes
    let incomingIdentifiers = Set(configuration.shapes.map { $0.identifier })

    for (identifier, element) in elementsByIdentifier
    where !incomingIdentifiers.contains(identifier) {
      element.removeFromHierarchy()
      elementsByIdentifier[identifier] = nil
    }

    var host: UIView?
    var used = 0
    for shape in orderedShapes {
      let element = elementsByIdentifier[shape.identifier] ?? makeElement(for: shape)
      element.apply(shape)
      // A clipped view lives outside the container. Start a new run above
      // it so a later, unclipped pill can still cover it.
      if shape.visibleClip != nil {
        host = nil
      } else if host == nil {
        host = nextHost(configuration.containerSpacing, used: &used)
      }
      placeOnTop(element.hostedView, in: host ?? self)
    }
    while containers.count > used {
      containers.removeLast().removeFromSuperview()
    }
    appliedContainerSpacing = configuration.containerSpacing
    checkMount()
  }

  /// What is on screen over this layer's area right now (native glass, the
  /// Flutter content behind it and the Flutter labels over it), as RGBA at
  /// [scale] pixels per point, for the Dart legibility layer.
  ///
  /// The requested screen area takes precedence over this view's bounds.
  /// A newly created view may not have joined the window yet.
  func captureScreenPixels(scale: CGFloat, screenArea: CGRect?) -> [String: Any]? {
    guard let window, !bounds.isEmpty, !elementsByIdentifier.isEmpty else { return nil }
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
      // afterScreenUpdates: false: true forces a screen update, which makes
      // Flutter draw a frame, which schedules the next sample, forever.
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
    element.onMaterialTrait = { [weak self] event in
      guard let self, self.hasReportedMount else { return }
      var payload = event
      payload[GlassChannelKey.identifier] = identifier
      self.onEvent?(GlassChannelMethod.materialTraitChanged, payload)
    }
    elementsByIdentifier[identifier] = element
    return element
  }

  private func placeOnTop(_ view: UIView, in host: UIView) {
    if view.superview !== host {
      host.addSubview(view)
    } else if host.subviews.last !== view {
      host.bringSubviewToFront(view)
    }
  }

  private func nextHost(_ spacing: CGFloat?, used: inout Int) -> UIView {
    guard let spacing else { return self }
    if used == containers.count {
      guard let effect = GlassEffectFactory.makeContainerEffect(spacing: spacing) else { return self }
      let container = UIVisualEffectView(effect: effect)
      container.frame = bounds
      container.autoresizingMask = [.flexibleWidth, .flexibleHeight]
      containers.append(container)
    } else if appliedContainerSpacing != spacing {
      containers[used].effect = GlassEffectFactory.makeContainerEffect(spacing: spacing)
    }
    let container = containers[used]
    used += 1
    placeOnTop(container, in: self)
    return container.contentView
  }

  // A circular badge must leave its rectangular corners to the pill.
  override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
    guard self.point(inside: point, with: event) else { return nil }
    for shape in orderedShapes.reversed() where shape.isTappable {
      if let clip = shape.visibleClip, !clip.contains(point) { continue }
      let path = UIBezierPath(roundedRect: shape.frame, cornerRadius: shape.cornerRadius)
      if path.contains(point), let view = elementsByIdentifier[shape.identifier]?.hostedView,
         let hit = view.hitTest(view.convert(point, from: self), with: event) {
        return hit
      }
    }
    return nil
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
  var onMaterialTrait: (([String: Any]) -> Void)?

  private let touchControl = GlassTouchControl()
  private var pressLight: CAGradientLayer?
  private var appliedEffectSignature: String?
  private var materialStyle: GlassChannelStyle?
  private var reportedInterfaceStyle: GlassChannelInterfaceStyle?

  override init() {
    super.init()
    touchControl.frame = effectView.contentView.bounds
    touchControl.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    effectView.contentView.addSubview(touchControl)
    clipView.clipsToBounds = true
    clipView.backgroundColor = .clear
    touchControl.onPressChanged = { [weak self] pressed in
      self?.pressLight?.opacity = pressed ? 1 : 0
      self?.onPressChanged?(pressed)
    }
    touchControl.onTap = { [weak self] in self?.onTap?() }
    if #available(iOS 26.0, *) {
      effectView.contentView.registerForTraitChanges([UITraitUserInterfaceStyle.self]) {
        [weak self] (_: UIView, _: UITraitCollection) in
        // Mount establishes the initial style. Later notifications describe
        // the start of a glass transition.
        guard let self, self.reportedInterfaceStyle != nil else { return }
        self.reportMaterialTrait()
      }
    }
  }

  func resetMaterialTrait() { reportedInterfaceStyle = nil }

  func reportMaterialTrait() {
    guard #available(iOS 26.0, *),
      let window = effectView.window,
      let materialStyle,
      let style = GlassChannelInterfaceStyle(effectView.contentView.traitCollection.userInterfaceStyle),
      let appearance = GlassChannelInterfaceStyle(window.traitCollection.userInterfaceStyle),
      style != reportedInterfaceStyle
    else { return }
    let initial = reportedInterfaceStyle == nil
    reportedInterfaceStyle = style
    onMaterialTrait?([
      GlassChannelKey.style: materialStyle.rawValue,
      GlassChannelKey.interfaceStyle: style.rawValue,
      GlassChannelKey.appearance: appearance.rawValue,
      GlassChannelKey.initial: initial,
      GlassChannelKey.eventMicros: Int64(Date().timeIntervalSince1970 * 1_000_000)
    ])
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
    if materialStyle != shape.style {
      resetMaterialTrait()
      materialStyle = shape.style
    }
    applyFrame(shape)
    applyCorners(shape)
    configurePressLight(shape)
    touchControl.isUserInteractionEnabled = shape.isTappable
    // Glass that owns no touches must not take them either, or it swallows
    // taps meant for a tappable element under it (it has no control).
    effectView.isUserInteractionEnabled = shape.isTappable
    clipView.isUserInteractionEnabled = shape.isTappable
    applyEffectIfChanged(shape)
  }

  // A separate Flutter overlay cannot follow the system's presentation
  // transform exactly. The control already lives inside the effect.
  private func configurePressLight(_ shape: GlassShapeConfiguration) {
    guard let values = shape.pressLight, shape.isInteractive else {
      pressLight?.removeFromSuperlayer()
      pressLight = nil
      return
    }
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    defer { CATransaction.commit() }
    let light = pressLight ?? CAGradientLayer()
    if pressLight == nil {
      light.type = .radial
      light.opacity = 0
      light.masksToBounds = true
      touchControl.layer.addSublayer(light)
      pressLight = light
    }
    let size = shape.frame.size
    let radius = max(size.width, size.height) * min(2, max(0.1, values[2]))
    let peak = min(1, max(0, values[0]))
    let edge = peak * min(1, max(0, values[1]))
    light.frame = CGRect(origin: .zero, size: size)
    light.cornerRadius = shape.cornerRadius
    light.startPoint = CGPoint(x: 0.5, y: 0.5)
    light.endPoint = CGPoint(
      x: 0.5 + radius / max(1, size.width), y: 0.5 + radius / max(1, size.height))
    light.colors = [
      UIColor.white.withAlphaComponent(peak).cgColor,
      UIColor.white.withAlphaComponent(edge).cgColor
    ]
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

#if compiler(>=6.0)
extension GlassLayerPlatformView: @preconcurrency FlutterPlatformView {}
#else
extension GlassLayerPlatformView: FlutterPlatformView {}
#endif

#if compiler(>=6.0)
extension GlassLayerViewFactory: @preconcurrency FlutterPlatformViewFactory {}
#else
extension GlassLayerViewFactory: FlutterPlatformViewFactory {}
#endif
