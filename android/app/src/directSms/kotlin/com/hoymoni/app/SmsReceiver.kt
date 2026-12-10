package com.hoymoni.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony

/// Lectura directa de SMS (D66). Solo existe en las compilaciones que la
/// piden (ver el AndroidManifest.xml de esta carpeta).
class SmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION) return
        if (!CaptureSettings.readsSms(context)) return
        val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent).orEmpty().filterNotNull()
        if (parts.isEmpty()) return
        // Un SMS largo llega en varias partes.
        val text = parts.joinToString("") { it.messageBody.orEmpty() }
        if (text.isBlank()) return
        CaptureHub.add(
            context,
            Captured(
                CaptureSettings.SMS,
                text,
                parts.first().originatingAddress,
                System.currentTimeMillis(),
            ),
        )
    }
}
