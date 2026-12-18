package dev.moltenglass.molten_glass_example

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * The channel the Dart side reads its launch environment from; the Dart side
 * (`lib/launch_environment.dart`) declares the same names.
 */
private object LaunchEnvironmentChannel {
    const val NAME = "molten_glass_example/launch_environment"
    const val READ_METHOD = "read"

    /** Only the extras with this prefix are passed to the app. */
    const val VARIABLE_PREFIX = "MOLTEN_GLASS_"
}

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, LaunchEnvironmentChannel.NAME)
            .setMethodCallHandler { call, result ->
                if (call.method == LaunchEnvironmentChannel.READ_METHOD) {
                    result.success(launchVariables())
                } else {
                    result.notImplemented()
                }
            }
    }

    // Android starts an app without an environment from outside, so the
    // variables arrive as text extras: `am start -n ... --es NAME VALUE`.
    private fun launchVariables(): Map<String, String> {
        val extras = intent.extras ?: return emptyMap()
        return extras.keySet()
            .filter { it.startsWith(LaunchEnvironmentChannel.VARIABLE_PREFIX) }
            .mapNotNull { name -> extras.getString(name)?.let { name to it } }
            .toMap()
    }
}
