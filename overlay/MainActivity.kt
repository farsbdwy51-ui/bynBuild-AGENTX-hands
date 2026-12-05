package com.example.agentx_hands

import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "agentx/phone"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "serviceOn" -> result.success(AgentAccessibilityService.instance != null)
                    "openSettings" -> {
                        try {
                            val intent = Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS)
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }
                    "getScreen" -> {
                        val service = AgentAccessibilityService.instance
                        if (service == null) {
                            result.error("NO_SERVICE", "service off", null)
                        } else {
                            try {
                                result.success(service.screenJson())
                            } catch (e: Exception) {
                                result.error("SCREEN_FAILED", e.message, null)
                            }
                        }
                    }
                    "perform" -> {
                        val service = AgentAccessibilityService.instance
                        val arg = call.arguments as? String
                        if (service == null || arg == null) {
                            result.success(false)
                        } else {
                            val ok = try {
                                service.perform(arg)
                            } catch (e: Exception) {
                                false
                            }
                            result.success(ok)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
