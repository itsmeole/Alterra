package id.taskmanajer.task_manajer

import android.annotation.SuppressLint
import android.content.Context
import android.os.Build
import android.sun.security.x509.AlgorithmId
import android.sun.security.x509.CertificateAlgorithmId
import android.sun.security.x509.CertificateIssuerName
import android.sun.security.x509.CertificateSerialNumber
import android.sun.security.x509.CertificateSubjectName
import android.sun.security.x509.CertificateValidity
import android.sun.security.x509.CertificateVersion
import android.sun.security.x509.CertificateX509Key
import android.sun.security.x509.X500Name
import android.sun.security.x509.X509CertImpl
import android.sun.security.x509.X509CertInfo
import io.github.muntashirakon.adb.AbsAdbConnectionManager
import io.github.muntashirakon.adb.AdbStream
import io.github.muntashirakon.adb.android.AdbMdns
import java.io.ByteArrayOutputStream
import java.io.File
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.PrivateKey
import java.security.cert.Certificate
import java.security.cert.CertificateFactory
import java.security.spec.PKCS8EncodedKeySpec
import java.util.Date
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference
import kotlin.concurrent.thread

private const val PORT = 5555
private val END = Regex("""__EXIT:\d+\r?\n$""")

/** The app's own ADB client, talking to adbd on this phone, so no helper app is needed. */
object AdbShell {
    // The library holds one lock while it waits for adbd, sometimes forever. So the app keeps its
    // own flag, never asks the library on a path the screen waits for, and replaces a stuck client.
    private var manager: Manager? = null
    @Volatile private var linked = false
    @Volatile private var checking = false
    @Volatile var lastError = ""
        private set
    private val linkLock = Any()
    @Volatile private var generation = 0
    @Volatile private var lastAttempt = 0L

    @Synchronized
    private fun manager(context: Context) =
        manager ?: Manager(context.applicationContext).also { manager = it }

    private fun preferences(context: Context) =
        context.getSharedPreferences("access", Context.MODE_PRIVATE)

    fun isPaired(context: Context) = preferences(context).getBoolean("adb_paired", false)

    fun isConnected() = linked

    /** Forgets the client without waiting for it; closing a stuck one may never return. */
    @Synchronized
    private fun drop() {
        val old = manager ?: return
        manager = null
        linked = false
        generation++
        thread(isDaemon = true) { runCatching { old.disconnect() } }
    }

    /** Notices in the background that the other side closed the link. */
    private fun verify() {
        if (checking) return
        checking = true
        thread(isDaemon = true) {
            val seen = generation
            val alive = runCatching { manager?.isConnected == true }.getOrDefault(false)
            if (seen == generation) linked = alive
            checking = false
        }
    }

    fun isSafeMode(context: Context) = preferences(context).getBoolean("safe", false)

    /** Closes the network port and the link, and stays away until the user asks again. */
    fun enterSafeMode(context: Context) {
        preferences(context).edit().putBoolean("safe", true).apply()
        synchronized(linkLock) {
            val adb = manager ?: return
            if (linked) closePort(adb)
        }
    }

    private fun closePort(adb: AbsAdbConnectionManager) {
        // "usb:" restarts adbd without the TCP port; the stream normally ends with an error.
        thread(isDaemon = true) { runCatching { adb.openStream("usb:").openInputStream().read() } }.join(3000)
        drop()
    }

    /** Back to wireless debugging only; the link is picked up again in the background. */
    fun stopWithoutWifi(context: Context): Boolean = synchronized(linkLock) {
        check(linked) { "ADB belum tersambung" }
        closePort(manager(context))
        lastAttempt = 0
        true
    }

    fun leaveSafeMode(context: Context) {
        preferences(context).edit().putBoolean("safe", false).apply()
        lastAttempt = 0
    }

    /** Reconnects in the background, at most once every 15 seconds. */
    fun reconnectLater(context: Context) {
        if (linked) return verify()
        if (!isPaired(context)) return
        if (System.currentTimeMillis() - lastAttempt < 15_000) return
        lastAttempt = System.currentTimeMillis()
        thread { connect(context.applicationContext) }
    }

    /** Tries the fixed port first (works without Wi-Fi), then wireless debugging. */
    fun connect(context: Context): Boolean = synchronized(linkLock) {
        if (isSafeMode(context)) return@synchronized false
        if (linked) return@synchronized true
        val adb = manager(context)
        var failure: Throwable? = null
        runCatching { adb.connect(PORT) }
        if (!adb.isConnected) runCatching { adb.connectTls(context, 5000) }.onFailure { failure = it }
        linked = adb.isConnected
        if (linked) generation++
        lastError = if (linked) "" else failure?.let { it.message ?: it.javaClass.simpleName }
            ?: "Debug nirkabel tidak ditemukan"
        linked
    }

    /** Drops a dead link, unless another command has already replaced it. */
    private fun reset(seen: Int) = synchronized(linkLock) {
        if (seen == generation) drop()
    }

