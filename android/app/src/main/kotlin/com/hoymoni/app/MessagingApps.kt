package com.hoymoni.app

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.provider.Telephony

/// Las apps de mensajes de este teléfono: sus avisos nunca se leen (D76). Los
/// SMS del banco tienen su propio permiso.
object MessagingApps {
    /// Conocidas, aunque hoy no estén instaladas o no digan que manejan SMS.
    private val known = setOf(
        "com.google.android.apps.messaging",
        "com.samsung.android.messaging",
        "com.android.mms",
        "com.android.messaging",
        "org.thoughtcrime.securesms",
        "org.telegram.messenger",
        "com.whatsapp",
        "com.whatsapp.w4b",
        "com.facebook.orca",
        "com.truecaller",
    )

    fun of(context: Context): Set<String> = buildSet {
        addAll(known)
        Telephony.Sms.getDefaultSmsPackage(context)?.let { add(it) }
        // Las que saben enviar un SMS, y las que pueden ser la predeterminada.
        val send = Intent(Intent.ACTION_SENDTO, Uri.parse("smsto:"))
        context.packageManager.queryIntentActivities(send, 0)
            .forEach { add(it.activityInfo.packageName) }
        val deliver = Intent(Telephony.Sms.Intents.SMS_DELIVER_ACTION)
        context.packageManager.queryBroadcastReceivers(deliver, 0)
            .forEach { add(it.activityInfo.packageName) }
    }

    fun contains(context: Context, app: String): Boolean = app in of(context)

    /// Cuáles de [apps] están instaladas.
    fun installed(context: Context, apps: List<String>): List<String> = apps.filter {
        context.packageManager.getLaunchIntentForPackage(it) != null
    }
}
