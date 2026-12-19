package com.hoymoni.app

import android.content.Context
import android.provider.Telephony

/// Los SMS de bancos que ya están en el teléfono (D76). Solo cuando el usuario
/// toca "Importar mis mensajes bancarios".
///
/// Primero mira quién escribe cada mensaje, sin su texto. Solo abre el de los
/// que vienen de un código corto o de un nombre, como escriben los bancos: los
/// de números de teléfono (las personas) no se leen.
object SmsInbox {
    private const val MAX = 3000
    private const val CHUNK = 100
    private val bankSender = Regex("^(?:\\d{3,6}|(?=.*[A-Za-z]).+)$")

    fun since(context: Context, time: Long): List<Map<String, Any?>> {
        val ids = ArrayList<Long>()
        val uri = Telephony.Sms.Inbox.CONTENT_URI
        context.contentResolver.query(
            uri,
            arrayOf(Telephony.Sms._ID, Telephony.Sms.ADDRESS),
            "${Telephony.Sms.DATE} >= ?",
            arrayOf(time.toString()),
            "${Telephony.Sms.DATE} DESC",
        )?.use { c ->
            while (c.moveToNext() && ids.size < MAX) {
                if (bankSender.matches(c.getString(1)?.trim().orEmpty())) ids.add(c.getLong(0))
            }
        }
        val found = ArrayList<Map<String, Any?>>()
        for (chunk in ids.chunked(CHUNK)) {
            context.contentResolver.query(
                uri,
                arrayOf(
                    Telephony.Sms.ADDRESS,
                    Telephony.Sms.BODY,
                    Telephony.Sms.DATE,
                    Telephony.Sms.DATE_SENT,
                ),
                "${Telephony.Sms._ID} IN (${chunk.joinToString(",")})",
                null,
                null,
            )?.use { c ->
                while (c.moveToNext()) {
                    val text = c.getString(1)
                    if (text.isNullOrBlank()) continue
                    val received = c.getLong(2)
                    val time = SmsTime.of(sent = c.getLong(3), received = received)
                    found.add(
                        Captured(CaptureSettings.SMS, text, c.getString(0), time).toMap() +
                            ("alsoTime" to received),
                    )
                }
            }
        }
        return found.sortedBy { it["time"] as Long }
    }
}
