package dev.finanzas.finanzas_app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/// Canal "finanzas/files": abre el selector de documentos del sistema y
/// devuelve el nombre y los bytes del archivo elegido. No pide permisos de
/// almacenamiento: el usuario concede acceso solo a ese archivo.
class MainActivity : FlutterActivity() {
    private var pending: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "finanzas/files")
            .setMethodCallHandler { call, result ->
                if (call.method != "pickFile") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (pending != null) {
                    result.error("busy", "Ya hay un selector abierto", null)
                    return@setMethodCallHandler
                }
                val types = call.argument<List<String>>("mimeTypes") ?: listOf("*/*")
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "*/*"
                    putExtra(Intent.EXTRA_MIME_TYPES, types.toTypedArray())
                }
                pending = result
                startActivityForResult(intent, PICK_FILE)
            }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_FILE) return
        val result = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        try {
            val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
            if (bytes == null) {
                result.error("read", "No se pudo leer el archivo", null)
                return
            }
            if (bytes.size > MAX_BYTES) {
                result.error("size", "El archivo es demasiado grande (máx. 20 MB)", null)
                return
            }
            result.success(mapOf("name" to displayName(uri), "bytes" to bytes))
        } catch (e: Exception) {
            result.error("read", e.message, null)
        }
    }

    private fun displayName(uri: Uri): String {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val name = cursor.getString(0)
                    if (!name.isNullOrBlank()) return name
                }
            }
        return uri.lastPathSegment ?: "archivo"
    }

    companion object {
        private const val PICK_FILE = 4201
        private const val MAX_BYTES = 20 * 1024 * 1024
    }
}
