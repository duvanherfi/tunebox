package com.tunebox.tunebox

import android.content.Context
import android.net.wifi.WifiManager
import android.os.PowerManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * CPU and Wi-Fi locks held while a Cast receiver reads the track from this
 * phone, and while local playback streams. Nothing plays locally during a Cast
 * session, and ExoPlayer runs with its wake mode off, so without these Android
 * lets the radio doze with the screen off and the audio stalls mid-track.
 *
 * Held per holder ("cast", "playback") so one letting go never releases the
 * locks out from under the other. Process-wide rather than per activity: the
 * session outlives the UI.
 */
object CastLocks {
    const val CHANNEL = "com.tunebox.tunebox/cast_locks"

    private var cpu: PowerManager.WakeLock? = null
    private var wifi: WifiManager.WifiLock? = null
    private val holders = mutableSetOf<String>()

    fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "acquire" -> {
                holders.add(call.arguments as? String ?: "cast")
                acquire(context.applicationContext)
                result.success(null)
            }
            "release" -> {
                holders.remove(call.arguments as? String ?: "cast")
                if (holders.isEmpty()) release()
                result.success(null)
            }
            "session" -> {
                val context = context.applicationContext
                if (call.arguments == true) CastKeepAlive.start(context) else CastKeepAlive.stop(context)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    @Suppress("DEPRECATION")
    private fun acquire(context: Context) {
        if (cpu == null) {
            val power = context.getSystemService(Context.POWER_SERVICE) as PowerManager
            cpu = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "tunebox:stream").apply {
                setReferenceCounted(false)
                acquire()
            }
        }
        if (wifi == null) {
            val manager = context.getSystemService(Context.WIFI_SERVICE) as WifiManager
            // HIGH_PERF is deprecated in favour of LOW_LATENCY, but LOW_LATENCY
            // only applies while the app is in the foreground — exactly when
            // the lock is not needed.
            wifi = manager.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "tunebox:stream").apply {
                setReferenceCounted(false)
                acquire()
            }
        }
    }

    private fun release() {
        cpu?.takeIf { it.isHeld }?.release()
        cpu = null
        wifi?.takeIf { it.isHeld }?.release()
        wifi = null
    }
}
