package com.finanzas.aplicativo_gastos

import android.annotation.SuppressLint
import android.app.ActivityManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    private var deepLinkChannel: MethodChannel? = null
    private var bankListenerChannel: MethodChannel? = null
    private var initialLink: String? = null
    private var pendingSharedPayload: Map<String, String>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        pruneStaleRecentsTasks()
        initialLink = extractLink(intent)
        pendingSharedPayload = extractSharedPayload(intent)
    }

    override fun onResume() {
        super.onResume()
        pruneStaleRecentsTasks()
    }

    /// Elimina cualquier tarjeta/tarea huérfana de una versión anterior en el
    /// selector de aplicaciones (Recientes) — incluidas tareas muertas (id == -1
    /// o sin actividades activas) que Android deja colgadas al reemplazar el APK.
    @Suppress("DEPRECATION")
    private fun pruneStaleRecentsTasks() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.LOLLIPOP) return
        try {
            val am = getSystemService(Context.ACTIVITY_SERVICE) as? ActivityManager ?: return
            val currentTaskId = taskId
            for (appTask in am.appTasks) {
                val info = try {
                    appTask.taskInfo
                } catch (_: Exception) {
                    null
                }
                val taskIdForEntry = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    info?.taskId ?: -1
                } else {
                    info?.id ?: -1
                }
                val isCurrentTask = taskIdForEntry != -1 && taskIdForEntry == currentTaskId
                if (!isCurrentTask) {
                    appTask.finishAndRemoveTask()
                }
            }
        } catch (_: Exception) {
        }
    }

    @SuppressLint("BatteryLife")
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        deepLinkChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "walletai/deep_links",
        )
        deepLinkChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialLink" -> {
                    val link = initialLink
                    initialLink = null
                    result.success(link)
                }
                else -> result.notImplemented()
            }
        }

        bankListenerChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "walletai/bank_listener",
        )
        bankListenerChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "isNotificationAccessEnabled" -> {
                    result.success(isNotificationListenerEnabled())
                }
                "openNotificationAccessSettings" -> {
                    try {
                        val intent = Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (_: Exception) {
                        openAppDetails()
                        result.success(false)
                    }
                }
                "getPendingSharedPayload" -> {
                    val payload = pendingSharedPayload
                    pendingSharedPayload = null
                    result.success(payload)
                }
                else -> result.notImplemented()
            }
        }

        BankNotificationListenerService.onLiveBankEvent = {
            Handler(Looper.getMainLooper()).post {
                bankListenerChannel?.invokeMethod("onBankEventsUpdated", null)
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "walletai/background_permissions",
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isIgnoringBatteryOptimizations" -> {
                    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
                        result.success(true)
                    } else {
                        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager
                        result.success(pm?.isIgnoringBatteryOptimizations(packageName) ?: false)
                    }
                }
                "requestIgnoreBatteryOptimizations" -> {
                    try {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                                data = Uri.parse("package:$packageName")
                            }
                            startActivity(intent)
                        }
                        result.success(true)
                    } catch (e: Exception) {
                        openAppDetails()
                        result.success(false)
                    }
                }
                "openAppSettings" -> {
                    openAppDetails()
                    result.success(true)
                }
                "installApkAndFinishTask" -> {
                    val filePath = call.argument<String>("filePath")
                    if (filePath.isNullOrBlank()) {
                        result.error("INVALID_PATH", "Ruta de APK vacía", null)
                        return@setMethodCallHandler
                    }
                    val launched = launchApkInstaller(filePath)
                    result.success(launched)
                }
                "exportInstalledApk" -> {
                    val rawName = call.argument<String>("fileName") ?: "WalletAI.apk"
                    val safeName = File(rawName).name.let {
                        if (it.endsWith(".apk", ignoreCase = true) && it.isNotBlank() && !it.contains("..")) it
                        else "WalletAI.apk"
                    }
                    Thread {
                        try {
                            val srcPath = applicationInfo.publicSourceDir ?: applicationInfo.sourceDir
                            val srcFile = File(srcPath)
                            if (!srcFile.exists()) {
                                Handler(Looper.getMainLooper()).post {
                                    result.error("APK_NOT_FOUND", "No se encontró el APK instalado", null)
                                }
                                return@Thread
                            }
                            cacheDir.listFiles()?.forEach { f ->
                                if (f.isFile && f.name.startsWith("WalletAI") && f.name.endsWith(".apk", ignoreCase = true)) {
                                    f.delete()
                                }
                            }
                            val destFile = File(cacheDir, safeName)
                            srcFile.copyTo(destFile, overwrite = true)
                            Handler(Looper.getMainLooper()).post {
                                result.success(destFile.absolutePath)
                            }
                        } catch (e: Exception) {
                            Handler(Looper.getMainLooper()).post {
                                result.error("EXPORT_ERROR", e.message ?: "Error exportando APK", null)
                            }
                        }
                    }.start()
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onDestroy() {
        BankNotificationListenerService.onLiveBankEvent = null
        super.onDestroy()
    }

    private fun isNotificationListenerEnabled(): Boolean {
        return try {
            val enabledListeners = Settings.Secure.getString(
                contentResolver,
                "enabled_notification_listeners",
            ) ?: return false
            val target = ComponentName(this, BankNotificationListenerService::class.java)
            enabledListeners.split(":").any { entry ->
                val cn = ComponentName.unflattenFromString(entry)
                cn != null && cn.packageName == target.packageName && cn.className == target.className
            }
        } catch (_: Exception) {
            false
        }
    }

    private fun launchApkInstaller(filePath: String): Boolean {
        return try {
            val apkFile = File(filePath)
            if (!apkFile.exists()) return false

            val canInstall = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                packageManager.canRequestPackageInstalls()
            } else {
                true
            }

            if (!canInstall && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                val permIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:$packageName"),
                ).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                startActivity(permIntent)
                return true
            }

            val apkUri = FileProvider.getUriForFile(
                this,
                "$packageName.fileprovider",
                apkFile,
            )
            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(apkUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(installIntent)

            // Remover la tarea de la versión anterior de Recientes una vez que el
            // instalador de Android toma el foco, evitando tarjetas fantasma.
            Handler(Looper.getMainLooper()).postDelayed({
                try {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.LOLLIPOP) {
                        finishAndRemoveTask()
                    } else {
                        finish()
                    }
                } catch (_: Exception) {
                }
            }, 350)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openAppDetails() {
        try {
            val intent = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS).apply {
                data = Uri.parse("package:$packageName")
            }
            startActivity(intent)
        } catch (_: Exception) {
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val link = extractLink(intent)
        if (link != null) {
            deepLinkChannel?.invokeMethod("onNewIntentLink", link)
        }
        val shared = extractSharedPayload(intent)
        if (shared != null) {
            bankListenerChannel?.invokeMethod("onSharedPayload", shared)
        }
    }

    private fun extractLink(intent: Intent?): String? {
        if (intent?.action == Intent.ACTION_VIEW) {
            return intent.dataString
        }
        return null
    }

    @Suppress("DEPRECATION")
    private fun extractSharedPayload(intent: Intent?): Map<String, String>? {
        if (intent?.action != Intent.ACTION_SEND) return null
        val mime = intent.type ?: return null
        if (mime.startsWith("image/")) {
            val uri: Uri? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
            } else {
                intent.getParcelableExtra(Intent.EXTRA_STREAM)
            }
            val copiedPath = uri?.let { copySharedUriToCache(it) } ?: return null
            return mapOf("type" to "image", "value" to copiedPath)
        }
        if (mime == "text/plain") {
            val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()
            if (!sharedText.isNullOrBlank()) {
                return mapOf("type" to "text", "value" to sharedText)
            }
        }
        return null
    }

    private fun copySharedUriToCache(uri: Uri): String? {
        return try {
            val outFile = File(cacheDir, "shared_voucher_${System.currentTimeMillis()}.jpg")
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(outFile).use { output ->
                    input.copyTo(output)
                }
            }
            if (outFile.exists() && outFile.length() > 0) outFile.absolutePath else null
        } catch (_: Exception) {
            null
        }
    }
}
