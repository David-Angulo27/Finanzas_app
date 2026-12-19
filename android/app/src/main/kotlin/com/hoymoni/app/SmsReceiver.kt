package com.hoymoni.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import kotlin.math.abs

/// Los SMS que llegan (D76), solo si el usuario lo activó y dio el permiso.
/// Vale igual para las dos SIM. Aquí no se mira qué dice el mensaje: se lo pasa
/// en memoria a [CaptureHub], y el lector (en Dart) descarta lo que no es de un
/// banco.
class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        if (!CaptureSettings.readsSms(context)) return
        val message = read(intent) ?: return
        // Con la app cerrada leerlo toma un par de segundos: hasta entonces,
        // Android no debe apagarla.
        val pending = goAsync()
        CaptureHub.add(context, message)
        CaptureHub.whenIdle(MAX_WAIT) { pending.finish() }
        HoldWorker.start(context)
    }

    private fun read(intent: Intent): Captured? {
        val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent).orEmpty().filterNotNull()
        if (parts.isEmpty()) return null
        // Un SMS largo llega en varias partes.
        val text = parts.joinToString("") { it.messageBody.orEmpty() }
        if (text.isBlank()) return null
        return Captured(
            CaptureSettings.SMS,
            text,
            parts.first().originatingAddress,
            SmsTime.of(sent = parts.first().timestampMillis, received = System.currentTimeMillis()),
        )
    }

    private companion object {
        /// Android da 10 segundos.
        const val MAX_WAIT = 9_000L
    }
}

/// La hora de un SMS: la que le puso la red, que es la misma que queda guardada
/// en el teléfono, salvo que su reloj esté mal.
object SmsTime {
    private const val MAX_GAP = 10 * 60 * 1000L

    fun of(sent: Long, received: Long): Long =
        if (sent > 0 && abs(received - sent) <= MAX_GAP) sent else received
}
