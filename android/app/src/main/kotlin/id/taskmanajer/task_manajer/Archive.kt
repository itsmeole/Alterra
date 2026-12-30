package id.taskmanajer.task_manajer

import net.sf.sevenzipjbinding.ArchiveFormat
import net.sf.sevenzipjbinding.ExtractAskMode
import net.sf.sevenzipjbinding.ExtractOperationResult
import net.sf.sevenzipjbinding.IArchiveExtractCallback
import net.sf.sevenzipjbinding.IArchiveOpenCallback
import net.sf.sevenzipjbinding.ICryptoGetTextPassword
import net.sf.sevenzipjbinding.IInStream
import net.sf.sevenzipjbinding.IOutCreateCallback
import net.sf.sevenzipjbinding.IOutItemAllFormats
import net.sf.sevenzipjbinding.ISeekableStream
import net.sf.sevenzipjbinding.ISequentialInStream
import net.sf.sevenzipjbinding.ISequentialOutStream
import net.sf.sevenzipjbinding.PropID
import net.sf.sevenzipjbinding.SevenZip
import net.sf.sevenzipjbinding.impl.OutItemFactory
import net.sf.sevenzipjbinding.impl.RandomAccessFileInStream
import net.sf.sevenzipjbinding.impl.RandomAccessFileOutStream
import java.io.File
import java.io.FileOutputStream
import java.io.RandomAccessFile
import kotlin.concurrent.thread

private const val RESERVE = 300L * 1024 * 1024

/** One archive job at a time. Results always go to a new name, nothing is overwritten. */
object Archive {
    @Volatile private var total = 0L
    @Volatile private var done = 0L
    @Volatile private var running = false
    @Volatile private var cancelled = false
    @Volatile private var error: String? = null
    @Volatile private var output: String? = null

    fun status(): Map<String, Any?> = mapOf(
        "running" to running,
        "progress" to if (total > 0) done.toDouble() / total else 0.0,
        "error" to error,
        "output" to output,
    )

    fun cancel() {
        cancelled = true
    }

    fun extract(source: String, password: String) = start {
        val file = File(source)
        val target = unused(file.parentFile!!, file.nameWithoutExtension, "")
        keepOnSuccess(target) { unpack(file, target, password) }
    }

    fun compress(sources: List<String>, name: String, sevenZip: Boolean, password: String) = start {
        val files = sources.map(::File)
        val target = unused(files.first().parentFile!!, name, if (sevenZip) ".7z" else ".zip")
        keepOnSuccess(target) { pack(files, target, sevenZip, password) }
    }

    @Synchronized
    private fun start(job: () -> Unit) {
        check(!running) { "Masih ada proses arsip yang berjalan" }
        running = true
        cancelled = false
        error = null
        output = null
        total = 0
        done = 0
        thread {
            try {
                job()
            } catch (failure: Throwable) {
                error = if (cancelled) "Dibatalkan" else failure.message ?: failure.javaClass.simpleName
            }
            running = false
        }
    }

    /** A half written result is removed, so a failure or cancel leaves nothing behind. */
    private fun keepOnSuccess(target: File, job: () -> Unit) {
        try {
            job()
            output = target.path
        } catch (failure: Throwable) {
            target.deleteRecursively()
            throw failure
        }
    }

    private fun unused(folder: File, name: String, extension: String): File {
        var file = File(folder, name + extension)
        var number = 1
        while (file.exists()) file = File(folder, "$name (${number++})$extension")
        return file
    }

    private fun checkSpace(folder: File, bytes: Long) =
        check(bytes + RESERVE < folder.usableSpace) { "Ruang penyimpanan kurang" }

    private class Opener(val password: String) : IArchiveOpenCallback, ICryptoGetTextPassword {
        var asked = false
        override fun cryptoGetTextPassword(): String {
            asked = true
            return password
        }

        override fun setTotal(files: Long?, bytes: Long?) {}
        override fun setCompleted(files: Long?, bytes: Long?) {}
    }

    private fun unpack(source: File, target: File, password: String) {
        RandomAccessFile(source, "r").use { raw ->
            val opener = Opener(password)
            val archive = try {
                SevenZip.openInArchive(null, RandomAccessFileInStream(raw), opener)
            } catch (failure: Exception) {
                if (opener.asked) error("PASSWORD")
                throw IllegalStateException("Arsip rusak atau formatnya tidak didukung")
            }
            archive.use {
                val indices = 0 until archive.numberOfItems
                if (password.isEmpty() && indices.any { archive.getProperty(it, PropID.ENCRYPTED) == true }) {
                    error("PASSWORD")
                }
                checkSpace(source.parentFile!!, indices.sumOf { archive.getProperty(it, PropID.SIZE) as? Long ?: 0L })
                check(target.mkdir()) { "Folder tujuan tidak bisa dibuat" }
                val extractor = Extractor(archive::getProperty, target, password)
                try {
                    archive.extract(null, false, extractor)
                } catch (failure: Exception) {
                    throw IllegalStateException(extractor.problem ?: "Ekstrak gagal")
                } finally {
                    extractor.close()
                }
                extractor.problem?.let { error(it) }
            }
        }
    }

