package com.hoymoni.app

import android.content.Context
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.core.content.ContextCompat
import com.google.common.util.concurrent.ListenableFuture
import com.google.mlkit.common.MlKit
import com.google.mlkit.genai.common.DownloadCallback
import com.google.mlkit.genai.common.FeatureStatus
import com.google.mlkit.genai.prompt.Generation
import com.google.mlkit.genai.prompt.java.GenerativeModelFutures
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/// Canal "finanzas/ai" (D66, capa 3): la IA que algunos teléfonos traen por
/// dentro (Gemini Nano). Corre en el teléfono; nada sale de él.
/// - status: "unavailable", "downloadable", "downloading" o "ready".
/// - download: le pide a Android que la descargue.
/// - ask: su respuesta a un texto, o nada si no pudo.
///
/// La librería pide Android 8, y la app funciona desde Android 7: por eso se
/// carga solo si se puede, y nunca al abrir la app.
class DeviceAi(private val context: Context, messenger: BinaryMessenger) {
    private var model: LocalModel? = null

    init {
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) {
                result.success(null)
                return@setMethodCallHandler
            }
            try {
                val local = model ?: LocalModel(context).also { model = it }
                when (call.method) {
                    "status" -> local.status(result)
                    "download" -> local.download(result)
                    "ask" -> local.ask(call.arguments as String, result)
                    else -> result.notImplemented()
                }
            } catch (e: Throwable) {
                // Un teléfono sin esta función no puede tumbar la app.
                result.success(null)
            }
        }
    }

    fun close() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) model?.close()
        model = null
    }

    private companion object {
        const val CHANNEL = "finanzas/ai"
    }
}

@RequiresApi(Build.VERSION_CODES.O)
private class LocalModel(context: Context) {
    private val main = ContextCompat.getMainExecutor(context)
    private val model: GenerativeModelFutures

    init {
        // A mano: el arranque automático de la librería está quitado del
        // manifiesto para no demorar la apertura de la app.
        MlKit.initialize(context.applicationContext)
        model = GenerativeModelFutures.from(Generation.getClient())
    }

    fun status(result: MethodChannel.Result) = model.checkStatus().then(result) {
        when (it) {
            FeatureStatus.AVAILABLE -> "ready"
            FeatureStatus.DOWNLOADING -> "downloading"
            FeatureStatus.DOWNLOADABLE -> "downloadable"
            else -> "unavailable"
        }
    }

    /// No se espera a que termine: puede tardar varios minutos.
    fun download(result: MethodChannel.Result) {
        model.download(object : DownloadCallback {})
        result.success(null)
    }

    fun ask(prompt: String, result: MethodChannel.Result) =
        model.generateContent(prompt).then(result) { it.candidates.firstOrNull()?.text }

    fun close() = model.getGenerativeModel().close()

    private fun <T> ListenableFuture<T>.then(
        result: MethodChannel.Result,
        read: (T) -> String?,
    ) = addListener({
        // Sin detalles del error: podrían traer el texto.
        result.success(runCatching { read(get()) }.getOrNull())
    }, main)
}
