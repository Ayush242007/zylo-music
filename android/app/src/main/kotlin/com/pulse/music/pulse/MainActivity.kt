package com.pulse.music.pulse

import android.os.Build
import android.util.Log
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class MainActivity : AudioServiceActivity() {
    private val eqPlugin = DynamicsEqualizerPlugin()
    private var crashHandlerInstalled = false

    private fun crashFile(): File = File(filesDir, "last_crash.txt")

    private fun installCrashRecorder() {
        if (crashHandlerInstalled) return
        crashHandlerInstalled = true
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            try {
                val sw = StringWriter()
                throwable.printStackTrace(PrintWriter(sw))
                val ts = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(Date())
                val report = buildString {
                    appendLine("Zylo Crash Report ($ts)")
                    appendLine("Device: ${Build.MANUFACTURER} ${Build.MODEL}")
                    appendLine("Android: ${Build.VERSION.RELEASE} (SDK ${Build.VERSION.SDK_INT})")
                    appendLine("Thread: ${thread.name}")
                    appendLine()
                    append(sw.toString().take(8000))
                }
                crashFile().writeText(report)
            } catch (_: Throwable) {
            }
            previous?.uncaughtException(thread, throwable)
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        installCrashRecorder()
        val notificationSmallIconRes = R.drawable.ic_stat_zylo
        val resolvedIconRes = resources.getIdentifier("ic_stat_zylo", "drawable", packageName)
        Log.i(
            "ZyloNotification",
            "Small icon ready: R.drawable.ic_stat_zylo=$notificationSmallIconRes resolved=$resolvedIconRes"
        )
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            DynamicsEqualizerPlugin.CHANNEL
        ).setMethodCallHandler(eqPlugin)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "zylo/system"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "moveTaskToBack" -> {
                    val moved = moveTaskToBack(true)
                    result.success(moved)
                }
                "getLastCrash" -> {
                    try {
                        val f = crashFile()
                        result.success(if (f.exists()) f.readText() else null)
                    } catch (_: Throwable) {
                        result.success(null)
                    }
                }
                "clearLastCrash" -> {
                    try {
                        val f = crashFile()
                        if (f.exists()) f.delete()
                    } catch (_: Throwable) {}
                    result.success(true)
                }
                "recordDartError" -> {
                    try {
                        val msg = call.argument<String>("message") ?: ""
                        if (msg.isNotEmpty()) {
                            val ts = SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(Date())
                            crashFile().writeText(
                                "Zylo Dart Error ($ts)\nDevice: ${Build.MANUFACTURER} ${Build.MODEL} / Android ${Build.VERSION.RELEASE}\n\n${msg.take(6000)}"
                            )
                        }
                    } catch (_: Throwable) {}
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        eqPlugin.releaseEffect()
        super.onDestroy()
    }
}
