package com.pulse.music.pulse

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.PorterDuff
import android.graphics.PorterDuffXfermode
import android.graphics.Rect
import android.graphics.RectF
import android.os.Build
import android.view.View
import android.widget.RemoteViews
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Native Android bridge managing Zylo's Compact (4x1) and Card (4x2) Home Screen
 * AppWidgets with background artwork caching and rounded-corner rendering.
 */
class ZyloWidgetBridge(private val context: Context) : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "com.zylo.music/widget"
        const val PREFS_NAME = "zylo_widget_prefs"

        const val KEY_TITLE = "title"
        const val KEY_ARTIST = "artist"
        const val KEY_ALBUM = "album"
        const val KEY_ART_URL = "art_url"
        const val KEY_ART_SOURCE = "art_source"
        const val KEY_IS_PLAYING = "is_playing"
        const val KEY_POSITION_MS = "position_ms"
        const val KEY_DURATION_MS = "duration_ms"

        const val ACTION_PLAY_PAUSE = "com.pulse.music.pulse.WIDGET_PLAY_PAUSE"
        const val ACTION_NEXT = "com.pulse.music.pulse.WIDGET_NEXT"
        const val ACTION_PREVIOUS = "com.pulse.music.pulse.WIDGET_PREVIOUS"

        private const val ART_CACHE_FILE = "zylo_widget_art.jpg"
        private val artExecutor = Executors.newSingleThreadExecutor()

        fun refreshAllWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val miniIds = manager.getAppWidgetIds(
                ComponentName(context, ZyloMiniWidgetProvider::class.java)
            )
            if (miniIds.isNotEmpty()) {
                val views = buildMiniViews(context)
                for (id in miniIds) {
                    manager.updateAppWidget(id, views)
                }
            }

            val cardIds = manager.getAppWidgetIds(
                ComponentName(context, ZyloCardWidgetProvider::class.java)
            )
            if (cardIds.isNotEmpty()) {
                val views = buildCardViews(context)
                for (id in cardIds) {
                    manager.updateAppWidget(id, views)
                }
            }
        }

        private fun getArtFile(context: Context): File = File(context.filesDir, ART_CACHE_FILE)

        private fun loadRoundedArt(context: Context, cornerPx: Float): Bitmap? {
            val file = getArtFile(context)
            if (!file.exists() || file.length() < 128) return null
            return try {
                val opts = BitmapFactory.Options().apply { inPreferredConfig = Bitmap.Config.ARGB_8888 }
                val raw = BitmapFactory.decodeFile(file.absolutePath, opts) ?: return null
                val size = 256
                val cropped = cropCenterSquare(raw, size)
                if (cropped !== raw) raw.recycle()
                val rounded = roundCorners(cropped, cornerPx)
                if (rounded !== cropped) cropped.recycle()
                rounded
            } catch (_: Throwable) {
                null
            }
        }

        private fun cropCenterSquare(src: Bitmap, targetSize: Int): Bitmap {
            val side = minOf(src.width, src.height)
            val x = (src.width - side) / 2
            val y = (src.height - side) / 2
            val square = Bitmap.createBitmap(src, x, y, side, side)
            val scaled = Bitmap.createScaledBitmap(square, targetSize, targetSize, true)
            if (scaled !== square && square !== src) square.recycle()
            return scaled
        }

        private fun roundCorners(src: Bitmap, radius: Float): Bitmap {
            val out = Bitmap.createBitmap(src.width, src.height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(out)
            val paint = Paint(Paint.ANTI_ALIAS_FLAG)
            val rect = Rect(0, 0, src.width, src.height)
            val rectF = RectF(rect)
            canvas.drawARGB(0, 0, 0, 0)
            canvas.drawRoundRect(rectF, radius, radius, paint)
            paint.xfermode = PorterDuffXfermode(PorterDuff.Mode.SRC_IN)
            canvas.drawBitmap(src, rect, rect, paint)
            return out
        }

        private fun openAppIntent(context: Context): PendingIntent {
            val launch = Intent(context, MainActivity::class.java).apply {
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
                putExtra("open_now_playing", true)
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
            return PendingIntent.getActivity(context, 100, launch, flags)
        }

        private fun actionIntent(context: Context, action: String, reqCode: Int): PendingIntent {
            val intent = Intent(context, ZyloWidgetActionReceiver::class.java).apply {
                this.action = action
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0
            return PendingIntent.getBroadcast(context, reqCode, intent, flags)
        }

        fun buildMiniViews(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val title = prefs.getString(KEY_TITLE, "")?.takeIf { it.isNotBlank() } ?: "Zylo Music"
            val artist = prefs.getString(KEY_ARTIST, "")?.takeIf { it.isNotBlank() } ?: "Tap to listen"
            val isPlaying = prefs.getBoolean(KEY_IS_PLAYING, false)

            val views = RemoteViews(context.packageName, R.layout.widget_zylo_mini)
            views.setTextViewText(R.id.widget_mini_title, title)
            views.setTextViewText(R.id.widget_mini_artist, artist)
            views.setImageViewResource(
                R.id.widget_mini_play,
                if (isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play
            )

            val art = loadRoundedArt(context, 28f)
            if (art != null) {
                views.setImageViewBitmap(R.id.widget_mini_art, art)
            } else {
                views.setImageViewResource(R.id.widget_mini_art, R.drawable.widget_art_placeholder)
            }

            val openPi = openAppIntent(context)
            views.setOnClickPendingIntent(R.id.widget_mini_root, openPi)
            views.setOnClickPendingIntent(R.id.widget_mini_art, openPi)
            views.setOnClickPendingIntent(R.id.widget_mini_text_wrap, openPi)
            views.setOnClickPendingIntent(
                R.id.widget_mini_prev,
                actionIntent(context, ACTION_PREVIOUS, 201)
            )
            views.setOnClickPendingIntent(
                R.id.widget_mini_play,
                actionIntent(context, ACTION_PLAY_PAUSE, 202)
            )
            views.setOnClickPendingIntent(
                R.id.widget_mini_next,
                actionIntent(context, ACTION_NEXT, 203)
            )
            return views
        }

        fun buildCardViews(context: Context): RemoteViews {
            val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            val title = prefs.getString(KEY_TITLE, "")?.takeIf { it.isNotBlank() } ?: "Zylo Music"
            val artist = prefs.getString(KEY_ARTIST, "")?.takeIf { it.isNotBlank() } ?: "Pick a song to play"
            val album = prefs.getString(KEY_ALBUM, "")?.takeIf { it.isNotBlank() } ?: "Personal Player"
            val isPlaying = prefs.getBoolean(KEY_IS_PLAYING, false)
            val posMs = prefs.getLong(KEY_POSITION_MS, 0L)
            val durMs = prefs.getLong(KEY_DURATION_MS, 0L)

            val views = RemoteViews(context.packageName, R.layout.widget_zylo_card)
            views.setTextViewText(R.id.widget_card_title, title)
            views.setTextViewText(R.id.widget_card_artist, artist)
            views.setTextViewText(R.id.widget_card_badge, if (isPlaying) "ZYLO • PLAYING" else "ZYLO • PAUSED")
            views.setImageViewResource(
                R.id.widget_card_dot,
                if (isPlaying) R.drawable.widget_status_dot_playing else R.drawable.widget_status_dot_paused
            )
            views.setImageViewResource(
                R.id.widget_card_play,
                if (isPlaying) R.drawable.ic_widget_pause else R.drawable.ic_widget_play
            )

            if (durMs > 0L) {
                val pct = ((posMs.coerceIn(0L, durMs) * 1000L) / durMs).toInt()
                views.setProgressBar(R.id.widget_card_progress, 1000, pct, false)
                views.setViewVisibility(R.id.widget_card_progress, View.VISIBLE)
                views.setTextViewText(R.id.widget_card_album, album)
            } else {
                views.setProgressBar(R.id.widget_card_progress, 1000, 0, false)
                views.setTextViewText(R.id.widget_card_album, "Tap to start listening")
            }

            val art = loadRoundedArt(context, 36f)
            if (art != null) {
                views.setImageViewBitmap(R.id.widget_card_art, art)
            } else {
                views.setImageViewResource(R.id.widget_card_art, R.drawable.widget_art_placeholder)
            }

            val openPi = openAppIntent(context)
            views.setOnClickPendingIntent(R.id.widget_card_root, openPi)
            views.setOnClickPendingIntent(R.id.widget_card_art, openPi)
            views.setOnClickPendingIntent(R.id.widget_card_meta, openPi)
            views.setOnClickPendingIntent(
                R.id.widget_card_prev,
                actionIntent(context, ACTION_PREVIOUS, 301)
            )
            views.setOnClickPendingIntent(
                R.id.widget_card_play,
                actionIntent(context, ACTION_PLAY_PAUSE, 302)
            )
            views.setOnClickPendingIntent(
                R.id.widget_card_next,
                actionIntent(context, ACTION_NEXT, 303)
            )
            return views
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "updateWidget" -> {
                val args = call.arguments as? Map<*, *>
                if (args == null) {
                    result.success(false)
                    return
                }
                val title = (args["title"] as? String).orEmpty()
                val artist = (args["artist"] as? String).orEmpty()
                val album = (args["album"] as? String).orEmpty()
                val artUrl = (args["artUrl"] as? String).orEmpty()
                val artFilePath = (args["artFilePath"] as? String).orEmpty()
                val isPlaying = (args["isPlaying"] as? Boolean) ?: false
                val positionMs = (args["positionMs"] as? Number)?.toLong() ?: 0L
                val durationMs = (args["durationMs"] as? Number)?.toLong() ?: 0L

                val prefs = context.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                val prevSource = prefs.getString(KEY_ART_SOURCE, "").orEmpty()
                val nextSource = if (artFilePath.isNotEmpty()) "file:$artFilePath" else artUrl

                prefs.edit()
                    .putString(KEY_TITLE, title)
                    .putString(KEY_ARTIST, artist)
                    .putString(KEY_ALBUM, album)
                    .putString(KEY_ART_URL, artUrl)
                    .putBoolean(KEY_IS_PLAYING, isPlaying)
                    .putLong(KEY_POSITION_MS, positionMs)
                    .putLong(KEY_DURATION_MS, durationMs)
                    .apply()

                refreshAllWidgets(context)

                if (nextSource != prevSource) {
                    if (nextSource.isEmpty()) {
                        try { getArtFile(context).delete() } catch (_: Throwable) {}
                        prefs.edit().putString(KEY_ART_SOURCE, "").apply()
                        refreshAllWidgets(context)
                    } else {
                        artExecutor.execute {
                            val ok = fetchAndCacheArt(artFilePath, artUrl)
                            if (ok) {
                                prefs.edit().putString(KEY_ART_SOURCE, nextSource).apply()
                                refreshAllWidgets(context)
                            }
                        }
                    }
                }
                result.success(true)
            }
            "getPendingAction" -> result.success(null)
            else -> result.notImplemented()
        }
    }

    private fun fetchAndCacheArt(filePath: String, artUrl: String): Boolean {
        return try {
            val outFile = getArtFile(context)
            if (filePath.isNotEmpty()) {
                val src = File(filePath)
                if (src.exists() && src.length() > 128) {
                    src.copyTo(outFile, overwrite = true)
                    return true
                }
            }
            if (artUrl.startsWith("http://") || artUrl.startsWith("https://")) {
                val conn = (URL(artUrl).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 5000
                    readTimeout = 7000
                    instanceFollowRedirects = true
                    setRequestProperty("User-Agent", "ZyloAndroidWidget/2.1")
                }
                conn.inputStream.use { input ->
                    val tmp = File(context.filesDir, "$ART_CACHE_FILE.tmp")
                    FileOutputStream(tmp).use { output ->
                        input.copyTo(output)
                    }
                    if (tmp.length() > 128) {
                        tmp.renameTo(outFile)
                        return true
                    }
                    tmp.delete()
                }
            }
            false
        } catch (_: Throwable) {
            false
        }
    }
}
