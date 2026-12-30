package id.taskmanajer.task_manajer

import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread
import rikka.shizuku.ShizukuRemoteProcess

/** Waits for a process and returns "<exit code>\n<output>". */
fun collect(process: Process, timeoutSeconds: Int): String {
    var output = ""
    val reader = thread {
        output = runCatching { process.inputStream.bufferedReader().readText() }.getOrDefault("")
    }
    // A remote process cannot be polled with Process.waitFor(timeout), it has its own call.
    val finished = if (process is ShizukuRemoteProcess) {
        process.waitForTimeout(timeoutSeconds.toLong(), TimeUnit.SECONDS)
    } else {
        process.waitFor(timeoutSeconds.toLong(), TimeUnit.SECONDS)
    }
    if (!finished) {
        process.destroy()
        reader.join(1000)
        return "124\nPerintah melebihi batas waktu"
    }
    reader.join(2000)
    return "${process.exitValue()}\n$output"
}
