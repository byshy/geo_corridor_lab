package com.f2fk.geo_corridor_lab

import android.app.ActivityManager
import android.app.usage.UsageStatsManager
import android.content.Intent
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.time.Instant
import java.time.ZoneId

/** Tells what in the phone can keep the app from working in the background. */
class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lab/device")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "snapshot" -> result.success(snapshot())
                    "batterySettings" -> {
                        startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun snapshot(): Map<String, Any?> {
        val power = getSystemService(PowerManager::class.java)
        val activity = getSystemService(ActivityManager::class.java)
        return mapOf(
            "phone" to "${Build.MANUFACTURER} ${Build.MODEL}",
            "system" to "Android ${Build.VERSION.RELEASE} (SDK ${Build.VERSION.SDK_INT}) ${Build.DISPLAY}",
            "batteryUnrestricted" to power.isIgnoringBatteryOptimizations(packageName),
            "powerSave" to power.isPowerSaveMode,
            "backgroundRestricted" to activity.isBackgroundRestricted,
            "standbyBucket" to getSystemService(UsageStatsManager::class.java).appStandbyBucket,
            "lastExits" to lastExits(activity),
        )
    }

    /** Why the app's process ended before: killed by the system, crashed, Force stop... */
    private fun lastExits(activity: ActivityManager): List<String> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return emptyList()
        return activity.getHistoricalProcessExitReasons(packageName, 0, 10).map {
            val time = Instant.ofEpochMilli(it.timestamp).atZone(ZoneId.systemDefault()).toLocalDateTime()
            "$time reason=${it.reason} (${REASONS[it.reason] ?: "?"}) status=${it.status} " +
                "importance=${it.importance} ${it.description ?: ""}"
        }
    }

    private companion object {
        val REASONS = mapOf(
            1 to "exited itself", 2 to "signal", 3 to "low memory", 4 to "crash", 5 to "native crash",
            6 to "not responding", 7 to "failed to start", 8 to "permission changed",
            9 to "used too much", 10 to "user request or Force stop", 11 to "user stopped",
            12 to "dependency died", 13 to "other, by the system", 14 to "frozen",
            15 to "package state changed", 16 to "package updated",
        )
    }
}
