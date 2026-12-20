package com.hoymoni.app

import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.pdf.PdfRenderer
import android.media.ExifInterface
import android.net.Uri
import android.os.ParcelFileDescriptor
import android.provider.OpenableColumns
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.core.content.FileProvider
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt
import kotlin.math.sqrt

/// Canal "finanzas/attachments" (D42, D84): los comprobantes.
/// - takePhoto: la cámara del sistema. pickPhotos: el selector de fotos de
///   Android. pickFiles: el selector de documentos. Devuelven archivos ya
///   copiados a cache/comprobantes-nuevos (las fotos, comprimidas) y los que no
///   se pudieron usar. No piden permisos: la app solo recibe lo elegido.
/// - takeLost: lo que se eligió o fotografió si Android cerró la app entretanto.
/// - thumbnail, pdfCount, pdfPage: miniaturas y páginas de un PDF.
/// - open: abre una copia del archivo con otra app.
///
/// Se crea con la actividad: los selectores se registran antes de que
/// arranque, para que Android les entregue el resultado aunque la app se haya
/// cerrado mientras tanto.
class AttachmentChannel(private val activity: FragmentActivity) {
    private val prefs by lazy {
        activity.getSharedPreferences("comprobantes", Context.MODE_PRIVATE)
    }
    private val work = Executors.newSingleThreadExecutor()
    private var pending: MethodChannel.Result? = null
    private var opening: MethodChannel.Result? = null
    private var waiting: MethodChannel.Result? = null
    private var isReading = false

