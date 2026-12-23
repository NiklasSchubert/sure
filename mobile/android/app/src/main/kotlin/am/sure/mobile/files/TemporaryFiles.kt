package am.sure.mobile.files

import android.content.Context
import android.os.Handler
import android.os.Looper
import java.io.File
import java.util.UUID

/**
 * Copies of files with financial data, in the app's private cache. Each has a
 * directory of its own and is deleted after a while even if nobody asks for it.
 */
class TemporaryFiles(context: Context) {
    private val cacheDir = context.cacheDir
    private val exports = File(cacheDir, EXPORTS)
    private val picked = File(cacheDir, PICKED)
    private val handler = Handler(Looper.getMainLooper())

    fun newExport(name: String) = newFile(exports, File(name).name)

    fun newPicked() = newFile(picked, "file")

    fun isExport(file: File) = file.canonicalFile.startsWith(exports.canonicalFile)

    fun delete(file: File) {
        file.canonicalFile.parentFile
            ?.takeIf { it.parentFile == exports.canonicalFile || it.parentFile == picked.canonicalFile }
            ?.deleteRecursively()
    }

    fun deleteAll() {
        exports.deleteRecursively()
        picked.deleteRecursively()
    }

    /** Another app reads a shared file whenever it wants, and never says when it is done. */
    fun deleteLater(file: File) {
        handler.postDelayed({ delete(file) }, LIFETIME_MS)
    }

    /** What a killed process left behind. */
    fun deleteLeftovers() {
        val now = System.currentTimeMillis()
        val directories = listOf(exports, picked).flatMap { it.listFiles().orEmpty().toList() }
        for (directory in directories) {
            val remainingMs = directory.lastModified() + LIFETIME_MS - now
            if (remainingMs !in 1..LIFETIME_MS) {
                directory.deleteRecursively()
            } else {
                handler.postDelayed({ directory.deleteRecursively() }, remainingMs)
            }
        }
    }

    private fun newFile(parent: File, name: String): File {
        val directory = File(parent, UUID.randomUUID().toString())
        directory.mkdirs()
        return File(directory, name)
    }

    companion object {
        /** Also in res/xml/export_file_paths.xml. */
        private const val EXPORTS = "exports"
        private const val PICKED = "picked"
        private const val LIFETIME_MS = 10 * 60 * 1000L
    }
}
