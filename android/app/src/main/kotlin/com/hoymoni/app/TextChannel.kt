package com.hoymoni.app

import android.content.Context
import android.net.Uri
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.mlkit.common.MlKit
import com.google.mlkit.common.MlKitException
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File

/// Canal "finanzas/text" (D103): lee el texto de una imagen con ML Kit, en el
/// teléfono y sin internet. El modelo de letras latinas lo trae Google Play (al
/// instalar la app o, si no alcanzó, al primer uso). La imagen la eligió la
/// persona (foto, pantallazo o página de un PDF); nada sale del teléfono y el
/// texto no se guarda aquí.
/// - readText(path): una lista con cada línea y su caja
///   {text, left, top, right, bottom}, en píxeles de la imagen. Error
///   "downloading" si Google Play aún no tiene el lector (ya se le pidió).
class TextChannel(private val context: Context) {
    private var channel: MethodChannel? = null

    fun attach(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "finanzas/text").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "readText" -> readText(call.argument<String>("path"), result)
                    else -> result.notImplemented()
                }
            }
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }

    private fun readText(path: String?, result: MethodChannel.Result) {
        val file = path?.let(::File)
        if (file == null || !file.isFile) {
            return result.error("unreadable", "No se encontró la imagen.", null)
        }
        // Su arranque automático está quitado del manifiesto (D66).
        MlKit.initialize(context.applicationContext)
        val image = try {
            InputImage.fromFilePath(context, Uri.fromFile(file))
        } catch (e: Exception) {
            return result.error("unreadable", "No se pudo abrir la imagen.", null)
        }
        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        recognizer.process(image)
            .addOnSuccessListener { text ->
                val lines = buildList {
                    for (block in text.textBlocks) {
                        for (line in block.lines) {
                            val box = line.boundingBox ?: continue
                            add(
                                mapOf(
                                    "text" to line.text,
                                    "left" to box.left,
                                    "top" to box.top,
                                    "right" to box.right,
                                    "bottom" to box.bottom,
                                ),
                            )
                        }
                    }
                }
                result.success(lines)
            }
            .addOnFailureListener { e ->
                if (e is MlKitException && e.errorCode == MlKitException.UNAVAILABLE) {
                    // Aún no está el lector: se le pide a Google Play ya.
                    val pending = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                    ModuleInstall.getClient(context)
                        .installModules(ModuleInstallRequest.newBuilder().addApi(pending).build())
                        .addOnCompleteListener { pending.close() }
                    result.error("downloading", "El lector se está descargando.", null)
                } else {
                    result.error("unreadable", "No se pudo leer la imagen.", null)
                }
            }
            .addOnCompleteListener { recognizer.close() }
    }
}
