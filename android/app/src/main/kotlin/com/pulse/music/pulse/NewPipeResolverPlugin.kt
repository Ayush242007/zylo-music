package com.pulse.music.pulse

import android.os.Handler
import android.os.Looper
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.schabi.newpipe.extractor.NewPipe
import org.schabi.newpipe.extractor.ServiceList
import org.schabi.newpipe.extractor.downloader.Downloader
import org.schabi.newpipe.extractor.downloader.Request
import org.schabi.newpipe.extractor.downloader.Response
import org.schabi.newpipe.extractor.exceptions.ReCaptchaException
import org.schabi.newpipe.extractor.localization.ContentCountry
import org.schabi.newpipe.extractor.localization.Localization
import org.schabi.newpipe.extractor.stream.AudioStream
import org.schabi.newpipe.extractor.stream.StreamInfoItem
import java.io.ByteArrayOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import java.util.concurrent.Executors
import kotlin.math.abs

/**
 * Native Android NewPipeExtractor v0.27.2 bridge (`zylo/newpipe`).
 *
 * Uses TeamNewPipe's actively maintained YouTube + SoundCloud extractor right
 * on the user's device IP (zero API keys, zero servers, zero Python) to solve
 * late-2026 YouTube player/JS challenges where `youtube_explode_dart 3.1.0`
 * fails with `UNPLAYABLE` / `HTTP 403`.
 */
class NewPipeResolverPlugin : MethodChannel.MethodCallHandler {
    companion object {
        const val CHANNEL = "zylo/newpipe"
        private const val TAG = "ZyloNewPipe"
        private const val DEFAULT_UA =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64; rv:140.0) Gecko/20100101 Firefox/140.0"

        @Volatile
        private var initialized = false

