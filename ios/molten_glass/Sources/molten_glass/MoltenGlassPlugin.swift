@preconcurrency import Flutter
import UIKit

/// Registers the glass platform view and answers availability questions.
@MainActor
public final class MoltenGlassPlugin: NSObject {

  private let channel: FlutterMethodChannel

  private weak var messenger: FlutterBinaryMessenger?
  private let display = GlassDisplay()

  init(channel: FlutterMethodChannel, messenger: FlutterBinaryMessenger) {
    self.messenger = messenger
    self.channel = channel
    super.init()
    // Flutter reports Increase Contrast itself but not Reduce Transparency.
    NotificationCenter.default.addObserver(
      self,
      selector: #selector(accessibilitySettingsChanged),
      name: UIAccessibility.reduceTransparencyStatusDidChangeNotification,
      object: nil
    )
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  public static func register(with registrar: FlutterPluginRegistrar) {
    let factory = GlassLayerViewFactory(messenger: registrar.messenger())
    registrar.register(factory, withId: GlassChannelName.viewType)

    let channel = FlutterMethodChannel(name: GlassChannelName.plugin, binaryMessenger: registrar.messenger())
    let plugin = MoltenGlassPlugin(channel: channel, messenger: registrar.messenger())
    registrar.addMethodCallDelegate(plugin, channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case GlassPresentationMethod.waitForDisplay:
      display.wait(messenger: messenger, result: result)
    case GlassChannelMethod.isGlassEffectAvailable:
      result(GlassEffectAvailability.isGlassEffectAvailable)
    case GlassChannelMethod.accessibilitySettings:
      result(Self.currentAccessibilitySettings())
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  @objc private func accessibilitySettingsChanged() {
    channel.invokeMethod(GlassChannelMethod.accessibilityChanged, arguments: Self.currentAccessibilitySettings())
  }

  // Plugin calls and accessibility notifications both arrive on the main
  // thread.
  private static func currentAccessibilitySettings() -> [String: Any] {
    let reduceTransparency = UIAccessibility.isReduceTransparencyEnabled
    return [GlassChannelKey.reduceTransparency: reduceTransparency]
  }
}

/// Whether `UIGlassEffect` can be used: the app must be built with the iOS 26
/// SDK (Swift 6.2, Xcode 26) and run on iOS 26 or later.
enum GlassEffectAvailability {
  static var isGlassEffectAvailable: Bool {
    #if compiler(>=6.2)
      if #available(iOS 26.0, *) {
        return true
      }
    #endif
    return false
  }
}

@MainActor
private final class GlassDisplay {
  private var observation: NSKeyValueObservation?
  private var replies: [FlutterResult] = []

  // Flutter 3.32 has no registrar.viewController. Match the engine even
  // when a scene hosts multiple Flutter controllers or a native container.
  private func host(in controller: UIViewController, messenger: FlutterBinaryMessenger) -> FlutterViewController? {
    if let flutter = controller as? FlutterViewController,
      flutter.binaryMessenger === messenger {
      return flutter
    }
    if let presented = controller.presentedViewController,
      let match = host(in: presented, messenger: messenger) {
      return match
    }
    for child in controller.children {
      if let match = host(in: child, messenger: messenger) { return match }
    }
    return nil
  }

  func wait(messenger: FlutterBinaryMessenger?, result: @escaping FlutterResult) {
    guard let messenger else { return result(nil) }
    let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
      .flatMap { $0.windows }
    for window in windows {
      guard let root = window.rootViewController,
        let controller = host(in: root, messenger: messenger) else { continue }
      if controller.isDisplayingFlutterUI { return result(nil) }
      replies.append(result)
      // The embedder announces this after removing its launch cover.
      // Don't take over the application's single render callback.
      observation = controller.observe(\.isDisplayingFlutterUI, options: [.new]) {
        [weak self] _, change in
        guard change.newValue ?? false else { return }
        MainActor.assumeIsolated { self?.finish() }
      }
      return
    }
    // A custom host may not expose its controller in the window hierarchy.
    // Dart has already received the engine's raster report in that case.
    result(nil)
  }

  private func finish() {
    observation = nil
    let pending = replies
    replies.removeAll()
    for reply in pending { reply(nil) }
  }
}

#if compiler(>=6.0)
extension MoltenGlassPlugin: @preconcurrency FlutterPlugin {}
#else
extension MoltenGlassPlugin: FlutterPlugin {}
#endif
