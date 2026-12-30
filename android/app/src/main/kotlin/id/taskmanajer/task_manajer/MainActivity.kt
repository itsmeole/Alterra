package id.taskmanajer.task_manajer

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.ThumbnailUtils
import android.provider.MediaStore
import java.io.ByteArrayOutputStream
import android.os.Build
import android.net.Uri
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    // Unbounded, so one slow command can never hold up status checks or the file list.
    private val executor = Executors.newCachedThreadPool()
    private lateinit var shell: PrivilegedShell

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        shell = PrivilegedShell(applicationContext)
        val device = DeviceInfo(applicationContext)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "task_manajer/native")
            .setMethodCallHandler { call, result ->
                executor.execute {
                    val outcome = runCatching<Any?> {
                        when (call.method) {
                            "status" -> shell.status()
                            "requestShizuku" -> {
                                runOnUiThread { shell.requestShizuku() }
                                null
                            }
                            "startPairing" -> {
                                runOnUiThread { startPairing() }
                                null
                            }
                            "cacheDir" -> externalCacheDir?.absolutePath
                            "launchApp" -> {
                                val intent = packageManager.getLaunchIntentForPackage(call.argument<String>("package")!!)
                                    ?: error("Aplikasi tidak bisa dibuka")
                                runOnUiThread { startActivity(intent) }
                                null
                            }
                            "share" -> {
                                val paths = call.argument<List<String>>("paths")!!
                                val view = call.argument<Boolean>("view")!!
                                runOnUiThread { runCatching { shareFiles(this, paths, view) } }
                                null
                            }
                            "safeMode" -> {
                                stopService(Intent(this, TrackerService::class.java))
                                AdbShell.enterSafeMode(applicationContext)
                                runOnUiThread {
                                    runCatching { startActivity(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS)) }
                                }
                                null
                            }
                            "resume" -> {
                                AdbShell.leaveSafeMode(applicationContext)
                                null
                            }
                            "execLocal" -> shell.execLocal(
                                call.argument<String>("command")!!,
                                call.argument<Int>("timeout") ?: 20,
                            )
                            "requestAllFiles" -> {
                                if (Build.VERSION.SDK_INT >= 30) {
                                    runOnUiThread {
                                        startActivity(
                                            Intent(
                                                Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION,
                                                Uri.fromParts("package", packageName, null),
                                            ),
                                        )
                                    }
                                }
                                null
                            }
                            "extract" -> Archive.extract(
                                call.argument<String>("path")!!,
                                call.argument<String>("password")!!,
                            )
                            "compress" -> Archive.compress(
                                call.argument<List<String>>("paths")!!,
                                call.argument<String>("name")!!,
                                call.argument<Boolean>("sevenZip")!!,
                                call.argument<String>("password")!!,
                            )
                            "archiveStatus" -> Archive.status()
                            "cancelArchive" -> Archive.cancel()
                            "getPrefs" -> getSharedPreferences("ui", MODE_PRIVATE).all
                            "setPrefs" -> {
                                val editor = getSharedPreferences("ui", MODE_PRIVATE).edit()
                                call.argument<Boolean>("accepted")?.let { editor.putBoolean("accepted", it) }
                                call.argument<Boolean>("grid")?.let { editor.putBoolean("grid", it) }
                                call.argument<Number>("accent")?.let { editor.putLong("accent", it.toLong()) }
                                editor.apply()
                                null
                            }
                            "videoThumbnail" -> videoThumbnail(call.argument<String>("path")!!)
                            "startTracker" -> {
                                runOnUiThread { startTracker() }
                                null
                            }
                            "keepWithoutWifi" -> if (call.argument<Boolean>("enabled")!!) {
                                AdbShell.keepWithoutWifi(applicationContext)
                            } else {
                                AdbShell.stopWithoutWifi(applicationContext)
                            }
                            "requestRoot" -> shell.requestRoot()
                            "exec" -> shell.exec(
                                call.argument<String>("command")!!,
                                call.argument<Int>("timeout") ?: 20,
                            )
                            "stats" -> device.stats()
                            "apps" -> device.apps()
                            "bootReceivers" -> device.bootReceivers()
                            "protectedPackages" -> device.protectedPackages()
                            "icon" -> device.icon(call.argument<String>("package")!!)
                            "openAppSettings" -> {
                                openAppSettings(call.argument<String>("package")!!)
                                null
                            }
                            else -> throw NoSuchMethodException(call.method)
                        }
                    }
                    runOnUiThread {
                        outcome.fold(
                            { result.success(if (it is Unit) null else it) },
                            { result.error("native", it.message ?: it.toString(), null) },
                        )
                    }
                }
            }
    }

    private fun videoThumbnail(path: String): ByteArray? {
        @Suppress("DEPRECATION")
        val bitmap = ThumbnailUtils.createVideoThumbnail(path, MediaStore.Images.Thumbnails.MINI_KIND)
            ?: return null
        val bytes = ByteArrayOutputStream()
        bitmap.compress(Bitmap.CompressFormat.JPEG, 70, bytes)
        bitmap.recycle()
        return bytes.toByteArray()
    }

    private fun startTracker() {
        if (!Settings.canDrawOverlays(this)) {
            // The user taps the button again after allowing it.
            startActivity(
                Intent(Settings.ACTION_MANAGE_OVERLAY_PERMISSION, Uri.fromParts("package", packageName, null)),
            )
            return
        }
        val service = Intent(this, TrackerService::class.java)
        if (Build.VERSION.SDK_INT >= 26) startForegroundService(service) else startService(service)
        packageManager.getLaunchIntentForPackage("com.mi.android.globalFileexplorer")?.let { startActivity(it) }
    }

    private fun startPairing() {
        if (Build.VERSION.SDK_INT >= 33 &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            // The user taps the button again after allowing notifications.
            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 2)
            return
        }
        showPairingNotification(
            applicationContext,
            "Buka Proses debug nirkabel > Sambungkan dengan kode, lalu isi kodenya di sini.",
        )
        runCatching { startActivity(Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS)) }
    }

    private fun openAppSettings(packageName: String) {
        val intent = Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", packageName, null),
        )
        runOnUiThread { startActivity(intent) }
    }

    override fun onDestroy() {
        executor.shutdown()
        super.onDestroy()
    }
}
