package com.example.weather_gpt

import android.content.ComponentName
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val channelName = "com.example.weather_gpt/app_icon"

    private val aliasMap = mapOf(
        "default" to "LauncherDefault",
        "partly_cloudy" to "LauncherPartlyCloudy",
        "sunny" to "LauncherSunny",
        "overcast" to "LauncherOvercast",
        "rainy" to "LauncherRainy",
        "thunderstorm" to "LauncherThunderstorm",
        "snowfall" to "LauncherSnowfall",
        "foggy" to "LauncherFoggy",
        "windy" to "LauncherWindy",
        "clear_night" to "LauncherClearNight",
        "rainy_night" to "LauncherRainyNight",
        "heatwave" to "LauncherHeatwave",
        "sunset" to "LauncherSunset",
    )

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "isSupported" -> result.success(true)
                    "getCurrentIcon" -> result.success(getCurrentIconKey())
                    "setIcon" -> {
                        val iconKey = call.argument<String>("iconKey")
                        if (iconKey == null || !aliasMap.containsKey(iconKey)) {
                            result.error(
                                "INVALID_ICON",
                                "Unsupported icon key: $iconKey",
                                null,
                            )
                        } else {
                            try {
                                result.success(switchLauncherIcon(iconKey))
                            } catch (e: Exception) {
                                result.error("SWITCH_FAILED", e.message, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun componentFor(aliasSuffix: String): ComponentName {
        return ComponentName(packageName, "$packageName.$aliasSuffix")
    }

    private fun getCurrentIconKey(): String {
        val pm = packageManager
        for ((key, aliasSuffix) in aliasMap) {
            val state = pm.getComponentEnabledSetting(componentFor(aliasSuffix))
            if (state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED) {
                return key
            }
        }
        return "default"
    }

    private fun switchLauncherIcon(targetKey: String): Boolean {
        val pm = packageManager
        val targetAlias = aliasMap[targetKey] ?: return false
        val targetComponent = componentFor(targetAlias)
        val currentKey = getCurrentIconKey()
        if (currentKey == targetKey) return false

        // Enable target FIRST so the launcher never sees zero enabled aliases.
        pm.setComponentEnabledSetting(
            targetComponent,
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
            PackageManager.DONT_KILL_APP,
        )

        for ((key, aliasSuffix) in aliasMap) {
            if (key == targetKey) continue
            val component = componentFor(aliasSuffix)
            val state = pm.getComponentEnabledSetting(component)
            if (state != PackageManager.COMPONENT_ENABLED_STATE_DISABLED) {
                pm.setComponentEnabledSetting(
                    component,
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP,
                )
            }
        }
        return true
    }
}
