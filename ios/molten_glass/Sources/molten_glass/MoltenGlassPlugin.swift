import Flutter
import UIKit

/// Registers the glass platform view and answers availability questions.
public final class MoltenGlassPlugin: NSObject, FlutterPlugin {

  private let channel: FlutterMethodChannel

  init(channel: FlutterMethodChannel) {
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
    registrar.addMethodCallDelegate(MoltenGlassPlugin(channel: channel), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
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
    let reduceTransparency = MainActor.assumeIsolated {
      UIAccessibility.isReduceTransparencyEnabled
    }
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
