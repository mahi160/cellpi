package dev.cellpi.device_lock

import android.app.KeyguardManager
import android.widget.Toast
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodChannel

// A plugin, not an activity channel: notification actions run in a background engine.
class DeviceLockPlugin : FlutterPlugin {
    private var channel: MethodChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        channel = MethodChannel(binding.binaryMessenger, "dev.cellpi/device_lock").apply {
            setMethodCallHandler { call, result ->
                if (call.method != "blockIfLocked") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val locked = context.getSystemService(KeyguardManager::class.java).isDeviceLocked
                if (locked) {
                    Toast.makeText(context, "Unlock your phone to answer", Toast.LENGTH_LONG).show()
                }
                result.success(locked)
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel?.setMethodCallHandler(null)
        channel = null
    }
}
