package com.tunebox.tunebox

import android.content.Context
import android.util.Log
import com.google.android.gms.cast.Cast
import com.google.android.gms.cast.CastDevice
import com.google.android.gms.cast.framework.CastContext
import com.google.android.gms.cast.framework.CastSession
import com.google.android.gms.cast.framework.SessionManagerListener
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

/**
 * What the Cast receiver and the speaker say back to the phone that
 * flutter_chrome_cast does not pass along.
 *
 * * **Queue jumps.** The receiver holds one track; the queue is here. When the
 *   Assistant on a smart speaker is asked for the next song, the receiver
 *   forwards the jump on [NAMESPACE] and it is handed to Dart.
 * * **Speaker volume.** Changed by voice or on the device itself, it has to
 *   reach the media session so the phone's volume keys start from the right
 *   level. The plugin only reports it when the session itself changes.
 *
 * Process-wide: the session outlives the activity, and every new activity
 * just points [channel] at the (cached) engine again.
 */
object CastControl {
    const val CHANNEL = "com.tunebox.tunebox/cast_control"
    const val NAMESPACE = "urn:x-cast:com.tunebox.control"
    private const val TAG = "CastControl"

    private var channel: MethodChannel? = null
    private var attached = false
    private var session: CastSession? = null

    fun bind(messenger: BinaryMessenger, context: Context) {
        val channel = MethodChannel(messenger, CHANNEL)
        this.channel = channel
        channel.setMethodCallHandler { call, result -> handle(context, call, result) }
    }

    private fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // Called by Dart once it has configured the shared CastContext:
            // asking for it before that would build one with no receiver id.
            "attach" -> {
                attach(context.applicationContext)
                result.success(null)
            }
            "setVolume" -> {
                val level = (call.arguments as Number).toDouble().coerceIn(0.0, 1.0)
                try {
                    session?.volume = level
                } catch (error: Exception) {
                    Log.w(TAG, "setVolume failed", error)
                }
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun attach(context: Context) {
        if (attached) return
        val manager = CastContext.getSharedInstance(context).sessionManager
        manager.addSessionManagerListener(listener, CastSession::class.java)
        attached = true
        // A session restored before Dart was ready (the app reopened while
        // casting) never reports a start.
        manager.currentCastSession?.takeIf { it.isConnected }?.let(::follow)
    }

    private fun follow(next: CastSession) {
        if (session === next) return
        forget()
        session = next
        try {
            next.setMessageReceivedCallbacks(NAMESPACE, messages)
        } catch (error: Exception) {
            Log.w(TAG, "could not listen on $NAMESPACE", error)
        }
        next.addCastListener(volume)
        reportVolume()
    }

    private fun forget() {
        val old = session ?: return
        session = null
        try {
            old.removeMessageReceivedCallbacks(NAMESPACE)
        } catch (_: Exception) {
            // Already gone with the session.
        }
        old.removeCastListener(volume)
    }

    private fun reportVolume() {
        val level = session?.volume ?: return
        channel?.invokeMethod("volume", level)
    }

    private val messages = Cast.MessageReceivedCallback { _: CastDevice, namespace: String, message: String ->
        if (namespace != NAMESPACE) return@MessageReceivedCallback
        val type = try {
            JSONObject(message).optString("type")
        } catch (_: Exception) {
            return@MessageReceivedCallback
        }
        if (type == "next" || type == "previous") channel?.invokeMethod("command", type)
    }

    private val volume = object : Cast.Listener() {
        override fun onVolumeChanged() = reportVolume()
    }

    private val listener = object : SessionManagerListener<CastSession> {
        override fun onSessionStarted(session: CastSession, sessionId: String) = follow(session)
        override fun onSessionResumed(session: CastSession, wasSuspended: Boolean) = follow(session)
        override fun onSessionEnded(session: CastSession, error: Int) = forget()
        override fun onSessionSuspended(session: CastSession, reason: Int) {}
        override fun onSessionStarting(session: CastSession) {}
        override fun onSessionStartFailed(session: CastSession, error: Int) {}
        override fun onSessionEnding(session: CastSession) {}
        override fun onSessionResuming(session: CastSession, sessionId: String) {}
        override fun onSessionResumeFailed(session: CastSession, error: Int) {}
    }
}
