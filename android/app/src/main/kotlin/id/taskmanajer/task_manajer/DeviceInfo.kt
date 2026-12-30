package id.taskmanajer.task_manajer

import android.app.ActivityManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ApplicationInfo
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.TrafficStats
import android.hardware.display.DisplayManager
import android.view.Display
import kotlin.math.roundToInt
import android.os.BatteryManager
import android.os.Build
import android.os.Environment
import android.os.StatFs
import android.os.SystemClock
import android.provider.Settings
import android.provider.Telephony
import android.telecom.TelecomManager
import java.io.ByteArrayOutputStream
import java.io.File

/** Everything readable with ordinary app permissions. */
class DeviceInfo(private val context: Context) {
    private val packages: PackageManager get() = context.packageManager

    private fun readNumber(path: String): Long =
        runCatching { File(path).readText().trim().toLong() }.getOrDefault(0L)

    fun stats(): Map<String, Any?> {
        val memory = ActivityManager.MemoryInfo()
        (context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(memory)

        val meminfo = runCatching {
            File("/proc/meminfo").readLines().associate { line ->
                val parts = line.split(Regex("\\s+"))
                parts[0].removeSuffix(":") to (parts[1].toLongOrNull() ?: 0L) * 1024
            }
        }.getOrDefault(emptyMap())

        val cores = (File("/sys/devices/system/cpu").listFiles() ?: emptyArray())
            .filter { it.name.matches(Regex("cpu\\d+")) }
            .sortedBy { it.name.drop(3).toInt() }
            .map {
                mapOf(
                    "current" to readNumber("${it.path}/cpufreq/scaling_cur_freq"),
                    "max" to readNumber("${it.path}/cpufreq/cpuinfo_max_freq"),
                )
            }

        val storage = StatFs(Environment.getDataDirectory().path)

        val battery = context.registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
        val batteryManager = context.getSystemService(Context.BATTERY_SERVICE) as BatteryManager
        fun extra(name: String) = battery?.getIntExtra(name, 0) ?: 0

        return mapOf(
            "ramTotal" to memory.totalMem,
            "ramAvailable" to memory.availMem,
            "swapTotal" to (meminfo["SwapTotal"] ?: 0L),
            "swapFree" to (meminfo["SwapFree"] ?: 0L),
            "cores" to cores,
            "storageTotal" to storage.totalBytes,
            "storageFree" to storage.availableBytes,
            "batteryLevel" to batteryManager.getIntProperty(BatteryManager.BATTERY_PROPERTY_CAPACITY),
            "batteryTemp" to extra(BatteryManager.EXTRA_TEMPERATURE) / 10.0,
            "batteryVoltage" to extra(BatteryManager.EXTRA_VOLTAGE),
            "batteryCurrent" to batteryManager.getLongProperty(BatteryManager.BATTERY_PROPERTY_CURRENT_NOW),
            "charging" to (extra(BatteryManager.EXTRA_PLUGGED) != 0),
            "rxBytes" to TrafficStats.getTotalRxBytes(),
            "txBytes" to TrafficStats.getTotalTxBytes(),
            "uptimeMs" to SystemClock.elapsedRealtime(),
            "model" to "${Build.MANUFACTURER} ${Build.MODEL}",
            "chip" to if (Build.VERSION.SDK_INT >= 31 && Build.SOC_MODEL != Build.UNKNOWN) Build.SOC_MODEL else null,
            "screen" to context.getSystemService(DisplayManager::class.java)
                .getDisplay(Display.DEFAULT_DISPLAY)?.mode
                ?.let { "${it.physicalWidth} × ${it.physicalHeight} · ${it.refreshRate.roundToInt()} Hz" },
            "android" to "Android ${Build.VERSION.RELEASE} (API ${Build.VERSION.SDK_INT})",
        )
    }

    private fun ApplicationInfo.has(flag: Int) = flags and flag != 0

    fun apps(): List<Map<String, Any>> = packages.getInstalledApplications(0).map {
        mapOf(
            "package" to it.packageName,
            "label" to it.loadLabel(packages).toString(),
            "uid" to it.uid,
            "system" to it.has(ApplicationInfo.FLAG_SYSTEM),
            "stopped" to it.has(ApplicationInfo.FLAG_STOPPED),
        )
    }

    fun bootReceivers(): List<Map<String, Any>> {
        val actions = listOf(
            Intent.ACTION_BOOT_COMPLETED,
            Intent.ACTION_LOCKED_BOOT_COMPLETED,
            "android.intent.action.QUICKBOOT_POWERON",
            "com.htc.intent.action.QUICKBOOT_POWERON",
        )
        return actions
            .flatMap {
                packages.queryBroadcastReceivers(Intent(it), PackageManager.MATCH_DISABLED_COMPONENTS)
            }
            .map { it.activityInfo }
            .distinctBy { "${it.packageName}/${it.name}" }
            .map {
                val component = ComponentName(it.packageName, it.name)
                val enabled = when (packages.getComponentEnabledSetting(component)) {
                    PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> it.enabled
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                    else -> false
                }
                mapOf("package" to it.packageName, "receiver" to it.name, "enabled" to enabled)
            }
    }

    /** Packages that must never be stopped or restricted: doing so can leave the phone unusable. */
    fun protectedPackages(): List<String> {
        val home = packages.resolveActivity(
            Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_HOME),
            PackageManager.MATCH_DEFAULT_ONLY,
        )?.activityInfo?.packageName
        val keyboard = Settings.Secure
            .getString(context.contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD)
            ?.substringBefore('/')
        val dialer = runCatching {
            (context.getSystemService(Context.TELECOM_SERVICE) as TelecomManager).defaultDialerPackage
        }.getOrNull()
        val sms = runCatching { Telephony.Sms.getDefaultSmsPackage(context) }.getOrNull()
        return listOfNotNull(
            "android", "com.android.systemui", "com.android.phone", "com.android.settings",
            "com.android.shell", "moe.shizuku.privileged.api", context.packageName,
            home, keyboard, dialer, sms,
        )
    }

    fun icon(packageName: String): ByteArray? = runCatching {
        val drawable = packages.getApplicationIcon(packageName)
        val bitmap = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
        drawable.setBounds(0, 0, 96, 96)
        drawable.draw(Canvas(bitmap))
        ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
    }.getOrNull()
}
