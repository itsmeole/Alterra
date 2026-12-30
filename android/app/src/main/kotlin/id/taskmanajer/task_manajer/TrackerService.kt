package id.taskmanajer.task_manajer

import android.animation.ValueAnimator
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.Service
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.graphics.Color
import android.graphics.PixelFormat
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.IBinder
import android.util.Xml
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowManager
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.TextView
import android.widget.Toast
import org.xmlpull.v1.XmlPullParser
import java.io.StringReader
import kotlin.concurrent.thread
import kotlin.math.abs
import kotlin.math.hypot

private const val ROOT = "/storage/emulated/0"
private const val DUMP = "/data/local/tmp/task_manajer_ui.xml"

/** A floating button that works out which folder the file manager on screen is showing. */
class TrackerService : Service() {
    private lateinit var windows: WindowManager
    private lateinit var bubble: TextView
    private var panel: View? = null
    private var busy = false
    private val history = LinkedHashSet<String>()

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        startInForeground()
        windows = getSystemService(Context.WINDOW_SERVICE) as WindowManager
        bubble = TextView(this).apply {
            text = "PATH"
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            textSize = 13f
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.rgb(30, 100, 210))
            }
        }
        val params = params(dp(56), dp(56)).apply {
            gravity = Gravity.TOP or Gravity.START
            x = dp(8)
            y = dp(320)
        }
        drag(bubble, params)
        windows.addView(bubble, params)
    }

    override fun onDestroy() {
        hidePanel()
        runCatching { windows.removeView(bubble) }
        super.onDestroy()
    }

    private fun startInForeground() {
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel("tracker", "Pelacak folder", NotificationManager.IMPORTANCE_LOW),
            )
        }
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, "tracker") else Notification.Builder(this)
        val notification = builder.setSmallIcon(android.R.drawable.ic_menu_mylocation)
            .setContentTitle("Pelacak folder aktif")
            .setContentText("Tekan tombol PATH di atas File Manager")
            .build()
        if (Build.VERSION.SDK_INT >= 34) {
            startForeground(2, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE)
        } else {
            startForeground(2, notification)
        }
    }

    private fun params(width: Int, height: Int) = WindowManager.LayoutParams(
        width,
        height,
        if (Build.VERSION.SDK_INT >= 26) {
            WindowManager.LayoutParams.TYPE_APPLICATION_OVERLAY
        } else {
            @Suppress("DEPRECATION") WindowManager.LayoutParams.TYPE_PHONE
        },
        WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE,
        PixelFormat.TRANSLUCENT,
    )

    private fun dp(value: Int) = (value * resources.displayMetrics.density).toInt()

    /** Dragging shows a target at the bottom; letting go on it closes the tracker. */
    private fun drag(view: View, params: WindowManager.LayoutParams) {
        var startX = 0f
        var startY = 0f
        var originX = 0
        var originY = 0
        val onScreen = IntArray(2)
        var target: ViewGroup? = null
        var captured = false
        var moved = false
        view.setOnTouchListener { _, event ->
            val dx = event.rawX - startX
            val dy = event.rawY - startY
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    startX = event.rawX
                    startY = event.rawY
                    originX = params.x
                    originY = params.y
                    view.getLocationOnScreen(onScreen)
                    captured = false
                    moved = false
                }
                MotionEvent.ACTION_MOVE -> {
                    if (!moved && abs(dx) < dp(8) && abs(dy) < dp(8)) return@setOnTouchListener true
                    moved = true
                    val close = target ?: showTarget().also { target = it }
                    val centre = IntArray(2).also { close.getLocationOnScreen(it) }
                    val centreX = centre[0] + close.width / 2
                    val centreY = centre[1] + close.height / 2
                    // Not laid out yet on the first move, so it cannot capture then.
                    val near = close.width > 0 &&
                        hypot(event.rawX - centreX, event.rawY - centreY) < dp(90)
                    if (near != captured) {
                        captured = near
                        // Grow the circle, not its window, which would clip it into a square.
                        val circle = close.getChildAt(0)
                        circle.scaleX = if (near) 1.3f else 1f
                        circle.scaleY = circle.scaleX
                        if (near) view.performHapticFeedback(HapticFeedbackConstants.LONG_PRESS)
                    }
                    if (near) {
                        // Stick to the middle of the target like a magnet.
                        params.x = originX + centreX - view.width / 2 - onScreen[0]
                        params.y = originY + centreY - view.height / 2 - onScreen[1]
                    } else {
                        params.x = originX + dx.toInt()
                        params.y = originY + dy.toInt()
                    }
                    windows.updateViewLayout(view, params)
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    target?.let { runCatching { windows.removeView(it) } }
                    target = null
                    if (captured) {
                        stopSelf()
                    } else if (moved) {
                        stickToSide(view, params)
                    } else if (event.action == MotionEvent.ACTION_UP) {
                        read()
                    }
                }
            }
            true
        }
    }

    /** The button always rests against the left or right edge, never over the content. */
    private fun stickToSide(view: View, params: WindowManager.LayoutParams) {
        val screen = resources.displayMetrics.widthPixels
        val end = if (params.x + view.width / 2 < screen / 2) dp(8) else screen - view.width - dp(8)
        ValueAnimator.ofInt(params.x, end).apply {
            duration = 180
            addUpdateListener {
                params.x = it.animatedValue as Int
                // The service may have closed while the button was still sliding.
                if (view.isAttachedToWindow) windows.updateViewLayout(view, params)
            }
            start()
        }
    }

    private fun showTarget(): ViewGroup {
        val circle = TextView(this).apply {
            text = "✕"
            gravity = Gravity.CENTER
            setTextColor(Color.WHITE)
            textSize = 22f
            background = GradientDrawable().apply {
                shape = GradientDrawable.OVAL
                setColor(Color.argb(220, 200, 50, 50))
            }
        }
        val target = FrameLayout(this)
        target.addView(circle, FrameLayout.LayoutParams(dp(64), dp(64), Gravity.CENTER))
        // Room around the circle for it to grow into.
        val params = params(dp(96), dp(96))
        params.flags = params.flags or WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE
        params.gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
        params.y = dp(32)
        windows.addView(target, params)
        return target
    }

    private fun read() {
        if (busy) return
        busy = true
        hidePanel()
        bubble.text = "..."
        thread {
            val result = runCatching { locate(PrivilegedShell(applicationContext)) }
            bubble.post {
                busy = false
                bubble.text = "PATH"
                result.fold(
                    { found ->
                        history.addAll(found.paths)
                        showPanel(found)
                    },
                    { toast("Gagal: ${it.message}") },
                )
            }
        }
    }

    private class Found(val note: String, val paths: List<String>)

    private fun locate(shell: PrivilegedShell): Found {
        val raw = shell.exec("uiautomator dump $DUMP >/dev/null && cat $DUMP; rm -f $DUMP", 25)
        val xml = raw.substringAfter('\n')
        check(xml.startsWith("<?xml")) { "Layar tidak bisa dibaca" }
        val crumbs = mutableListOf<String>()
        val names = mutableListOf<String>()
        var hasRoot = false
        val parser = Xml.newPullParser()
        parser.setInput(StringReader(xml))
        while (parser.next() != XmlPullParser.END_DOCUMENT) {
            if (parser.eventType != XmlPullParser.START_TAG) continue
            val id = parser.getAttributeValue(null, "resource-id")?.substringAfterLast('/') ?: continue
            val text = parser.getAttributeValue(null, "text")?.replace("\u200B", "")
            if (text.isNullOrEmpty()) continue
            when (id) {
                "first_path" -> hasRoot = true
                "path_item" -> crumbs.add(text)
                "file_name" -> names.add(text)
            }
        }
        if (hasRoot || crumbs.isNotEmpty()) {
            if (crumbs.isEmpty()) return Found("Folder saat ini", listOf(ROOT))
            val tail = crumbs.joinToString("/")
            val direct = "$ROOT/$tail"
            if (shell.exec("[ -d ${quote(direct)} ]", 10).startsWith("0\n")) {
                return Found("Folder saat ini", listOf(direct))
            }
            // The start of a long breadcrumb scrolls off screen, so search for its visible end.
            val matches = lines(shell.exec("find $ROOT -type d -path ${quote("*/" + glob(tail))} 2>/dev/null | head -5", 60))
            if (matches.isNotEmpty()) return Found("Cocok dengan jejak di layar", matches)
        }
        // Lists without a breadcrumb (recents, categories, private folder): search by file name.
        val wanted = names.filter { !it.contains('…') }.distinct().take(3)
        check(wanted.isNotEmpty()) { "Tidak ada nama berkas yang terbaca di layar ini" }
        val test = wanted.joinToString(" -o ") { "-name ${quote(glob(it))}" }
        val folders = lines(shell.exec("find $ROOT \\( $test \\) 2>/dev/null | head -30", 60))
            .map { it.substringBeforeLast('/') }
            .distinct()
        check(folders.isNotEmpty()) { "Berkas di layar tidak ada di penyimpanan yang bisa dibaca" }
        return Found("Lokasi berkas yang terlihat", folders.take(5))
    }

    /** Drops the exit code line; a partly unreadable search still has useful results. */
    private fun lines(result: String) = result.lines().drop(1).filter { it.startsWith(ROOT) }

    private fun quote(value: String) = "'" + value.replace("'", "'\\''") + "'"

    private fun glob(value: String) = value.replace(Regex("""[\\*?\[\]]"""), """\\$0""")

    private fun showPanel(found: Found) {
        val box = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(16), dp(12), dp(16), dp(12))
            background = GradientDrawable().apply {
                cornerRadius = dp(16).toFloat()
                setColor(Color.rgb(30, 33, 40))
            }
        }
        fun label(value: String) = TextView(this).apply {
            text = value
            setTextColor(Color.WHITE)
            textSize = 14f
            setPadding(0, dp(4), 0, dp(4))
        }
        fun button(value: String, action: () -> Unit) = Button(this).apply {
            text = value
            isAllCaps = false
            setOnClickListener { action() }
        }
        box.addView(label(found.note + " (tekan untuk menyalin)"))
        found.paths.forEach { path -> box.addView(button(path) { copy(path) }) }
        if (history.size > 1) {
            box.addView(button("Salin semua riwayat (${history.size})") { copy(history.joinToString("\n")) })
        }
        box.addView(button("Tutup") { hidePanel() })
        box.addView(button("Matikan pelacak") { stopSelf() })
        val params = params(resources.displayMetrics.widthPixels - dp(32), WindowManager.LayoutParams.WRAP_CONTENT)
        params.gravity = Gravity.BOTTOM
        params.y = dp(48)
        windows.addView(box, params)
        panel = box
    }

    private fun hidePanel() {
        panel?.let { runCatching { windows.removeView(it) } }
        panel = null
    }

    private fun copy(value: String) {
        val clipboard = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        clipboard.setPrimaryClip(ClipData.newPlainText("path", value))
        toast("Path disalin")
    }

    private fun toast(message: String) = Toast.makeText(this, message, Toast.LENGTH_LONG).show()
}
