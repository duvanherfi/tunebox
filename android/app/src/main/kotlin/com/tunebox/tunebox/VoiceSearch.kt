package com.tunebox.tunebox

import android.app.SearchManager
import android.content.Intent
import android.provider.MediaStore
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/**
 * "Play X on TuneBox" said to the phone's Assistant.
 *
 * With a media session already alive the Assistant calls `playFromSearch` on
 * it directly, and audio_service hands that to Dart. With the app closed there
 * is no session to call, so the Assistant starts the activity with
 * [MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH] instead — and that intent
 * is also how it learns this app can be asked at all.
 *
 * The intent arrives before Dart has built the player, so the first one is
 * held until Dart asks for it ("take"); later ones, while the app is open, are
 * pushed straight through.
 */
object VoiceSearch {
    const val CHANNEL = "com.tunebox.tunebox/voice_search"

    private var channel: MethodChannel? = null
    private var pending: Map<String, Any?>? = null
    private var ready = false

    fun bind(messenger: BinaryMessenger) {
        val channel = MethodChannel(messenger, CHANNEL)
        this.channel = channel
        channel.setMethodCallHandler { call, result ->
            if (call.method != "take") return@setMethodCallHandler result.notImplemented()
            ready = true
            result.success(pending)
            pending = null
        }
    }

    fun receive(intent: Intent?) {
        if (intent?.action != MediaStore.INTENT_ACTION_MEDIA_PLAY_FROM_SEARCH) return
        val extras = intent.extras
        // Only the strings: focus, artist, album, title, playlist are all
        // strings, and anything else would not cross the channel anyway.
        @Suppress("DEPRECATION")
        val strings = extras?.keySet()
            ?.mapNotNull { key -> (extras.get(key) as? String)?.let { key to it } }
            ?.toMap()
            .orEmpty()
        val request = mapOf(
            "query" to (intent.getStringExtra(SearchManager.QUERY) ?: ""),
            "extras" to strings,
        )
        // The activity can be recreated with the same intent; played twice, a
        // rotation would restart the queue.
        intent.action = null

        val channel = channel
        if (ready && channel != null) {
            channel.invokeMethod("search", request)
        } else {
            pending = request
        }
    }
}