    private val camera =
        activity.registerForActivityResult(ActivityResultContracts.TakePicture()) { onPhoto(it) }
    private val gallery = activity.registerForActivityResult(
        ActivityResultContracts.PickMultipleVisualMedia(MAX_ITEMS),
    ) { onPicked(it) }
    private val documents = activity.registerForActivityResult(
        ActivityResultContracts.OpenMultipleDocuments(),
    ) { onPicked(it) }
    private val viewer = activity.registerForActivityResult(
        ActivityResultContracts.StartActivityForResult(),
    ) {
        opening?.success(null)
        opening = null
    }

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, "finanzas/attachments").setMethodCallHandler { call, result ->
            when (call.method) {
                "takePhoto" -> pick(result, call.argument("target")) { startCamera() }
                "pickPhotos" -> pick(result, call.argument("target")) {
                    gallery.launch(PickVisualMediaRequest(PickVisualMedia.ImageOnly))
                }
                "pickFiles" -> pick(result, call.argument("target")) {
                    documents.launch(
                        call.argument<List<String>>("mimeTypes").orEmpty().toTypedArray(),
                    )
                }
                "takeLost" -> if (isReading) {
                    waiting?.success(null)
                    waiting = result
                } else {
                    result.success(readLost())
                }
                "thumbnail" -> inBackground(result) {
                    thumbnail(
                        File(call.argument<String>("path")!!),
                        File(call.argument<String>("target")!!),
                        call.argument<Boolean>("pdf") ?: false,
                    )
                }
                "pdfCount" -> inBackground(result) {
                    withPdf(File(call.argument<String>("path")!!)) { it.pageCount }
                }
                "pdfPage" -> inBackground(result) {
                    pdfPage(
                        File(call.argument<String>("path")!!),
                        call.argument<Int>("page")!!,
                        call.argument<Int>("width")!!,
                    )
                }
                "open" -> open(
                    File(call.argument<String>("path")!!),
                    call.argument<String>("name")!!,
                    call.argument<String>("mimeType")!!,
                    result,
                )
                else -> result.notImplemented()
            }
        }
    }

    /// La pantalla se cerró: nadie espera ya esas respuestas.
    fun detach() {
        pending = null
        opening = null
        waiting = null
    }

    // ------------------------------------------------- Cámara y selectores

    private fun pick(result: MethodChannel.Result, target: String?, start: () -> Unit) {
        if (pending != null) {
            result.error("busy", "Ya hay un selector abierto", null)
            return
        }
        pending = result
        // En disco: si Android cierra la app, al volver sigue ahí.
        prefs.edit().putString(TARGET, target).remove(PHOTO).commit()
        try {
            start()
        } catch (e: ActivityNotFoundException) {
            pending = null
            result.error("unavailable", "No hay una app para hacer esto", null)
        }
    }

    private fun startCamera() {
        val dir = File(activity.cacheDir, "camera").apply { mkdirs() }
        val file = File(dir, "foto-${System.currentTimeMillis()}.jpg")
        prefs.edit().putString(PHOTO, file.path).commit()
        camera.launch(FileProvider.getUriForFile(activity, authority, file))
    }

    private fun onPhoto(taken: Boolean) {
        val file = prefs.getString(PHOTO, null)?.let(::File)
        if (!taken || file == null || file.length() == 0L) {
            file?.delete()
            return finish(emptyList(), emptyList())
        }
        read(listOf(Uri.fromFile(file))) {
            // La foto original no se conserva: solo la comprimida.
            file.delete()
        }
    }

    private fun onPicked(uris: List<Uri>) {
        if (uris.isEmpty()) finish(emptyList(), emptyList()) else read(uris) {}
    }

    private fun read(uris: List<Uri>, after: () -> Unit) {
        isReading = true
        work.execute {
            val files = mutableListOf<Map<String, Any>>()
            val skipped = mutableListOf<Map<String, Any>>()
            for (uri in uris) {
                val name = displayName(uri)
                try {
                    files.add(copy(uri, name))
                } catch (e: TooBigException) {
                    skipped.add(mapOf("name" to name, "size" to e.size))
                } catch (e: Throwable) {
                    // También OutOfMemoryError, con una imagen enorme.
                    skipped.add(mapOf("name" to name))
                }
            }
            after()
            activity.runOnUiThread {
                isReading = false
                finish(files, skipped)
            }
        }
    }

    private fun finish(files: List<Map<String, Any>>, skipped: List<Map<String, Any>>) {
        val result = pending
        pending = null
        if (result != null) {
            result.success(mapOf("files" to files, "skipped" to skipped))
        } else if (files.isNotEmpty()) {
            // Quien lo pidió ya no existe: se guarda para cuando la app abra.
            val lost = JSONObject()
                .put("target", prefs.getString(TARGET, null))
                .put("files", JSONArray(files.map { JSONObject(it) }))
            prefs.edit().putString(LOST, lost.toString()).commit()
        }
        waiting?.success(readLost())
        waiting = null
    }

    private fun readLost(): Map<String, Any?>? {
        val text = prefs.getString(LOST, null) ?: return null
        prefs.edit().remove(LOST).commit()
        val json = JSONObject(text)
        val files = json.getJSONArray("files")
        return mapOf(
            "target" to json.optString("target").ifEmpty { null },
            "files" to List(files.length()) {
                val file = files.getJSONObject(it)
                mapOf(
                    "name" to file.getString("name"),
                    "mimeType" to file.getString("mimeType"),
                    "path" to file.getString("path"),
                    "size" to file.getLong("size"),
                )
            },
        )
    }

    /// Copia lo elegido a la carpeta de los nuevos: las fotos comprimidas, lo
    /// demás tal cual y sin pasar de MAX_BYTES.
    private fun copy(uri: Uri, name: String): Map<String, Any> {
        val dir = File(activity.cacheDir, "comprobantes-nuevos").apply { mkdirs() }
        val target = File(dir, UUID.randomUUID().toString())
        val mime = activity.contentResolver.getType(uri)
            ?: if (uri.scheme == "file") "image/jpeg" else "application/octet-stream"
        val isImage = mime.startsWith("image/")
        try {
            if (isImage) {
                compress(uri, target)
            } else {
                sizeOf(uri)?.let { if (it > MAX_BYTES) throw TooBigException(it) }
                copyBytes(uri, target)
            }
        } catch (e: Throwable) {
            target.delete()
            throw e
        }
        return mapOf(
            "name" to if (isImage) jpgName(name) else name,
            "mimeType" to if (isImage) "image/jpeg" else mime,
            "path" to target.path,
            "size" to target.length(),
        )
    }

    private fun copyBytes(uri: Uri, target: File) {
        val input = activity.contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("No se pudo leer")
        input.use { source ->
            target.outputStream().use { output ->
                val buffer = ByteArray(64 * 1024)
                var total = 0L
                while (true) {
                    val count = source.read(buffer)
                    if (count < 0) break
                    total += count
                    // No todos los proveedores dicen el tamaño antes.
                    if (total > MAX_BYTES) throw TooBigException(total)
                    output.write(buffer, 0, count)
                }
            }
        }
    }

    // ------------------------------------------------------------ Imágenes

    /// Reduce la foto, corrige la orientación y la guarda como JPEG, sin los
    /// datos de la cámara ni la ubicación.
    private fun compress(uri: Uri, target: File) {
        fun open() = activity.contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("No se pudo leer")

        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        open().use { BitmapFactory.decodeStream(it, null, bounds) }
        check(bounds.outWidth > 0 && bounds.outHeight > 0) { "No es una imagen" }
        val scale = scaleFor(bounds.outWidth, bounds.outHeight)
        val options = BitmapFactory.Options().apply { inSampleSize = sampleFor(scale) }
        val decoded = open().use { BitmapFactory.decodeStream(it, null, options) }
            ?: throw IllegalStateException("No es una imagen")
        val orientation = runCatching {
            open().use {
                ExifInterface(it).getAttributeInt(
                    ExifInterface.TAG_ORIENTATION,
                    ExifInterface.ORIENTATION_NORMAL,
                )
            }
        }.getOrDefault(ExifInterface.ORIENTATION_NORMAL)
        save(decoded, scale * bounds.outWidth / decoded.width, orientation, target, QUALITY)
    }

    /// Lado mayor de 1600 px; pero en una imagen alargada (un pantallazo, un
    /// recibo largo) el ancho no baja de 1080, para que se siga leyendo.
    private fun scaleFor(width: Int, height: Int): Float {
        val byLong = LONG_SIDE / max(width, height)
        val byShort = SHORT_SIDE / min(width, height)
        val scale = min(1f, max(byLong, byShort))
        val pixels = width * scale * (height * scale)
        return if (pixels > MAX_PIXELS) scale * sqrt(MAX_PIXELS / pixels) else scale
    }

    private fun sampleFor(scale: Float): Int {
        var sample = 1
        while (scale * sample * 2 <= 1f) sample *= 2
        return sample
    }

    private fun save(source: Bitmap, scale: Float, orientation: Int, target: File, quality: Int) {
        val matrix = Matrix()
        if (scale < 1f) matrix.postScale(scale, scale)
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
        }
        var bitmap = source
        fun replace(next: Bitmap) {
            if (next != bitmap) bitmap.recycle()
            bitmap = next
        }
        if (!matrix.isIdentity) {
            replace(Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true))
        }
        // JPEG no tiene transparencia: sin esto, el fondo quedaría negro.
        if (bitmap.hasAlpha()) {
            val opaque = Bitmap.createBitmap(bitmap.width, bitmap.height, Bitmap.Config.ARGB_8888)
            Canvas(opaque).apply {
                drawColor(Color.WHITE)
                drawBitmap(bitmap, 0f, 0f, null)
            }
            replace(opaque)
        }
        target.parentFile?.mkdirs()
        target.outputStream().use { bitmap.compress(Bitmap.CompressFormat.JPEG, quality, it) }
        bitmap.recycle()
    }

    private fun thumbnail(source: File, target: File, isPdf: Boolean): Boolean {
        if (isPdf) {
            val page = withPdf(source) { render(it, 0, THUMBNAIL) }
            save(page, 1f, ExifInterface.ORIENTATION_NORMAL, target, THUMBNAIL_QUALITY)
            return true
        }
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(source.path, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return false
        val scale = min(1f, THUMBNAIL.toFloat() / min(bounds.outWidth, bounds.outHeight))
        val options = BitmapFactory.Options().apply { inSampleSize = sampleFor(scale) }
        var bitmap = BitmapFactory.decodeFile(source.path, options) ?: return false
        // Se ve recortada en un cuadrado: de un recibo largo basta el comienzo.
        val longest = min(bitmap.width, bitmap.height) * 2
        if (bitmap.height > longest) {
            val cut = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, longest)
            bitmap.recycle()
            bitmap = cut
        }
        save(
            bitmap,
            min(1f, THUMBNAIL.toFloat() / min(bitmap.width, bitmap.height)),
            ExifInterface.ORIENTATION_NORMAL,
            target,
            THUMBNAIL_QUALITY,
        )
        return true
    }

    // ----------------------------------------------------------------- PDF

    private fun <T> withPdf(file: File, action: (PdfRenderer) -> T): T =
        ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY).use { descriptor ->
            PdfRenderer(descriptor).use(action)
        }

    private fun render(pdf: PdfRenderer, index: Int, width: Int): Bitmap =
        pdf.openPage(index).use { page ->
            // Una página muy larga no puede pasar de lo que cabe en memoria.
            val ratio = page.height.toFloat() / page.width
            val shown = min(width.toFloat(), sqrt(MAX_PIXELS / ratio)).roundToInt().coerceAtLeast(1)
            val height = (shown * ratio).roundToInt().coerceAtLeast(1)
            val bitmap = Bitmap.createBitmap(shown, height, Bitmap.Config.ARGB_8888)
            bitmap.eraseColor(Color.WHITE)
            page.render(bitmap, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            bitmap
        }

    private fun pdfPage(file: File, index: Int, width: Int): ByteArray {
        val bitmap = withPdf(file) { render(it, index, width) }
        return ByteArrayOutputStream().use { out ->
            bitmap.compress(Bitmap.CompressFormat.JPEG, PAGE_QUALITY, out)
            bitmap.recycle()
            out.toByteArray()
        }
    }

    // ------------------------------------------------------------- Abrir

    /// La otra app recibe una copia con su nombre, y solo para leerla.
    private fun open(file: File, name: String, mime: String, result: MethodChannel.Result) {
        if (opening != null) {
            result.error("busy", "Ya se está abriendo un archivo", null)
            return
        }
        try {
            val dir = File(activity.cacheDir, "compartir").apply { mkdirs() }
            val copy = file.copyTo(File(dir, name), overwrite = true)
            val intent = Intent(Intent.ACTION_VIEW)
                .setDataAndType(FileProvider.getUriForFile(activity, authority, copy), mime)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            opening = result
            viewer.launch(intent)
        } catch (e: ActivityNotFoundException) {
            opening = null
            result.error("unavailable", "No hay una app para abrir este archivo", null)
        } catch (e: Exception) {
            opening = null
            result.error("open", "No se pudo abrir el archivo", null)
        }
    }

    // -------------------------------------------------------------- Ayudas

    private val authority get() = "${activity.packageName}.files"

    private fun inBackground(result: MethodChannel.Result, action: () -> Any?) {
        work.execute {
            val value = try {
                Result.success(action())
            } catch (e: Throwable) {
                Result.failure(e)
            }
            activity.runOnUiThread {
                value.fold(
                    { result.success(it) },
                    // Solo el tipo: un PDF con contraseña da SecurityException.
                    { result.error("read", it.javaClass.simpleName, null) },
                )
            }
        }
    }

    private fun displayName(uri: Uri): String {
        if (uri.scheme == "file") return uri.lastPathSegment ?: "foto.jpg"
        return column(uri, OpenableColumns.DISPLAY_NAME) { getString(it) }
            ?.takeIf { it.isNotBlank() }
            ?: uri.lastPathSegment
            ?: "archivo"
    }

    private fun sizeOf(uri: Uri): Long? =
        column(uri, OpenableColumns.SIZE) { if (isNull(it)) null else getLong(it) }

    private fun <T> column(uri: Uri, name: String, read: android.database.Cursor.(Int) -> T?): T? =
        runCatching {
            activity.contentResolver.query(uri, arrayOf(name), null, null, null)?.use {
                if (it.moveToFirst()) it.read(0) else null
            }
        }.getOrNull()

    private fun jpgName(name: String): String {
        val dot = name.lastIndexOf('.')
        return (if (dot > 0) name.substring(0, dot) else name) + ".jpg"
    }

    private class TooBigException(val size: Long) : Exception()

    private companion object {
        const val PHOTO = "foto"
        const val TARGET = "movimiento"
        const val LOST = "recuperado"
        const val MAX_ITEMS = 10
        const val MAX_BYTES = 10L * 1024 * 1024
        const val LONG_SIDE = 1600f
        const val SHORT_SIDE = 1080f
        const val MAX_PIXELS = 12_000_000f
        const val QUALITY = 80
        const val THUMBNAIL = 320
        const val THUMBNAIL_QUALITY = 75
        const val PAGE_QUALITY = 90
    }
}
