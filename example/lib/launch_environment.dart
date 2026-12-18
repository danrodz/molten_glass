import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'launch_environment_stub.dart'
    if (dart.library.io) 'launch_environment_io.dart';

/// The channel the iOS runner answers with its launch environment. The
/// runner (`ios/Runner/AppDelegate.swift`) declares the same names.
abstract final class LaunchEnvironmentChannel {
  static const String name = 'molten_glass_example/launch_environment';
  static const String readMethod = 'read';

  /// Only variables with this prefix are passed to the app.
  static const String variablePrefix = 'MOLTEN_GLASS_';
}

/// The variables the example reads, and their values.
abstract final class LaunchVariable {
  /// `imitation` forces the Flutter imitation from the first frame.
  static const String renderMode = 'MOLTEN_GLASS_RENDER_MODE';

  /// `checks` starts on the checks screen.
  static const String startScreen = 'MOLTEN_GLASS_START_SCREEN';

  /// `true` starts with the demo's group merged.
  static const String merged = 'MOLTEN_GLASS_MERGED';

  /// `1` turns the semantics tree on from the start (iOS UI tests).
  static const String uiTest = 'MOLTEN_GLASS_UI_TEST';

  /// Value of [renderMode] for the imitation.
  static const String imitationRenderMode = 'imitation';

  /// Value of [startScreen] for the checks screen.
  static const String checksScreen = 'checks';

  /// Value of [startScreen] for the refraction probe page.
  static const String refractionProbeScreen = 'refraction';

  /// Value of [startScreen] for the calm-background screen.
  static const String calmScreen = 'calm';

  /// Value of the boolean variables when on.
  static const String trueValue = 'true';

  /// Value of [uiTest] when on.
  static const String uiTestOn = '1';
}

/// Variables that set the example's starting state from outside: a script
/// launching it with `simctl launch`, the iOS UI tests (XCUITest
/// `launchEnvironment`) or the web page's query. Loaded once, before
/// `runApp`.
abstract final class LaunchEnvironment {
  static Map<String, String> _values = const <String, String>{};

  /// Reads the variables: from the iOS runner on iOS (Dart's own
  /// `Platform.environment` doesn't see what simctl passes there), from the
  /// page's query parameters on the web (`?MOLTEN_GLASS_START_SCREEN=…`),
  /// and from the process environment elsewhere.
  static Future<void> load() async {
    if (kIsWeb) {
      _values = _withPrefix(Uri.base.queryParameters);
      return;
    }
    if (defaultTargetPlatform != TargetPlatform.iOS) {
      _values = _withPrefix(readProcessEnvironment());
      return;
    }
    const MethodChannel channel = MethodChannel(LaunchEnvironmentChannel.name);
    try {
      final Map<Object?, Object?>? values = await channel
          .invokeMethod<Map<Object?, Object?>>(
            LaunchEnvironmentChannel.readMethod,
          );
      _values = <String, String>{
        for (final MapEntry<Object?, Object?> entry
            in (values ?? const <Object?, Object?>{}).entries)
          if (entry.key is String && entry.value is String)
            entry.key! as String: entry.value! as String,
      };
    } on MissingPluginException {
      _values = const <String, String>{};
    }
  }

  static Map<String, String> _withPrefix(Map<String, String> values) {
    return <String, String>{
      for (final MapEntry<String, String> entry in values.entries)
        if (entry.key.startsWith(LaunchEnvironmentChannel.variablePrefix))
          entry.key: entry.value,
    };
  }

  /// The value of [name], or null.
  static String? value(String name) => _values[name];
}
