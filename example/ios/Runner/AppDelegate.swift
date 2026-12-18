import Flutter
import UIKit

/// The channel the Dart side reads its launch environment from; the Dart
/// side (`lib/launch_environment.dart`) declares the same names.
private enum LaunchEnvironmentChannel {
  static let name = "molten_glass_example/launch_environment"
  static let readMethod = "read"
  /// The example's starting state can be set from outside (simctl launch,
  /// XCUITest launchEnvironment) with variables of this prefix.
  static let variablePrefix = "MOLTEN_GLASS_"
  static let registrarName = "LaunchEnvironment"
}

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registerLaunchEnvironmentChannel(engineBridge.pluginRegistry)
  }

  // Dart's Platform.environment doesn't see variables passed by
  // `simctl launch` (SIMCTL_CHILD_*) on the iOS simulator; the native
  // process environment does, so the example asks for them here.
  private func registerLaunchEnvironmentChannel(_ registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: LaunchEnvironmentChannel.registrarName) else {
      return
    }
    let channel = FlutterMethodChannel(
      name: LaunchEnvironmentChannel.name,
      binaryMessenger: registrar.messenger()
    )
    channel.setMethodCallHandler { call, result in
      guard call.method == LaunchEnvironmentChannel.readMethod else {
        result(FlutterMethodNotImplemented)
        return
      }
      let variables = ProcessInfo.processInfo.environment.filter {
        $0.key.hasPrefix(LaunchEnvironmentChannel.variablePrefix)
      }
      result(variables)
    }
  }
}
