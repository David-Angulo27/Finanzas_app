package com.hoymoni.app

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationCompat

/// Escucha las notificaciones de las apps de la lista (D66): Google Wallet y
/// las apps de mensajes. De cualquier otra solo se mira qué app es; su
/// contenido nunca se lee.
///
/// No guarda ni registra nada: le pasa el mensaje a [CaptureHub], que lo tiene
/// en memoria hasta que el lector (en Dart) lo toma.
class CaptureListenerService : NotificationListenerService() {
    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn == null) return
        // Antes de tocar el contenido.
        val source = CaptureSettings.sourceOf(this, sbn.packageName) ?: return
        val n = sbn.notification ?: return
        val ignored = Notification.FLAG_GROUP_SUMMARY or Notification.FLAG_ONGOING_EVENT
        if (n.flags and ignored != 0) return
        val messages = if (source == CaptureSettings.WALLET) listOf(wallet(sbn)) else sms(sbn)
        for (m in messages) {
            if (m != null && sbn.postTime - m.time < MAX_AGE) CaptureHub.add(this, m)
        }
    }

    private fun wallet(sbn: StatusBarNotification): Captured? {
        val (title, body) = content(sbn.notification)
        val text = listOfNotNull(title, body).joinToString("\n")
        return if (text.isBlank()) null else {
            Captured(CaptureSettings.WALLET, text, null, timeOf(sbn))
        }
    }

    /// Las apps de mensajes muestran la conversación entera: interesan los
    /// mensajes recientes que no escribió el usuario.
    private fun sms(sbn: StatusBarNotification): List<Captured?> {
        val n = sbn.notification
        val style = NotificationCompat.MessagingStyle
            .extractMessagingStyleFromNotification(n)
        if (style != null && style.messages.isNotEmpty()) {
            val received = style.messages.filter { it.person != null }
            val recent = received.filter { sbn.postTime - it.timestamp < RECENT }
            return recent.ifEmpty { received.takeLast(1) }.map {
                val text = it.text?.toString()
                if (text.isNullOrBlank()) null else Captured(
                    CaptureSettings.SMS,
                    text,
                    it.person?.name?.toString() ?: style.conversationTitle?.toString(),
                    it.timestamp,
                )
            }
        }
        val (title, body) = content(n)
        return listOf(
            if (body.isNullOrBlank()) null
            else Captured(CaptureSettings.SMS, body, title, timeOf(sbn)),
        )
    }

    private fun content(n: Notification): Pair<String?, String?> {
        fun read(key: String) = n.extras?.getCharSequence(key)?.toString()
        return Pair(
            read(Notification.EXTRA_TITLE),
            read(Notification.EXTRA_BIG_TEXT) ?: read(Notification.EXTRA_TEXT),
        )
    }

    /// La hora que la app le puso a la notificación no cambia si la vuelve a
    /// mostrar; la de publicación sí.
    private fun timeOf(sbn: StatusBarNotification): Long {
        val shown = sbn.notification.`when`
        return if (shown in (sbn.postTime - MAX_AGE)..sbn.postTime) shown else sbn.postTime
    }

    private companion object {
        const val RECENT = 2 * 60 * 1000L
        const val MAX_AGE = 60 * 60 * 1000L
    }
}
