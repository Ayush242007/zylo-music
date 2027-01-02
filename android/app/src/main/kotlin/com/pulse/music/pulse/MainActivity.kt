package com.pulse.music.pulse

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.util.Log
import androidx.core.content.FileProvider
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
    private val newPipePlugin = NewPipeResolverPlugin()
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
            NewPipeResolverPlugin.CHANNEL
        ).setMethodCallHandler(newPipePlugin)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            ZyloWidgetBridge.CHANNEL
        ).setMethodCallHandler(ZyloWidgetBridge(applicationContext))

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "zylo/system"
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "moveTaskToBack" -> {
                    val moved = moveTaskToBack(true)
                    result.success(moved)
                }
                "getAppVersion" -> {
                    try {
                        val pkg = packageManager.getPackageInfo(packageName, 0)
                        val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                            pkg.longVersionCode
                        } else {
                            @Suppress("DEPRECATION")
                            pkg.versionCode.toLong()
                        }
                        result.success(
                            mapOf(
                                "versionName" to (pkg.versionName ?: "1.0.0"),
                                "versionCode" to code.toInt()
                            )
                        )
                    } catch (e: Throwable) {
                        result.error("VERSION_ERR", e.message, null)
                    }
                }
                "canInstallPackages" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        result.success(packageManager.canRequestPackageInstalls())
                    } else {
                        result.success(true)
                    }
                }
                "installApk" -> {
                    val apkPath = call.argument<String>("path")
                    if (apkPath.isNullOrBlank()) {
                        result.error("INVALID_PATH", "APK path is empty", null)
                        return@setMethodCallHandler
                    }
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            !packageManager.canRequestPackageInstalls()
                        ) {
                            val settingsIntent = Intent(
                                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                Uri.parse("package:$packageName")
                            ).apply {
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(settingsIntent)
                            result.success("PERMISSION_REQUIRED")
                            return@setMethodCallHandler
                        }
                        val file = File(apkPath)
                        if (!file.exists() || file.length() < 1024) {
                            result.error("FILE_MISSING", "Update file not found", null)
                            return@setMethodCallHandler
                        }
                        val apkUri = FileProvider.getUriForFile(
                            this,
                            "$packageName.fileprovider",
                            file
                        )
                        val installIntent = Intent(Intent.ACTION_VIEW).apply {
                            setDataAndType(apkUri, "application/vnd.android.package-archive")
                            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(installIntent)
                        result.success("STARTED")
                    } catch (e: Throwable) {
                        result.error("INSTALL_ERR", e.message ?: "Failed to launch installer", null)
                    }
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
        newPipePlugin.dispose()
        super.onDestroy()
    }
}
