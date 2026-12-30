package id.taskmanajer.task_manajer

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import kotlin.concurrent.thread

private const val CHANNEL = "pairing"
private const val CODE = "code"
private const val ID = 1

/**
 * The pairing dialog in Developer options closes when the user leaves it,
 * so the code is typed into a notification instead.
 */
fun showPairingNotification(context: Context, message: String, askCode: Boolean = true) {
    val manager = context.getSystemService(NotificationManager::class.java)
    if (Build.VERSION.SDK_INT >= 26) {
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "Penyambungan ADB", NotificationManager.IMPORTANCE_HIGH),
        )
    }
    @Suppress("DEPRECATION")
    val builder = if (Build.VERSION.SDK_INT >= 26) {
        Notification.Builder(context, CHANNEL)
    } else {
        Notification.Builder(context).setPriority(Notification.PRIORITY_HIGH)
    }
    builder.setSmallIcon(android.R.drawable.ic_dialog_info)
        .setContentTitle("Sambungkan Alterra")
        .setContentText(message)
        .setStyle(Notification.BigTextStyle().bigText(message))
    if (askCode) {
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
        val reply = PendingIntent.getBroadcast(context, 0, Intent(context, PairingReceiver::class.java), flags)
        builder.addAction(
            Notification.Action.Builder(null, "Isi kode", reply)
                .addRemoteInput(RemoteInput.Builder(CODE).setLabel("Kode 6 angka").build())
                .build(),
        )
    }
    manager.notify(ID, builder.build())
}

class PairingReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val code = RemoteInput.getResultsFromIntent(intent)?.getCharSequence(CODE)?.toString()?.trim() ?: return
        val app = context.applicationContext
        val pending = goAsync()
        showPairingNotification(app, "Menyambungkan...", askCode = false)
        thread {
            try {
                AdbShell.pair(app, code)
                val connected = AdbShell.connect(app)
                showPairingNotification(
                    app,
                    if (connected) "Berhasil tersambung. Kembali ke Alterra."
                    else "Sudah dipasangkan. Kembali ke Alterra dan tunggu sebentar.",
                    askCode = false,
                )
            } catch (error: Throwable) {
                showPairingNotification(app, "Gagal: ${error.message ?: error.javaClass.simpleName}")
            } finally {
                pending.finish()
            }
        }
    }
}
