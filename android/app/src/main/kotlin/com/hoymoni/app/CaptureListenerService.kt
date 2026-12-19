package com.hoymoni.app

import android.app.Notification
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/// Escucha las notificaciones de Google Wallet y de las apps de bancos que
/// eligió el usuario (D66, D76). De cualquier otra solo se mira qué app es: su
/// contenido nunca se lee. Las de mensajes no se pueden elegir.
///
/// No guarda ni registra nada: le pasa el mensaje a [CaptureHub], que lo tiene
/// en memoria hasta que el lector (en Dart) lo toma.
class CaptureListenerService : NotificationListenerService() {
    /// Al conectarse, también tras haber estado desconectado: atiende los avisos
    /// de la última hora que sigan a la vista y sean posteriores al último que
    /// se atendió.
    override fun onListenerConnected() {
        isConnected = true
        val since = maxOf(
            CaptureSettings.lastHeard(this),
            System.currentTimeMillis() - MAX_AGE,
        )
        val missed = try {
            activeNotifications.orEmpty()
        } catch (e: RuntimeException) {
            return
        }
        missed.sortedBy { it.postTime }.forEach { listen(it, since) }
    }

    override fun onListenerDisconnected() {
        isConnected = false
    }

    override fun onDestroy() {
        isConnected = false
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification?) {
        if (sbn != null) listen(sbn, null)
    }

    /// Con [since], solo los mensajes posteriores a esa hora.
    private fun listen(sbn: StatusBarNotification, since: Long?) {
        // Antes de tocar el contenido.
        val source = CaptureSettings.sourceOf(this, sbn.packageName) ?: return
        val n = sbn.notification ?: return
        val ignored = Notification.FLAG_GROUP_SUMMARY or Notification.FLAG_ONGOING_EVENT
        if (n.flags and ignored != 0) return
        val m = read(source, sbn) ?: return
        if (sbn.postTime - m.time >= MAX_AGE) return
        if (since != null && m.time <= since) return
        CaptureSettings.heard(this, m.time)
        CaptureHub.add(this, m)
    }

    private fun read(source: String, sbn: StatusBarNotification): Captured? {
        val (title, body) = content(sbn.notification)
        // El lector espera el comercio y el importe de Google Wallet en dos
        // líneas, y lo de un banco seguido, como en un SMS.
        val line = if (source == CaptureSettings.WALLET) "\n" else ": "
        val text = listOfNotNull(title, body).filter { it.isNotBlank() }.joinToString(line)
        return if (text.isBlank()) null else Captured(source, text, null, timeOf(sbn))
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

    companion object {
        private const val MAX_AGE = 60 * 60 * 1000L

        /// ¿Android lo tiene conectado? El permiso puede estar dado y esto no.
        var isConnected = false
            private set
    }
}