        @Synchronized
        private fun ensureInit() {
            if (initialized) return
            NewPipe.init(
                SimpleHttpDownloader(),
                Localization("en", "IN"),
                ContentCountry("IN"),
            )
            initialized = true
        }
    }

    private val executor = Executors.newCachedThreadPool()
    private val mainHandler = Handler(Looper.getMainLooper())

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "resolveYouTubeVideo" -> {
                val videoId = call.argument<String>("videoId")?.trim().orEmpty()
                val highQuality = call.argument<Boolean>("highQuality") ?: true
                if (videoId.isEmpty()) {
                    result.success(null)
                    return
                }
                executor.execute {
                    val payload = runCatching {
                        ensureInit()
                        extractAudioForUrl(
                            url = "https://www.youtube.com/watch?v=$videoId",
                            videoId = videoId,
                            sourceLabel = "np_yt_exact",
                            highQuality = highQuality,
                        )
                    }.onFailure {
                        Log.w(TAG, "resolveYouTubeVideo($videoId) failed: ${it.message}")
                    }.getOrNull()
                    mainHandler.post { result.success(payload) }
                }
            }

            "searchAndResolve" -> {
                val query = call.argument<String>("query")?.trim().orEmpty()
                val title = call.argument<String>("title")?.trim().orEmpty()
                val artist = call.argument<String>("artist")?.trim().orEmpty()
                val durationSeconds = call.argument<Int>("durationSeconds") ?: 0
                val highQuality = call.argument<Boolean>("highQuality") ?: true
                val service = call.argument<String>("service") ?: "youtube"
                if (query.isEmpty()) {
                    result.success(null)
                    return
                }
                executor.execute {
                    val payload = runCatching {
                        ensureInit()
                        searchAndExtract(
                            serviceName = service,
                            query = query,
                            title = title,
                            artist = artist,
                            durationSeconds = durationSeconds,
                            highQuality = highQuality,
                        )
                    }.onFailure {
                        Log.w(TAG, "searchAndResolve($service, '$query') failed: ${it.message}")
                    }.getOrNull()
                    mainHandler.post { result.success(payload) }
                }
            }

            else -> result.notImplemented()
        }
    }

    private fun searchAndExtract(
        serviceName: String,
        query: String,
        title: String,
        artist: String,
        durationSeconds: Int,
        highQuality: Boolean,
    ): Map<String, Any?>? {
        val service = if (serviceName == "soundcloud") {
            ServiceList.SoundCloud
        } else {
            ServiceList.YouTube
        }

        val extractor = service.getSearchExtractor(query)
        extractor.fetchPage()
        val items = extractor.initialPage.items
            .filterIsInstance<StreamInfoItem>()
            .filter { it.url.isNotBlank() && it.duration != 0L }
            .take(15)

        if (items.isEmpty()) return null

        val hasKnownArtist =
            artist.isNotBlank() && artist.lowercase(Locale.ROOT) != "unknown artist"
        val artistTokens = splitArtistTokens(artist)
        val targetTitleNorm = normalize(stripSubtitle(title))

        val ranked = items.map { item ->
            val score = scoreItem(
                item = item,
                targetTitleNorm = targetTitleNorm,
                artistTokens = artistTokens,
                userTextLower = "$title $artist".lowercase(Locale.ROOT),
                durationSeconds = durationSeconds,
                hasKnownArtist = hasKnownArtist,
            )
            item to score
        }.sortedByDescending { it.second }

        val candidates = ranked
            .filter { !hasKnownArtist || it.second >= 10.0 }
            .take(4)
            .map { it.first }

        for (item in candidates) {
            val vid = extractVideoIdFromUrl(item.url)
            val resolved = runCatching {
                extractAudioForUrl(
                    url = item.url,
                    videoId = vid,
                    sourceLabel = if (serviceName == "soundcloud") "np_sc" else "np_yt",
                    highQuality = highQuality,
                )
            }.onFailure {
                Log.w(TAG, "Candidate ${item.url} failed: ${it.message}")
            }.getOrNull()
            if (resolved != null) return resolved
        }
        return null
    }

    private fun extractAudioForUrl(
        url: String,
        videoId: String,
        sourceLabel: String,
        highQuality: Boolean,
    ): Map<String, Any?>? {
        val service = NewPipe.getServiceByUrl(url)
        val extractor = service.getStreamExtractor(url)
        extractor.fetchPage()

        val audioStreams = extractor.audioStreams
            .filter { it.isUrl && it.content.isNotBlank() }
        if (audioStreams.isEmpty()) return null

        val selected = pickBestStream(audioStreams, highQuality) ?: return null
        val mime = selected.format?.mimeType ?: if (selected.itag == 251) "audio/webm" else "audio/mp4"
        val isOpus = selected.itag == 251 ||
            mime.lowercase(Locale.ROOT).contains("webm") ||
            (selected.codec ?: "").lowercase(Locale.ROOT).contains("opus")
        val kbps = when {
            selected.averageBitrate > 0 -> selected.averageBitrate
            selected.bitrate > 0 -> (selected.bitrate / 1000)
            isOpus -> 160
            else -> 128
        }

        return mapOf(
            "url" to selected.content,
            "videoId" to videoId.ifBlank { extractVideoIdFromUrl(url) },
            "bitrateKbps" to kbps,
            "codec" to if (isOpus) "OPUS" else "AAC",
            "mimeType" to mime,
            "sourceLabel" to sourceLabel,
            "durationSeconds" to extractor.length.toInt().coerceAtLeast(0),
        )
    }

    private fun pickBestStream(
        streams: List<AudioStream>,
        highQuality: Boolean,
    ): AudioStream? {
        if (streams.isEmpty()) return null
        // Prefer direct downloadable audio files over HLS .m3u8 playlists (fixes offline downloads too).
        val direct = streams.filterNot {
            it.content.lowercase(Locale.ROOT).contains(".m3u8") ||
                (it.format?.mimeType ?: "").lowercase(Locale.ROOT).contains("mpegurl")
        }
        val basePool = if (direct.isNotEmpty()) direct else streams
        if (highQuality) {
            // Prefer Opus itag 251 (48 kHz VBR), then any Opus, then M4A itag 140, then highest bitrate.
            basePool.firstOrNull { it.itag == 251 }?.let { return it }
            basePool.filter {
                (it.codec ?: "").lowercase(Locale.ROOT).contains("opus") ||
                    (it.format?.mimeType ?: "").lowercase(Locale.ROOT).contains("webm")
            }.maxByOrNull { it.averageBitrate.takeIf { b -> b > 0 } ?: it.bitrate }?.let { return it }
            basePool.firstOrNull { it.itag == 140 }?.let { return it }
            return basePool.maxByOrNull { it.averageBitrate.takeIf { b -> b > 0 } ?: it.bitrate }
        }
        val reliable = basePool.filter {
            val kbps = it.averageBitrate.takeIf { b -> b > 0 } ?: (it.bitrate / 1000)
            kbps >= 40
        }
        val pool = if (reliable.isNotEmpty()) reliable else basePool
        return pool.minByOrNull { it.averageBitrate.takeIf { b -> b > 0 } ?: it.bitrate }
    }

    private fun scoreItem(
        item: StreamInfoItem,
        targetTitleNorm: String,
        artistTokens: List<String>,
        userTextLower: String,
        durationSeconds: Int,
        hasKnownArtist: Boolean,
    ): Double {
        val rawTitle = item.name.orEmpty()
        val rawUploader = item.uploaderName.orEmpty()
        val titleNorm = normalize(stripSubtitle(rawTitle))
        val uploaderNorm = normalize(rawUploader.replace("- Topic", ""))
        val titleLower = rawTitle.lowercase(Locale.ROOT)
        val uploaderLower = rawUploader.lowercase(Locale.ROOT)

        // Hard-reject alternate versions (Female Version, cover, slowed, remix, etc.)
        // unless the user's track title/artist explicitly asks for them.
        val unwanted = listOf(
            "cover", "slowed", "reverb", "8d", "live", "karaoke", "instrumental",
            "nightcore", "sped up", "speed up", "bass boosted", "reaction", "parody",
            "lofi", "lo-fi", "lo fi", "remix", "female version", "male version",
            "reprise", "unplugged", "acoustic", "sad version",
        )
        for (term in unwanted) {
            if (titleLower.contains(term) && !userTextLower.contains(term)) {
                return -999.0
            }
        }

        var score = 0.0
        if (targetTitleNorm.isNotEmpty()) {
            score += when {
                titleNorm == targetTitleNorm -> 60.0
                containsWholePhrase(titleNorm, targetTitleNorm) -> 42.0
                else -> -45.0
            }
        }

        var artistMatched = false
        var matchedCount = 0
        for (tok in artistTokens) {
            if (containsWholePhrase(uploaderNorm, tok) || containsWholePhrase(titleNorm, tok)) {
                artistMatched = true
                matchedCount += 1
            }
        }
        if (artistMatched) {
            score += 65.0 + if (matchedCount > 1) 15.0 else 0.0
        } else if (hasKnownArtist) {
            score -= 95.0
        }

        if (uploaderLower.endsWith("- topic") || uploaderLower.contains("topic")) {
            score += if (artistMatched) 60.0 else 5.0
        }
        if (titleLower.contains("official audio")) score += if (artistMatched) 40.0 else 10.0
        if (titleLower.contains("official lyric") || titleLower.contains("lyrics")) {
            score += if (artistMatched) 20.0 else 0.0
        }
        if (titleLower.contains("official video") || titleLower.contains("music video")) {
            score -= 6.0
        }

        if (durationSeconds > 0 && item.duration > 0) {
            val diff = abs(item.duration.toInt() - durationSeconds)
            if (diff > 30) return -999.0
            score += when {
                diff <= 3 -> 55.0
                diff <= 8 -> 40.0
                diff <= 18 -> 15.0
                else -> -20.0
            }
        }

        return score
    }

    private fun extractVideoIdFromUrl(url: String): String {
        val m = Regex("[?&]v=([a-zA-Z0-9_-]{8,15})").find(url)
        if (m != null) return m.groupValues[1]
        val shortM = Regex("youtu\\.be/([a-zA-Z0-9_-]{8,15})").find(url)
        return shortM?.groupValues?.get(1) ?: ""
    }

    private fun stripSubtitle(raw: String): String {
        return raw
            .replace(Regex("\\s*\\([^)]*(feat|ft|from|ost|original motion picture|version|remaster|single|edit)[^)]*\\)", RegexOption.IGNORE_CASE), "")
            .replace(Regex("\\s*\\[[^\\]]*(feat|ft|from|ost|original motion picture|version|remaster|single|edit)[^\\]]*]", RegexOption.IGNORE_CASE), "")
            .trim()
    }

    private fun splitArtistTokens(raw: String): List<String> {
        val trimmed = raw.trim().lowercase(Locale.ROOT)
        if (trimmed.isEmpty() || trimmed == "unknown artist") return emptyList()
        return raw
            .split(Regex("[,&/;]|\\bfeat\\.?\\b|\\bft\\.?\\b|\\band\\b|\\bx\\b", RegexOption.IGNORE_CASE))
            .map { normalize(it) }
            .filter { it.length >= 2 }
            .distinct()
    }

    private fun normalize(raw: String): String {
        return raw.lowercase(Locale.ROOT)
            .replace("&amp;", "and")
            .replace("&", "and")
            .replace(Regex("[^\\p{L}\\p{N}\\s]"), " ")
            .replace(Regex("\\s+"), " ")
            .trim()
    }

    private fun containsWholePhrase(haystack: String, needle: String): Boolean {
        if (haystack.isEmpty() || needle.isEmpty()) return false
        return " $haystack ".contains(" $needle ")
    }

    fun dispose() {
        executor.shutdownNow()
    }

    private class SimpleHttpDownloader : Downloader() {
        override fun execute(request: Request): Response {
            val url = URL(request.url())
            val conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = request.httpMethod()
                connectTimeout = 10_000
                readTimeout = 15_000
                instanceFollowRedirects = true
                setRequestProperty("User-Agent", DEFAULT_UA)
            }

            for ((headerName, values) in request.headers()) {
                if (values.isNotEmpty()) {
                    conn.setRequestProperty(headerName, values.joinToString(","))
                }
            }

            val bodyBytes = request.dataToSend()
            if (bodyBytes != null && bodyBytes.isNotEmpty()) {
                conn.doOutput = true
                conn.outputStream.use { it.write(bodyBytes) }
            }

            val code = conn.responseCode
            val message = conn.responseMessage.orEmpty()
            if (code == 429) {
                conn.disconnect()
                throw ReCaptchaException("reCaptcha Challenge requested", request.url())
            }

            val stream = if (code in 200..399) conn.inputStream else conn.errorStream
            val responseBody = if (stream != null) {
                stream.use { input ->
                    val out = ByteArrayOutputStream()
                    val buf = ByteArray(8192)
                    var n = input.read(buf)
                    while (n != -1) {
                        out.write(buf, 0, n)
                        n = input.read(buf)
                    }
                    out.toString("UTF-8")
                }
            } else {
                ""
            }

            val latestUrl = conn.url.toString()
            val responseHeaders = conn.headerFields
                .filterKeys { it != null }
                .mapKeys { it.key }
                .mapValues { it.value ?: emptyList() }
            conn.disconnect()

            return Response(code, message, responseHeaders, responseBody, latestUrl)
        }
    }
}
