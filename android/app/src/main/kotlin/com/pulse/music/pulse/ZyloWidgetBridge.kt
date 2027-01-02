package com.pulse.music.pulse

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.Shader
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
import kotlin.math.max
import kotlin.math.min

/**
 * Native Android widget renderer producing Apple Music–style full-bleed
 * feathered landscape bitmaps matching Zylo's in-app Landscape Now Playing view.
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

        private fun loadRawArt(context: Context): Bitmap? {
            val file = getArtFile(context)
            if (!file.exists() || file.length() < 128) return null
            return try {
                val opts = BitmapFactory.Options().apply {
                    inPreferredConfig = Bitmap.Config.ARGB_8888
                }
                BitmapFactory.decodeFile(file.absolutePath, opts)
            } catch (_: Throwable) {
                null
            }
        }

        private fun extractDominantColor(src: Bitmap?): Int {
            if (src == null) return Color.rgb(44, 14, 24)
            return try {
                val tiny = Bitmap.createScaledBitmap(src, 12, 12, true)
                var rSum = 0.0
                var gSum = 0.0
                var bSum = 0.0
                var wSum = 0.0
                for (y in 0 until tiny.height) {
                    for (x in 0 until tiny.width) {
                        val px = tiny.getPixel(x, y)
                        val r = Color.red(px) / 255.0
                        val g = Color.green(px) / 255.0
                        val b = Color.blue(px) / 255.0
                        val maxC = max(r, max(g, b))
                        val minC = min(r, min(g, b))
                        val sat = if (maxC > 0) (maxC - minC) / maxC else 0.0
                        val w = 0.25 + sat * 1.65
                        rSum += r * w
                        gSum += g * w
                        bSum += b * w
                        wSum += w
                    }
                }
                if (tiny !== src) tiny.recycle()
                if (wSum <= 0) return Color.rgb(44, 14, 24)
                val darken = 0.44
                val r = max(16, min(255, ((rSum / wSum) * 255.0 * darken).toInt()))
                val g = max(13, min(255, ((gSum / wSum) * 255.0 * darken).toInt()))
                val b = max(20, min(255, ((bSum / wSum) * 255.0 * darken).toInt()))
                Color.rgb(r, g, b)
            } catch (_: Throwable) {
                Color.rgb(44, 14, 24)
            }
        }

        private fun withAlpha(color: Int, alpha: Int): Int {
            return Color.argb(alpha.coerceIn(0, 255), Color.red(color), Color.green(color), Color.blue(color))
        }

        /**
         * Renders a silky full-bleed feathered landscape artwork card bitmap:
         * left ~artRatio filled edge-to-edge with cover art, feathered smoothly into
         * the album's deepened dominant color with a crisp glass specular rim stroke.
         */
        private fun renderFeatheredCardBitmap(
            art: Bitmap?,
            width: Int,
            height: Int,
            cornerRadius: Float,
            artWidthFraction: Float,
        ): Bitmap {
            val out = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
            val canvas = Canvas(out)
            val dom = extractDominantColor(art)
            val deepRight = Color.rgb(11, 11, 15)

            // Clip entire card to smooth rounded rectangle.
            val rect = RectF(0f, 0f, width.toFloat(), height.toFloat())
            val clipPath = Path().apply {
                addRoundRect(rect, cornerRadius, cornerRadius, Path.Direction.CW)
            }
            canvas.save()
            canvas.clipPath(clipPath)

            // 1. Base ambient wash from dominant album color -> rich dark right edge.
            val basePaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    0f, 0f, width.toFloat(), height.toFloat() * 0.25f,
                    intArrayOf(dom, dom, deepRight),
                    floatArrayOf(0f, 0.56f, 1f),
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRect(rect, basePaint)

            // 2. Full-bleed left artwork filling top-to-bottom & left edge (zero margins!).
            val artZoneW = (width * artWidthFraction).toInt()
            if (art != null) {
                val srcW = art.width.toFloat()
                val srcH = art.height.toFloat()
                val scale = max(artZoneW / srcW, height / srcH)
                val cropW = (artZoneW / scale).toInt().coerceIn(1, art.width)
                val cropH = (height / scale).toInt().coerceIn(1, art.height)
                val sx = ((art.width - cropW) / 2).coerceAtLeast(0)
                val sy = ((art.height - cropH) / 2).coerceAtLeast(0)
                val srcRect = Rect(sx, sy, sx + cropW, sy + cropH)
                val dstRect = Rect(0, 0, artZoneW, height)
                val bmpPaint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
                canvas.drawBitmap(art, srcRect, dstRect, bmpPaint)
            } else {
                // Sleek Apple Music crimson gradient poster fallback
                val fallbackPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    shader = LinearGradient(
                        0f, 0f, artZoneW.toFloat(), height.toFloat(),
                        intArrayOf(
                            Color.rgb(250, 45, 72),
                            Color.rgb(162, 22, 52),
                            Color.rgb(44, 14, 24),
                        ),
                        floatArrayOf(0f, 0.55f, 1f),
                        Shader.TileMode.CLAMP,
                    )
                }
                canvas.drawRect(0f, 0f, artZoneW.toFloat(), height.toFloat(), fallbackPaint)
            }

            // 3. Silky multi-stop horizontal feather melting artwork into dominant right panel.
            val featherPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    0f, 0f, artZoneW.toFloat(), 0f,
                    intArrayOf(
                        withAlpha(dom, 0),
                        withAlpha(dom, 0),
                        withAlpha(dom, 130),
                        withAlpha(dom, 238),
                        withAlpha(dom, 255),
                    ),
                    floatArrayOf(0f, 0.34f, 0.66f, 0.90f, 1f),
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRect(0f, 0f, artZoneW.toFloat() + 4f, height.toFloat(), featherPaint)

            // 4. Subtle top/bottom vignette for effortless white text contrast.
            val vigPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                shader = LinearGradient(
                    0f, 0f, 0f, height.toFloat(),
                    intArrayOf(
                        Color.argb(26, 0, 0, 0),
                        Color.argb(0, 0, 0, 0),
                        Color.argb(88, 0, 0, 0),
                    ),
                    floatArrayOf(0f, 0.45f, 1f),
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRect(rect, vigPaint)
            canvas.restore()

            // 5. Crisp translucent specular glass rim border.
            val strokeRect = RectF(1f, 1f, width - 1f, height - 1f)
            val rimPaint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                style = Paint.Style.STROKE
                strokeWidth = 2.2f
                shader = LinearGradient(
                    0f, 0f, 0f, height.toFloat(),
                    intArrayOf(Color.argb(72, 255, 255, 255), Color.argb(22, 255, 255, 255)),
                    null,
                    Shader.TileMode.CLAMP,
                )
            }
            canvas.drawRoundRect(strokeRect, cornerRadius, cornerRadius, rimPaint)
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
                if (isPlaying) R.drawable.ic_widget_pause_dark else R.drawable.ic_widget_play_dark
            )

            val rawArt = loadRawArt(context)
            val bg = renderFeatheredCardBitmap(
                art = rawArt,
                width = 880,
                height = 196,
                cornerRadius = 56f,
                artWidthFraction = 0.34f,
            )
            views.setImageViewBitmap(R.id.widget_mini_bg, bg)

            val openPi = openAppIntent(context)
            views.setOnClickPendingIntent(R.id.widget_mini_root, openPi)
            views.setOnClickPendingIntent(R.id.widget_mini_art_tap, openPi)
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
            val artist = prefs.getString(KEY_ARTIST, "")?.takeIf { it.isNotBlank() } ?: "Tap to listen"
            val isPlaying = prefs.getBoolean(KEY_IS_PLAYING, false)
            val posMs = prefs.getLong(KEY_POSITION_MS, 0L)
            val durMs = prefs.getLong(KEY_DURATION_MS, 0L)

            val views = RemoteViews(context.packageName, R.layout.widget_zylo_card)
            views.setTextViewText(R.id.widget_card_title, title)
            views.setTextViewText(R.id.widget_card_artist, artist)
            views.setTextViewText(R.id.widget_card_badge, if (isPlaying) "NOW PLAYING" else "ZYLO")
            views.setImageViewResource(
                R.id.widget_card_dot,
                if (isPlaying) R.drawable.widget_status_dot_playing else R.drawable.widget_status_dot_paused
            )
            views.setImageViewResource(
                R.id.widget_card_play,
                if (isPlaying) R.drawable.ic_widget_pause_dark else R.drawable.ic_widget_play_dark
            )

            if (durMs > 0L) {
                val pct = ((posMs.coerceIn(0L, durMs) * 1000L) / durMs).toInt()
                views.setProgressBar(R.id.widget_card_progress, 1000, pct, false)
                views.setViewVisibility(R.id.widget_card_progress, View.VISIBLE)
            } else {
                views.setProgressBar(R.id.widget_card_progress, 1000, 0, false)
            }

            val rawArt = loadRawArt(context)
            val bg = renderFeatheredCardBitmap(
                art = rawArt,
                width = 960,
                height = 440,
                cornerRadius = 56f,
                artWidthFraction = 0.56f,
            )
            views.setImageViewBitmap(R.id.widget_card_bg, bg)

            val openPi = openAppIntent(context)
            views.setOnClickPendingIntent(R.id.widget_card_root, openPi)
            views.setOnClickPendingIntent(R.id.widget_card_art_tap, openPi)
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
                    setRequestProperty("User-Agent", "ZyloAndroidWidget/2.0.1")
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