    private class Extractor(
        val property: (Int, PropID) -> Any?,
        val target: File,
        val password: String,
    ) : IArchiveExtractCallback, ICryptoGetTextPassword {
        var problem: String? = null
        private var stream: FileOutputStream? = null
        private val root = target.canonicalPath + File.separator

        override fun getStream(index: Int, mode: ExtractAskMode): ISequentialOutStream? {
            close()
            if (mode != ExtractAskMode.EXTRACT) return null
            // Single-file formats such as gzip carry no name.
            val name = (property(index, PropID.PATH) as? String)?.ifEmpty { null } ?: target.name
            val file = File(target, name)
            // An entry such as "../../x" must never land outside the new folder.
            if (!file.canonicalPath.startsWith(root)) {
                problem = "Arsip berisi path berbahaya, dibatalkan"
                error(problem!!)
            }
            if (property(index, PropID.IS_FOLDER) == true) {
                file.mkdirs()
                return null
            }
            file.parentFile?.mkdirs()
            val output = FileOutputStream(file)
            stream = output
            return ISequentialOutStream { data ->
                if (cancelled) throw net.sf.sevenzipjbinding.SevenZipException("cancelled")
                output.write(data)
                data.size
            }
        }

        fun close() {
            stream?.close()
            stream = null
        }

        override fun prepareOperation(mode: ExtractAskMode) {}

        override fun setOperationResult(result: ExtractOperationResult) {
            close()
            if (result != ExtractOperationResult.OK && problem == null) {
                problem = if (password.isNotEmpty()) "Kata sandi salah atau arsip rusak" else "Arsip rusak"
            }
        }

        override fun cryptoGetTextPassword() = password
        override fun setTotal(value: Long) { total = value }
        override fun setCompleted(value: Long) { done = value }
    }

    /**
     * 7-Zip may come back to a stream after asking for the next one, so a closed stream reopens
     * where it left off. That also keeps only one source file open at a time.
     */
    private class SourceStream(val file: File) : IInStream {
        private var input: RandomAccessFile? = null
        private var position = 0L

        private fun open() = input ?: RandomAccessFile(file, "r").also {
            it.seek(position)
            input = it
        }

        override fun seek(offset: Long, origin: Int): Long {
            val source = open()
            val base = when (origin) {
                ISeekableStream.SEEK_CUR -> source.filePointer
                ISeekableStream.SEEK_END -> source.length()
                else -> 0L
            }
            source.seek(base + offset)
            position = source.filePointer
            return position
        }

        override fun read(data: ByteArray): Int {
            val source = open()
            val count = source.read(data).coerceAtLeast(0)
            position = source.filePointer
            return count
        }

        override fun close() {
            input?.close()
            input = null
        }
    }

    private open class Creator(val entries: List<Pair<File, String>>) : IOutCreateCallback<IOutItemAllFormats> {
        private var stream: SourceStream? = null

        override fun getItemInformation(index: Int, factory: OutItemFactory<IOutItemAllFormats>): IOutItemAllFormats {
            val (file, path) = entries[index]
            val item = factory.createOutItem()
            item.propertyPath = path
            item.propertyIsDir = file.isDirectory
            item.dataSize = if (file.isDirectory) 0L else file.length()
            item.propertyLastModificationTime = java.util.Date(file.lastModified())
            return item
        }

        override fun getStream(index: Int): ISequentialInStream? {
            close()
            val file = entries[index].first
            if (file.isDirectory) return null
            return SourceStream(file).also { stream = it }
        }

        fun close() {
            stream?.close()
            stream = null
        }

        override fun setOperationResult(ok: Boolean) = close()
        override fun setTotal(value: Long) { total = value }
        override fun setCompleted(value: Long) {
            done = value
            if (cancelled) throw net.sf.sevenzipjbinding.SevenZipException("cancelled")
        }
    }

    private class Locked(entries: List<Pair<File, String>>, val password: String) :
        Creator(entries), ICryptoGetTextPassword {
        override fun cryptoGetTextPassword() = password
    }

    private fun pack(sources: List<File>, target: File, sevenZip: Boolean, password: String) {
        val entries = sources.flatMap { source ->
            check(source.canRead()) { "Tidak bisa membaca ${source.name}" }
            source.walkTopDown().map { it to it.relativeTo(source.parentFile!!).path }.toList()
        }
        checkSpace(target.parentFile!!, entries.sumOf { if (it.first.isFile) it.first.length() else 0L })
        val creator = if (password.isEmpty()) Creator(entries) else Locked(entries, password)
        val format = if (sevenZip) ArchiveFormat.SEVEN_ZIP else ArchiveFormat.ZIP
        try {
            RandomAccessFile(target, "rw").use { raw ->
                SevenZip.openOutArchive(format).use {
                    it.createArchive(RandomAccessFileOutStream(raw), entries.size, creator)
                }
            }
        } finally {
            creator.close()
        }
    }
}
