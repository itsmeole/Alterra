package id.taskmanajer.task_manajer

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import java.io.File

/** Hands temporary copies to another app, either to send them or to open one. */
fun shareFiles(activity: Activity, paths: List<String>, view: Boolean) {
    val files = paths.map(::File)
    val uris = ArrayList(files.map {
        FileProvider.getUriForFile(activity, "${activity.packageName}.files", it)
    })
    val types = files.map {
        MimeTypeMap.getSingleton().getMimeTypeFromExtension(it.extension.lowercase()) ?: "*/*"
    }.distinct()
    val type = types.singleOrNull() ?: "*/*"
    val intent = when {
        view -> Intent(Intent.ACTION_VIEW).setDataAndType(uris.first(), type)
        uris.size == 1 -> Intent(Intent.ACTION_SEND).setType(type).putExtra(Intent.EXTRA_STREAM, uris.first())
        else -> Intent(Intent.ACTION_SEND_MULTIPLE).setType(type).putParcelableArrayListExtra(Intent.EXTRA_STREAM, uris)
    }
    intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
    intent.clipData = ClipData.newRawUri("", uris.first()).apply {
        uris.drop(1).forEach { addItem(ClipData.Item(it)) }
    }
    activity.startActivity(Intent.createChooser(intent, if (view) "Buka dengan" else "Kirim"))
}
