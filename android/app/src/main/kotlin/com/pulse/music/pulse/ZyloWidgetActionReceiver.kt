package com.pulse.music.pulse

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.view.KeyEvent
import com.ryanheise.audioservice.MediaButtonReceiver

/**
 * Handles Prev / Play-Pause / Next taps from Zylo's Android Home Screen widgets.
 * Dispatches standard media button events straight to audio_service's
 * MediaButtonReceiver so playback responds even while Zylo is in the background.
 */
class ZyloWidgetActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val prefs = context.getSharedPreferences(ZyloWidgetBridge.PREFS_NAME, Context.MODE_PRIVATE)
        val hasTrack = !prefs.getString(ZyloWidgetBridge.KEY_TITLE, "").isNullOrBlank()

        val keyCode = when (intent.action) {
            ZyloWidgetBridge.ACTION_PLAY_PAUSE -> {
                if (!hasTrack) {
                    val launch = Intent(context, MainActivity::class.java).apply {
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                    }
                    context.startActivity(launch)
                    return
                }
                val wasPlaying = prefs.getBoolean(ZyloWidgetBridge.KEY_IS_PLAYING, false)
                prefs.edit().putBoolean(ZyloWidgetBridge.KEY_IS_PLAYING, !wasPlaying).apply()
                ZyloWidgetBridge.refreshAllWidgets(context)
                KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE
            }
            ZyloWidgetBridge.ACTION_NEXT -> KeyEvent.KEYCODE_MEDIA_NEXT
            ZyloWidgetBridge.ACTION_PREVIOUS -> KeyEvent.KEYCODE_MEDIA_PREVIOUS
            else -> return
        }

        val now = System.currentTimeMillis()
        for (evAction in intArrayOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            val mediaIntent = Intent(Intent.ACTION_MEDIA_BUTTON).apply {
                setClass(context, MediaButtonReceiver::class.java)
                putExtra(Intent.EXTRA_KEY_EVENT, KeyEvent(now, now, evAction, keyCode, 0))
            }
            try {
                context.sendBroadcast(mediaIntent)
            } catch (_: Throwable) {}
        }
    }
}