    /** Pairs with the code shown in Developer options; that dialog must still be open. */
    fun pair(context: Context, code: String) {
        val found = CountDownLatch(1)
        val port = AtomicInteger(-1)
        val mdns = AdbMdns(context, AdbMdns.SERVICE_TYPE_TLS_PAIRING) { _, value ->
            if (value > 0) {
                port.set(value)
                found.countDown()
            }
        }
        // Start from a fresh client, in case an earlier attempt left one stuck.
        synchronized(linkLock) { drop() }
        mdns.start()
        try {
            check(found.await(5, TimeUnit.SECONDS)) {
                "Dialog kode penyambungan tidak ditemukan. Biarkan dialognya terbuka."
            }
        } finally {
            mdns.stop()
        }
        check(manager(context).pair(port.get(), code)) { "Kode ditolak" }
        preferences(context).edit().putBoolean("adb_paired", true).putBoolean("safe", false).apply()
    }

    /** Opens adbd on a fixed local port, so the link survives Wi-Fi being off until reboot. */
    fun keepWithoutWifi(context: Context): Boolean {
        check(linked) { "ADB belum tersambung" }
        val adb = manager(context)
        // adbd restarts right after this, so the stream usually ends with an error.
        thread(isDaemon = true) { runCatching { adb.openStream("tcpip:$PORT").openInputStream().read() } }.join(3000)
        drop()
        repeat(5) {
            Thread.sleep(1000)
            if (connect(context)) return true
        }
        return false
    }

    /** Returns "<exit code>\n<output>", the same shape as [collect]. */
    fun exec(context: Context, command: String, timeoutSeconds: Int): String {
        repeat(2) {
            check(connect(context)) { "ADB belum tersambung" }
            val seen = generation
            attempt(context, command, timeoutSeconds)?.let { return it }
            // The link can die silently after sleep or a cable change while looking connected.
            reset(seen)
        }
        error("Sambungan ADB terputus, coba lagi")
    }

    /** Null means the shell never answered, so the command can safely be sent again. */
    private fun attempt(context: Context, command: String, timeoutSeconds: Int): String? {
        val buffer = ByteArrayOutputStream()
        val answered = CountDownLatch(1)
        val finished = CountDownLatch(1)
        val stream = AtomicReference<AdbStream>()
        thread(isDaemon = true) {
            try {
                // System services behind `cmd` cannot write to the adb terminal, so go through a pipe.
                val opened = manager(context).openStream(
                    "shell:{ echo __START; ($command\n) </dev/null; echo __EXIT:\$?; } 2>&1 | cat",
                )
                stream.set(opened)
                val input = opened.openInputStream()
                val chunk = ByteArray(8192)
                var tail = ""
                // Stop at the end marker: the library sometimes misses the stream being closed.
                while (!END.containsMatchIn(tail)) {
                    val count = input.read(chunk)
                    if (count < 0) break
                    buffer.write(chunk, 0, count)
                    tail = (tail + String(chunk, 0, count, Charsets.ISO_8859_1)).takeLast(32)
                    answered.countDown()
                }
            } catch (_: Exception) {
                // A closed stream is reported this way; the markers tell how far it got.
            } finally {
                answered.countDown()
                finished.countDown()
            }
        }
        answered.await(6, TimeUnit.SECONDS)
        if (buffer.size() == 0) {
            runCatching { stream.get()?.close() }
            return null
        }
        val done = finished.await(timeoutSeconds.toLong(), TimeUnit.SECONDS)
        runCatching { stream.get()?.close() }
        if (!done) return "124\nPerintah melebihi batas waktu"
        val text = buffer.toString("UTF-8").substringAfter("__START").removePrefix("\r").removePrefix("\n")
        val marker = text.lastIndexOf("__EXIT:")
        check(marker >= 0) { "Sambungan ADB terputus" }
        return "${text.substring(marker + 7).trim()}\n${text.substring(0, marker)}"
    }

    private class Manager(context: Context) : AbsAdbConnectionManager() {
        private val keyFile = File(context.filesDir, "adb_key")
        private val certFile = File(context.filesDir, "adb_cert")
        private val key: PrivateKey
        private val cert: Certificate

        init {
            api = Build.VERSION.SDK_INT
            setTimeout(10, TimeUnit.SECONDS)
            isThrowOnUnauthorised = true
            if (!keyFile.exists() || !certFile.exists()) generate()
            key = KeyFactory.getInstance("RSA")
                .generatePrivate(PKCS8EncodedKeySpec(keyFile.readBytes()))
            cert = certFile.inputStream().use {
                CertificateFactory.getInstance("X.509").generateCertificate(it)
            }
        }

        @SuppressLint("NewApi")
        private fun generate() {
            val pair = KeyPairGenerator.getInstance("RSA").apply { initialize(2048) }.generateKeyPair()
            val name = X500Name("CN=Task Manajer")
            val algorithm = "SHA512withRSA"
            val now = System.currentTimeMillis()
            val info = X509CertInfo()
            info.set("version", CertificateVersion(2))
            info.set("serialNumber", CertificateSerialNumber(1))
            info.set("algorithmID", CertificateAlgorithmId(AlgorithmId.get(algorithm)))
            info.set("subject", CertificateSubjectName(name))
            info.set("key", CertificateX509Key(pair.public))
            info.set("validity", CertificateValidity(Date(now - 86_400_000L), Date(now + 3650 * 86_400_000L)))
            info.set("issuer", CertificateIssuerName(name))
            val certificate = X509CertImpl(info)
            certificate.sign(pair.private, algorithm)
            keyFile.writeBytes(pair.private.encoded)
            certFile.writeBytes(certificate.encoded)
        }

        override fun getPrivateKey() = key
        override fun getCertificate() = cert
        override fun getDeviceName() = "TaskManajer"
    }
}
