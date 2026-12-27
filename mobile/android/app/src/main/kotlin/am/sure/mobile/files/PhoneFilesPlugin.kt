package am.sure.mobile.files

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.PluginRegistry
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.util.concurrent.Executors

/** Android's own file picker, save dialog and share sheet, which need no storage permission. */
class PhoneFilesPlugin :
    FlutterPlugin,
    ActivityAware,
    MethodChannel.MethodCallHandler,
    PluginRegistry.ActivityResultListener {

    private class TooLargeException : IOException()

    /** What the user is asked for in another activity. */
    private class Question(val result: MethodChannel.Result, val onAnswer: (Uri) -> Any?)

    private lateinit var context: Context
    private lateinit var files: TemporaryFiles
    private lateinit var channel: MethodChannel
    private val executor = Executors.newSingleThreadExecutor()
    private val mainThread = Handler(Looper.getMainLooper())
    private var activityBinding: ActivityPluginBinding? = null
    private var question: Question? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        context = binding.applicationContext
        files = TemporaryFiles(context)
        files.deleteLeftovers()
        channel = MethodChannel(binding.binaryMessenger, "am.sure.mobile/files")
        channel.setMethodCallHandler(this)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        executor.shutdown()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        activityBinding = binding
        binding.addActivityResultListener(this)
    }

    override fun onDetachedFromActivity() {
        activityBinding?.removeActivityResultListener(this)
        activityBinding = null
    }

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) = onAttachedToActivity(binding)

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "pick" -> pick(call.argument<List<String>>("mimeTypes")!!, call.argument<Number>("maxBytes")!!.toLong(), result)
                "newExport" -> result.success(files.newExport(call.argument<String>("name")!!).path)
                "save" -> save(exportOf(call), call.argument<String>("mimeType")!!, result)
                "open" -> open(exportOf(call), call.argument<String>("mimeType")!!, result)
                "share" -> share(exportOf(call), call.argument<String>("mimeType")!!, result)
                "delete" -> {
                    files.delete(File(call.argument<String>("path")!!))
                    result.success(null)
                }
                "deleteAll" -> {
                    files.deleteAll()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (e: ActivityNotFoundException) {
            question = null
            result.error(UNAVAILABLE, null, null)
        }
    }

    private fun exportOf(call: MethodCall): File {
        val file = File(call.argument<String>("path")!!)
        require(files.isExport(file)) { "Not an export" }
        return file
    }

    private fun pick(mimeTypes: List<String>, maxBytes: Long, result: MethodChannel.Result) {
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType("*/*")
            .putExtra(Intent.EXTRA_MIME_TYPES, mimeTypes.toTypedArray())
        ask(intent, Question(result) { uri -> copyPicked(uri, maxBytes) })
    }

    private fun save(file: File, mimeType: String, result: MethodChannel.Result) {
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
            .addCategory(Intent.CATEGORY_OPENABLE)
            .setType(mimeType)
            .putExtra(Intent.EXTRA_TITLE, file.name)
        ask(
            intent,
            Question(result) { uri ->
                try {
                    write(file, uri)
                } catch (e: Exception) {
                    // Half an export would pass for a whole one
                    runCatching { DocumentsContract.deleteDocument(context.contentResolver, uri) }
                    throw e
                }
                true
            },
        )
    }

    private fun write(file: File, uri: Uri) {
        val target = context.contentResolver.openOutputStream(uri, "wt") ?: throw IOException()
        target.use { output -> file.inputStream().use { it.copyTo(output) } }
    }

    private fun open(file: File, mimeType: String, result: MethodChannel.Result) {
        val intent = Intent(Intent.ACTION_VIEW)
            .setDataAndType(uriOf(file), mimeType)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        handOver(file, intent, result)
    }

    private fun share(file: File, mimeType: String, result: MethodChannel.Result) {
        val uri = uriOf(file)
        val intent = Intent(Intent.ACTION_SEND)
            .setType(mimeType)
            .putExtra(Intent.EXTRA_STREAM, uri)
            .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        // The share sheet only passes the permission on for what is in the clip data
        intent.clipData = ClipData.newRawUri(null, uri)
        handOver(file, Intent.createChooser(intent, null), result)
    }

    private fun uriOf(file: File): Uri = FileProvider.getUriForFile(context, "${context.packageName}.exports", file)

    private fun handOver(file: File, intent: Intent, result: MethodChannel.Result) {
        val activity = activityBinding?.activity ?: return result.error(UNAVAILABLE, null, null)
        activity.startActivity(intent)
        files.deleteLater(file)
        result.success(null)
    }

    private fun ask(intent: Intent, next: Question) {
        val activity = activityBinding?.activity
        if (activity == null || question != null) return next.result.error(UNAVAILABLE, null, null)
        question = next
        activity.startActivityForResult(intent, REQUEST_CODE)
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != REQUEST_CODE) return false
        val answered = question ?: return true
        question = null

        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            answered.result.success(null)
            return true
        }
        executor.execute {
            val answer = runCatching {
                if (uri.scheme != ContentResolver.SCHEME_CONTENT) throw IOException()
                answered.onAnswer(uri)
            }
            mainThread.post { deliver(answer, answered.result) }
        }
        return true
    }

    private fun deliver(answer: Result<Any?>, result: MethodChannel.Result) {
        when (answer.exceptionOrNull()) {
            null -> result.success(answer.getOrNull())
            is TooLargeException -> result.error("too_large", null, null)
            else -> result.error("failed", null, null)
        }
    }

    private fun copyPicked(uri: Uri, maxBytes: Long): Map<String, Any> {
        val name = nameOf(uri)
        val file = files.newPicked()
        try {
            val source = context.contentResolver.openInputStream(uri) ?: throw IOException()
            source.use { copyAtMost(maxBytes, it, file) }
        } catch (e: Exception) {
            files.delete(file)
            throw e
        }
        return mapOf("path" to file.path, "name" to name, "size" to file.length())
    }

    private fun nameOf(uri: Uri): String {
        val columns = arrayOf(OpenableColumns.DISPLAY_NAME)
        val name = context.contentResolver.query(uri, columns, null, null, null)?.use { cursor ->
            if (cursor.moveToFirst()) cursor.getString(0) else null
        }
        return name ?: uri.lastPathSegment.orEmpty()
    }

    // The size a provider names can be missing or wrong
    private fun copyAtMost(maxBytes: Long, source: InputStream, file: File) {
        file.outputStream().use { target ->
            val buffer = ByteArray(DEFAULT_BUFFER_SIZE)
            var copied = 0L
            while (true) {
                val count = source.read(buffer)
                if (count < 0) return
                copied += count
                if (copied > maxBytes) throw TooLargeException()
                target.write(buffer, 0, count)
            }
        }
    }

    private companion object {
        const val REQUEST_CODE = 0x5F1E
        const val UNAVAILABLE = "unavailable"
    }
}
