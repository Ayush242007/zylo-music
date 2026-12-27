package com.pulse.music.pulse

import android.media.audiofx.DynamicsProcessing
import android.os.Build
import android.util.Log
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.max
import kotlin.math.sqrt

/**
 * Android API 28+ 10-band DynamicsProcessing equalizer with pre-EQ, dynamic
 * input headroom, and protective limiter (compressor left disabled).
 *
 * All operations are guarded in try/catch so OEM HALs that omit
 * DynamicsProcessing continue playing music normally.
 */
class DynamicsEqualizerPlugin : MethodChannel.MethodCallHandler {
    private var effect: DynamicsProcessing? = null
    private var currentSessionId: Int = 0
    private var enabled: Boolean = false
    private val bandGains = FloatArray(10) { 0f }

    companion object {
        private const val TAG = "ZyloEq"
        const val CHANNEL = "zylo/equalizer"
        private val CENTER_FREQS = floatArrayOf(
            32f, 64f, 125f, 250f, 500f, 1000f, 2000f, 4000f, 8000f, 16000f
        )
        private val UPPER_CUTOFFS = FloatArray(10) { i ->
            if (i < CENTER_FREQS.lastIndex) {
                sqrt((CENTER_FREQS[i] * CENTER_FREQS[i + 1]).toDouble()).toFloat()
            } else {
                20_000f
            }
        }
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "isSupported" -> {
                    result.success(Build.VERSION.SDK_INT >= Build.VERSION_CODES.P)
                }
                "attachSession" -> {
                    val sessionId = call.argument<Int>("sessionId") ?: 0
                    val isEnabled = call.argument<Boolean>("enabled") ?: enabled
                    val gains = call.argument<List<Double>>("gains")
                    enabled = isEnabled
                    if (gains != null && gains.size == 10) {
                        for (i in 0 until 10) {
                            bandGains[i] = gains[i].toFloat().coerceIn(-8f, 8f)
                        }
                    }
                    if (sessionId > 0) {
                        if (enabled) {
                            recreateIfNeeded(sessionId)
                            applyParameters()
                        } else {
                            // Never attach native DynamicsProcessing while bypassed.
                            if (effect != null) {
                                releaseEffect()
                            }
                            currentSessionId = sessionId
                        }
                    }
                    result.success(true)
                }
                "setEnabled" -> {
                    enabled = call.argument<Boolean>("enabled") ?: false
                    if (enabled && currentSessionId > 0) {
                        recreateIfNeeded(currentSessionId)
                        applyParameters()
                    } else if (!enabled && effect != null) {
                        try {
                            effect?.enabled = false
                        } catch (e: Throwable) {
                            Log.w(TAG, "Failed to disable EQ: ${e.message}")
                        }
                    }
                    result.success(true)
                }
                "setGains" -> {
                    val gains = call.argument<List<Double>>("gains")
                    if (gains != null && gains.size == 10) {
                        for (i in 0 until 10) {
                            bandGains[i] = gains[i].toFloat().coerceIn(-8f, 8f)
                        }
                        applyParameters()
                    }
                    result.success(true)
                }
                "release" -> {
                    releaseEffect()
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        } catch (t: Throwable) {
            Log.w(TAG, "EQ call ${call.method} failed safely: ${t.message}")
            result.success(false)
        }
    }

    private fun recreateIfNeeded(sessionId: Int) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return
        if (sessionId <= 0) return
        if (effect != null && currentSessionId == sessionId) return

        releaseEffect()
        try {
            val config = DynamicsProcessing.Config.Builder(
                DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                2,       // stereo channels
                true,    // pre-EQ enabled
                10,      // 10 bands
                false,   // compressor OFF
                0,       // compressor bands
                false,   // post-EQ OFF
                0,       // post-EQ bands
                true     // limiter enabled
            ).build()

            val dp = DynamicsProcessing(0, sessionId, config)

            // Configure pre-EQ band upper cutoff frequencies (sqrt(c[i]*c[i+1]), ending at 20 kHz).
            for (i in 0 until 10) {
                val band = DynamicsProcessing.EqBand(true, UPPER_CUTOFFS[i], bandGains[i])
                dp.setPreEqBandAllChannelsTo(i, band)
            }

            // Configure limiter for clean peak protection.
            val limiter = DynamicsProcessing.Limiter(
                true,   // inUse
                true,   // enabled
                0,      // linkGroup
                1f,     // attackTime (ms)
                60f,    // releaseTime (ms)
                10f,    // ratio
                -0.3f,  // threshold (dB)
                0f      // postGain (dB)
            )
            dp.setLimiterAllChannelsTo(limiter)

            dp.enabled = enabled
            effect = dp
            currentSessionId = sessionId
            Log.d(TAG, "Attached 10-band DynamicsProcessing to session=$sessionId")
        } catch (t: Throwable) {
            Log.w(TAG, "DynamicsProcessing unsupported on session=$sessionId: ${t.message}")
            effect = null
            currentSessionId = sessionId
        }
    }

    private fun applyParameters() {
        val dp = effect ?: return
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.P) return
        try {
            var maxBoost = 0f
            for (i in 0 until 10) {
                val g = bandGains[i].coerceIn(-8f, 8f)
                maxBoost = max(maxBoost, g)
                dp.setPreEqBandAllChannelsTo(
                    i,
                    DynamicsProcessing.EqBand(true, UPPER_CUTOFFS[i], g)
                )
            }
            // Dynamic inputGain headroom prevents clipping when boosting frequencies.
            val inputGainDb = if (maxBoost > 0f) -(maxBoost + 0.8f) else 0f
            dp.setInputGainAllChannelsTo(inputGainDb)
            dp.enabled = enabled
        } catch (t: Throwable) {
            Log.w(TAG, "Failed to update DynamicsProcessing params: ${t.message}")
        }
    }

    fun releaseEffect() {
        try {
            effect?.release()
        } catch (_: Throwable) {
        }
        effect = null
        currentSessionId = 0
    }
}
