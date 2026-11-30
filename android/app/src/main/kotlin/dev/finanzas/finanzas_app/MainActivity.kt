package dev.finanzas.finanzas_app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.view.WindowManager
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.math.max
import kotlin.math.roundToInt

/// Canal "finanzas/files" (D34):
/// - pickFile: selector de documentos del sistema; devuelve nombre y bytes.
/// - pickAttachment: igual, para comprobantes (fotos o PDF); las fotos se
///   devuelven comprimidas.
/// - takePhoto: cámara del sistema; devuelve la foto comprimida.
/// - pickBackup: copia de seguridad elegida; se copia a la caché de la app
///   por partes (puede pesar decenas de MB) y se devuelve su ruta.
/// No pide permisos de almacenamiento ni de cámara: el usuario concede
/// acceso solo al archivo elegido, y la foto la toma la app de cámara.
///
/// Canal "finanzas/security" (D46):
/// - setSecure: oculta la app en "recientes" y bloquea capturas
///   (FLAG_SECURE).
///
/// Es una FlutterFragmentActivity porque la huella (local_auth) la necesita.
class MainActivity : FlutterFragmentActivity() {
    private var pending: MethodChannel.Result? = null
    private var compress = false
    private var copyToCache = false
    private var photoFile: File? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "finanzas/files")
            .setMethodCallHandler { call, result ->
                if (call.method !in setOf("pickFile", "pickAttachment", "takePhoto", "pickBackup")) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (pending != null) {
                    result.error("busy", "Ya hay un selector abierto", null)
                    return@setMethodCallHandler
                }
                try {
                    if (call.method == "takePhoto") {
                        startCamera(result)
                    } else {
                        val types = call.argument<List<String>>("mimeTypes") ?: listOf("*/*")
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(Intent.EXTRA_MIME_TYPES, types.toTypedArray())
                        }
                        compress = call.method == "pickAttachment"
                        copyToCache = call.method == "pickBackup"
                        pending = result
                        startActivityForResult(intent, PICK_FILE)
                    }
                } catch (e: ActivityNotFoundException) {
                    pending = null
                    result.error("unavailable", "No hay una app para hacer esto", null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "finanzas/security")
            .setMethodCallHandler { call, result ->
                if (call.method != "setSecure") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (call.argument<Boolean>("enabled") == true) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                }
                result.success(null)
            }
    }

    private fun startCamera(result: MethodChannel.Result) {
        val dir = File(cacheDir, "camera").apply { mkdirs() }
        val file = File(dir, "foto-${System.currentTimeMillis()}.jpg")
        val uri = FileProvider.getUriForFile(this, "$packageName.camera", file)
        val intent = Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
            putExtra(MediaStore.EXTRA_OUTPUT, uri)
            addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
        }
        photoFile = file
        pending = result
        startActivityForResult(intent, TAKE_PHOTO)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_FILE && requestCode != TAKE_PHOTO) return
        val result = pending ?: return
        pending = null
        if (requestCode == TAKE_PHOTO) {
            val file = photoFile
            photoFile = null
            onPhoto(result, resultCode, file)
            return
        }
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            copyToCache = false
            result.success(null)
            return
        }
        if (copyToCache) {
            copyToCache = false
            try {
                result.success(copyBackup(uri))
            } catch (e: Exception) {
                result.error("read", e.message, null)
            }
            return
        }
        try {
            val name = displayName(uri)
            val mime = contentResolver.getType(uri) ?: "application/octet-stream"
            if (compress && mime.startsWith("image/")) {
                val bytes = compressImage(uri)
                if (bytes == null) {
                    result.error("read", "No se pudo leer la imagen", null)
                    return
                }
                result.success(
                    mapOf("name" to jpgName(name), "mimeType" to "image/jpeg", "bytes" to bytes)
                )
                return
            }
            val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
            if (bytes == null) {
                result.error("read", "No se pudo leer el archivo", null)
                return
            }
            if (bytes.size > MAX_BYTES) {
                result.error("size", "El archivo es demasiado grande (máx. 20 MB)", null)
                return
            }
            result.success(mapOf("name" to name, "mimeType" to mime, "bytes" to bytes))
        } catch (e: Exception) {
            result.error("read", e.message, null)
        }
    }

    private fun onPhoto(result: MethodChannel.Result, resultCode: Int, file: File?) {
        try {
            if (resultCode != Activity.RESULT_OK || file == null || !file.exists() ||
                file.length() == 0L
            ) {
                result.success(null)
                return
            }
            val bytes = compressImage(Uri.fromFile(file))
            if (bytes == null) {
                result.error("read", "No se pudo leer la foto", null)
                return
            }
            result.success(
                mapOf("name" to file.name, "mimeType" to "image/jpeg", "bytes" to bytes)
            )
        } catch (e: Exception) {
            result.error("read", e.message, null)
        } finally {
            // La foto original no se conserva: solo la versión comprimida.
            file?.delete()
        }
    }

    /// Reduce la imagen a MAX_SIDE px en su lado mayor, corrige la
    /// orientación y la guarda como JPEG de calidad JPEG_QUALITY.
    private fun compressImage(uri: Uri): ByteArray? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sample = 1
        while (max(bounds.outWidth, bounds.outHeight) / (sample * 2) >= MAX_SIDE) sample *= 2
        val options = BitmapFactory.Options().apply { inSampleSize = sample }
        var bitmap = contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, options)
        } ?: return null

        val matrix = Matrix()
        val scale = MAX_SIDE.toFloat() / max(bitmap.width, bitmap.height)
        if (scale < 1f) matrix.postScale(scale, scale)
        val orientation = contentResolver.openInputStream(uri)?.use {
            ExifInterface(it).getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL,
            )
        } ?: ExifInterface.ORIENTATION_NORMAL
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
        }
        if (!matrix.isIdentity) {
            val transformed = Bitmap.createBitmap(
                bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true,
            )
            if (transformed != bitmap) bitmap.recycle()
            bitmap = transformed
        }
        return ByteArrayOutputStream().use { out ->
            bitmap.compress(Bitmap.CompressFormat.JPEG, JPEG_QUALITY, out)
            bitmap.recycle()
            out.toByteArray()
        }
    }

    /// Copia el archivo elegido a cache/respaldo-entrante (vaciada antes)
    /// sin cargarlo entero en memoria y devuelve la ruta.
    private fun copyBackup(uri: Uri): String {
        val dir = File(cacheDir, "respaldo-entrante")
        dir.deleteRecursively()
        dir.mkdirs()
        val safeName = displayName(uri).replace(Regex("[^A-Za-z0-9._-]"), "_")
        val target = File(dir, safeName.ifBlank { "copia" })
        val input = contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("No se pudo leer el archivo")
        input.use { source -> target.outputStream().use { source.copyTo(it) } }
        return target.absolutePath
    }

    private fun jpgName(name: String): String {
        val dot = name.lastIndexOf('.')
        return (if (dot > 0) name.substring(0, dot) else name) + ".jpg"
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
        private const val TAKE_PHOTO = 4202
        private const val MAX_BYTES = 20 * 1024 * 1024
        private const val MAX_SIDE = 1600
        private const val JPEG_QUALITY = 80
    }
}
