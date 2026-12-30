// Part 9 Gallery channel + Part 10 Open-With + Part 11 direct share.
// NOTE: Is file me package line NAHI hai — workflow generated MainActivity.kt
// ki package line iske upar jod kar splice karta hai.
import android.content.ContentValues
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.provider.OpenableColumns
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterFragmentActivity() {
    private var openChannel: MethodChannel? = null
    private var pendingOpen: Map<String, Any?>? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        handleIntent(intent, initial = true)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent, initial = false)
    }

    private fun handleIntent(intent: Intent?, initial: Boolean) {
        try {
            if (intent == null || intent.action != Intent.ACTION_VIEW) return
            val uri = intent.data ?: return
            var name = "document.pdf"
            contentResolver.query(uri, null, null, null, null)?.use { c ->
                val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0 && c.moveToFirst()) {
                    c.getString(idx)?.let { if (it.isNotBlank()) name = it }
                }
            }
            if (!name.lowercase().endsWith(".pdf")) name = "$name.pdf"
            val dir = File(cacheDir, "openwith")
            if (!dir.exists()) dir.mkdirs()
            val dest = File(dir, name.replace(Regex("[^A-Za-z0-9._ -]"), "-"))
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(dest).use { input.copyTo(it) }
            } ?: return
            val payload = mapOf<String, Any?>(
                "path" to dest.absolutePath,
                "uri" to uri.toString(),
                "name" to name
            )
            pendingOpen = payload
            if (!initial) {
                openChannel?.invokeMethod("openPdf", payload)
            }
        } catch (e: Exception) {
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        openChannel = MethodChannel(messenger, "pdftools/openwith")
        openChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitial" -> {
                    val p = pendingOpen
                    pendingOpen = null
                    result.success(p)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(messenger, "pdf_tools_shubh/share")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "shareDirect" -> {
                            val path = call.argument<String>("path")
                                ?: throw IllegalArgumentException("path nahi mila")
                            val pkg = call.argument<String>("package")
                                ?: throw IllegalArgumentException("package nahi mila")
                            val mime = call.argument<String>("mime")
                                ?: "application/pdf"
                            shareDirect(path, pkg, mime)
                            result.success(true)
                        }
                        "writeUri" -> {
                            val uri = call.argument<String>("uri")
                                ?: throw IllegalArgumentException("uri nahi mila")
                            val path = call.argument<String>("path")
                                ?: throw IllegalArgumentException("path nahi mila")
                            val bytes = File(path).readBytes()
                            contentResolver.openOutputStream(Uri.parse(uri), "wt")
                                ?.use { it.write(bytes) }
                                ?: throw IllegalStateException("Original file me likh nahi paye")
                            result.success(true)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("SHARE_FAILED", e.message, null)
                }
            }

        MethodChannel(messenger, "pdf_tools_shubh/gallery")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "saveImage" -> {
                        try {
                            val bytes = call.argument<ByteArray>("bytes")
                                ?: throw IllegalArgumentException("bytes nahi mile")
                            val name = call.argument<String>("name") ?: "image.jpg"
                            val folder = call.argument<String>("folder") ?: "PDF Tools"
                            result.success(saveImage(bytes, name, folder))
                        } catch (e: Exception) {
                            result.error("SAVE_FAILED", e.message, null)
                        }
                    }
                    "open" -> {
                        try {
                            val uri = call.argument<String>("uri")
                                ?: throw IllegalArgumentException("uri nahi mila")
                            openImage(uri)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("OPEN_FAILED", e.message, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun shareDirect(path: String, pkg: String, mime: String) {
        val file = File(path)
        val uri = FileProvider.getUriForFile(
            this, "${packageName}.fileprovider", file)
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            setPackage(pkg)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        if (packageManager.resolveActivity(intent, 0) == null) {
            throw IllegalStateException("App installed nahi hai")
        }
        startActivity(intent)
    }

    private fun saveImage(bytes: ByteArray, name: String, folder: String): String {
        val safeName = if (name.lowercase().endsWith(".jpg") || name.lowercase().endsWith(".jpeg")) name else "$name.jpg"
        val relPath = "Pictures/PDF Tools/$folder"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val values = ContentValues().apply {
                put(MediaStore.Images.Media.DISPLAY_NAME, safeName)
                put(MediaStore.Images.Media.MIME_TYPE, "image/jpeg")
                put(MediaStore.Images.Media.RELATIVE_PATH, relPath)
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
            val collection = MediaStore.Images.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
            val uri = contentResolver.insert(collection, values)
                ?: throw IllegalStateException("Gallery me jagah nahi bani")
            contentResolver.openOutputStream(uri)?.use { it.write(bytes) }
                ?: throw IllegalStateException("Gallery me likh nahi paye")
            values.clear()
            values.put(MediaStore.Images.Media.IS_PENDING, 0)
            contentResolver.update(uri, values, null, null)
            return uri.toString()
        } else {
            @Suppress("DEPRECATION")
            val base = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_PICTURES)
            val dir = File(base, "PDF Tools/$folder")
            if (!dir.exists()) dir.mkdirs()
            val file = File(dir, safeName)
            FileOutputStream(file).use { it.write(bytes) }
            MediaScannerConnection.scanFile(this, arrayOf(file.absolutePath), arrayOf("image/jpeg"), null)
            return file.absolutePath
        }
    }

    private fun openImage(uriString: String) {
        val uri: Uri = if (uriString.startsWith("content://")) {
            Uri.parse(uriString)
        } else {
            val gallery = Intent(Intent.ACTION_VIEW).apply {
                type = "image/*"
                flags = Intent.FLAG_ACTIVITY_NEW_TASK
            }
            startActivity(gallery)
            return
        }
        val intent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(uri, "image/jpeg")
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            flags = flags or Intent.FLAG_ACTIVITY_NEW_TASK
        }
        startActivity(Intent.createChooser(intent, "Image kholo"))
    }
}
