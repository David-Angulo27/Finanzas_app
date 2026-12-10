package com.hoymoni.app

import android.content.Context
import android.os.Handler
import android.os.Looper
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/// Mensaje recién llegado. Vive en memoria; nunca se escribe en disco.
class Captured(val source: String, val text: String, val sender: String?, val time: Long) {
    fun toMap(): Map<String, Any?> = mapOf(
        "source" to source,
        "text" to text.take(MAX_TEXT),
        "sender" to sender?.take(MAX_SENDER),
        "time" to time,
    )

    private companion object {
        const val MAX_TEXT = 2000
        const val MAX_SENDER = 80
    }
}

/// Lleva los mensajes hasta el lector, que está en Dart (D66).
///
/// Con la app abierta, se los entrega a ella. Con la app cerrada, arranca
/// Dart sin pantalla (`captureMain`) el par de segundos que tarda en leerlos
/// y lo apaga. Así el mensaje nunca tiene que guardarse para después.
///
/// Todo ocurre en el hilo principal.
object CaptureHub {
    const val CHANNEL = "finanzas/capture"
    private const val MAX_PENDING = 50
    private const val MAX_SEEN = 200
    private const val TIMEOUT = 60_000L

    private val handler = Handler(Looper.getMainLooper())
    private val pending = ArrayDeque<Captured>()

    /// Huellas (no textos) de lo último que llegó: las apps de mensajes
    /// vuelven a publicar la misma notificación varias veces.
    private val seen = LinkedHashSet<Int>()
    private var background: FlutterEngine? = null

    /// La app, mientras está abierta.
    var app: MethodChannel? = null

    fun add(context: Context, message: Captured) {
        val mark = listOf(message.source, message.text, message.sender, message.time).hashCode()
        if (!seen.add(mark)) return
        if (seen.size > MAX_SEEN) seen.remove(seen.first())
        if (pending.size >= MAX_PENDING) pending.removeFirst()
        pending.addLast(message)
        deliver(context.applicationContext)
    }

    /// Entrega lo pendiente, una sola vez.
    fun take(): List<Map<String, Any?>> =
        pending.map { it.toMap() }.also { pending.clear() }

    private fun deliver(context: Context) {
        val open = app
        if (open != null) {
            open.invokeMethod("captured", null)
        } else if (background == null) {
            startBackground(context)
        }
    }

    private fun startBackground(context: Context) {
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(context)
            loader.ensureInitializationComplete(context, null)
            val engine = FlutterEngine(context)
            background = engine
            MethodChannel(engine.dartExecutor.binaryMessenger, CHANNEL)
                .setMethodCallHandler { call, result ->
                    when (call.method) {
                        "takeCaptures" -> result.success(take())
                        "finished" -> {
                            result.success(null)
                            handler.post { stopBackground(context, engine) }
                        }
                        else -> result.notImplemented()
                    }
                }
            engine.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "captureMain"),
            )
            handler.postDelayed({ stopBackground(context, engine) }, TIMEOUT)
        } catch (e: Exception) {
            // Sin poder leerlo, se pierde: no se guarda para después.
            background = null
            pending.clear()
        }
    }

    private fun stopBackground(context: Context, engine: FlutterEngine) {
        if (background !== engine) return
        background = null
        engine.destroy()
        // La app pudo abrirse mientras tanto: que muestre lo nuevo.
        app?.invokeMethod("changed", null)
        if (pending.isNotEmpty()) deliver(context)
    }
}
