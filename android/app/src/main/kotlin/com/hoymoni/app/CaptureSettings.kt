package com.hoymoni.app

import android.Manifest
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.content.edit

/// Qué se escucha (D66, D76). Es una copia de los ajustes de la app: el
/// servicio los necesita sin abrir la base de datos.
object CaptureSettings {
    const val SMS = "sms"
    const val WALLET = "googleWallet"
    const val BANK = "bankApp"

    private const val FILE = "captura"
    private const val READS_SMS = "readsSms"
    private const val LAST_HEARD = "lastHeard"

    private fun prefs(context: Context) =
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    fun save(
        context: Context,
        wallet: List<String>,
        banks: List<String>,
        sms: Boolean,
    ) = prefs(context).edit {
        putStringSet(WALLET, wallet.toSet())
        putStringSet(BANK, banks.toSet())
        putBoolean(READS_SMS, sms)
        // De cuando los SMS se leían por las notificaciones.
        remove("sms")
        remove("directSms")
    }

    /// La hora del último mensaje atendido (solo la hora): al reconectarse no
    /// se vuelve a leer lo anterior.
    fun lastHeard(context: Context): Long = prefs(context).getLong(LAST_HEARD, 0)

    fun heard(context: Context, time: Long) {
        if (time > lastHeard(context)) prefs(context).edit { putLong(LAST_HEARD, time) }
    }

    /// ¿Se leen los SMS al llegar? El usuario lo activó y el permiso sigue dado.
    fun readsSms(context: Context): Boolean =
        prefs(context).getBoolean(READS_SMS, false) &&
            isGranted(context, Manifest.permission.RECEIVE_SMS)

    fun isGranted(context: Context, permission: String): Boolean =
        ContextCompat.checkSelfPermission(context, permission) ==
            PackageManager.PERMISSION_GRANTED

    /// De qué fuente es una app, o `null` si no se escucha. Una de mensajes,
    /// nunca: aunque esté en la lista.
    fun sourceOf(context: Context, app: String): String? {
        val p = prefs(context)
        return when {
            app in p.getStringSet(WALLET, emptySet()).orEmpty() -> WALLET
            app in p.getStringSet(BANK, emptySet()).orEmpty() &&
                !MessagingApps.contains(context, app) -> BANK
            else -> null
        }
    }

    fun isAllowed(context: Context): Boolean =
        context.packageName in NotificationManagerCompat.getEnabledListenerPackages(context)

    /// "Acceso a notificaciones": directo en Hoymoni si el teléfono puede.
    fun permissionScreens(context: Context): List<Intent> = buildList {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            val service = ComponentName(context, CaptureListenerService::class.java)
            add(
                Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS).putExtra(
                    Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                    service.flattenToString(),
                ),
            )
        }
        add(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
    }
}
