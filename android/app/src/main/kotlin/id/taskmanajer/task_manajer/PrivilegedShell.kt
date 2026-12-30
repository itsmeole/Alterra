package id.taskmanajer.task_manajer

import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Environment
import rikka.shizuku.Shizuku

/** Privileged commands through the built-in ADB client, Shizuku, or su when the user opts in. */
class PrivilegedShell(private val context: Context) {
    private val preferences = context.getSharedPreferences("access", Context.MODE_PRIVATE)

    private var rootEnabled: Boolean
        get() = preferences.getBoolean("root", false)
        set(value) = preferences.edit().putBoolean("root", value).apply()

    private fun shizukuRunning() = runCatching { Shizuku.pingBinder() }.getOrDefault(false)

    private fun shizukuGranted() = shizukuRunning() && runCatching {
        !Shizuku.isPreV11() && Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED
    }.getOrDefault(false)

    /** mode is "root", "adb", "shizuku" or "none"; uid is the identity commands run as. */
    fun status(): Map<String, Any> {
        if (!rootEnabled) AdbShell.reconnectLater(context)
        val mode = when {
            rootEnabled -> "root"
            AdbShell.isConnected() -> "adb"
            shizukuGranted() -> "shizuku"
            else -> "none"
        }
        val uid = when (mode) {
            "root" -> 0
            "adb" -> 2000
            "shizuku" -> runCatching { Shizuku.getUid() }.getOrDefault(2000)
            else -> -1
        }
        return mapOf("mode" to mode, "uid" to uid, "shizukuRunning" to shizukuRunning(), "paired" to AdbShell.isPaired(context), "allFiles" to hasAllFiles(), "error" to AdbShell.lastError)
    }

    fun hasAllFiles() = Build.VERSION.SDK_INT >= 30 && Environment.isExternalStorageManager()

    /** File commands as the app itself, for people who only granted storage access. */
    fun execLocal(command: String, timeoutSeconds: Int): String {
        check(hasAllFiles()) { "Izin akses semua berkas belum diberikan" }
        // The app starts in "/", which it may not read; `find` then fails on returning to it.
        val process = ProcessBuilder("sh", "-c", command)
            .directory(Environment.getExternalStorageDirectory())
            .redirectErrorStream(true)
            .start()
        return collect(process, timeoutSeconds)
    }

    fun requestShizuku() {
        rootEnabled = false
        if (shizukuRunning() && !shizukuGranted()) Shizuku.requestPermission(1)
    }

    /** Blocks while the root manager shows its prompt, so call off the main thread. */
    fun requestRoot(): Boolean {
        val result = runCatching { runRoot("id", 20) }.getOrDefault("")
        rootEnabled = result.startsWith("0\n") && result.contains("uid=0")
        return rootEnabled
    }

    fun exec(command: String, timeoutSeconds: Int): String {
        if (rootEnabled) return runRoot(command, timeoutSeconds)
        if (AdbShell.isConnected() || !shizukuGranted()) {
            return AdbShell.exec(context, command, timeoutSeconds)
        }
        return collect(shizukuProcess("exec 2>&1\n$command"), timeoutSeconds)
    }

    private fun runRoot(command: String, timeoutSeconds: Int) = collect(
        ProcessBuilder("su", "-c", command).redirectErrorStream(true).start(),
        timeoutSeconds,
    )

    /**
     * Runs the command inside the Shizuku server itself. A bound user service would
     * have to load this app in a new process, which crashes on some HyperOS builds.
     * The method is private in API 13, hence the reflection.
     */
    private fun shizukuProcess(script: String): Process {
        val method = Shizuku::class.java.getDeclaredMethod(
            "newProcess",
            Array<String>::class.java,
            Array<String>::class.java,
            String::class.java,
        )
        method.isAccessible = true
        return method.invoke(null, arrayOf("sh", "-c", script), null, null) as Process
    }
}
