package com.hoymoni.app

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import android.provider.Telephony
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.core.content.edit

/// Qué apps se escuchan (D66). Es una copia de los ajustes de la app: el
/// servicio los necesita sin abrir la base de datos.
object CaptureSettings {
    const val SMS = "sms"
    const val WALLET = "googleWallet"

    /// En la lista: la app de mensajes predeterminada, sea cual sea.
    private const val DEFAULT_SMS = "default"
    private const val FILE = "captura"
    private const val DIRECT_SMS = "directSms"
    private const val LAST_HEARD = "lastHeard"
    const val SMS_PERMISSION = "android.permission.RECEIVE_SMS"

    private fun prefs(context: Context) =
        context.getSharedPreferences(FILE, Context.MODE_PRIVATE)

    fun save(
        context: Context,
        wallet: List<String>,
        sms: List<String>,
        directSms: Boolean,
    ) = prefs(context).edit {
        putStringSet(WALLET, wallet.toSet())
        putStringSet(SMS, sms.toSet())
        putBoolean(DIRECT_SMS, directSms)
    }

    /// La hora del último mensaje atendido (solo la hora): al reconectarse no
    /// se vuelve a leer lo anterior.
    fun lastHeard(context: Context): Long = prefs(context).getLong(LAST_HEARD, 0)

    fun heard(context: Context, time: Long) {
        if (time > lastHeard(context)) prefs(context).edit { putLong(LAST_HEARD, time) }
    }

    /// ¿Esta compilación puede leer SMS directamente? (apagado por defecto).
    fun canReadSms(context: Context): Boolean = try {
        @Suppress("DEPRECATION")
        context.packageManager
            .getPackageInfo(context.packageName, PackageManager.GET_PERMISSIONS)
            .requestedPermissions.orEmpty().contains(SMS_PERMISSION)
    } catch (e: PackageManager.NameNotFoundException) {
        false
    }

    /// ¿Los está leyendo? Entonces sus notificaciones sobran.
    fun readsSms(context: Context): Boolean =
        prefs(context).getBoolean(DIRECT_SMS, false) &&
            ContextCompat.checkSelfPermission(context, SMS_PERMISSION) ==
            PackageManager.PERMISSION_GRANTED

    /// De qué fuente es una app, o `null` si no se escucha.
    fun sourceOf(context: Context, app: String): String? {
        val p = prefs(context)
        val sms = if (readsSms(context)) emptySet() else {
            p.getStringSet(SMS, emptySet()).orEmpty()
        }
        return when {
            app in p.getStringSet(WALLET, emptySet()).orEmpty() -> WALLET
            app in sms -> SMS
            DEFAULT_SMS in sms && app == Telephony.Sms.getDefaultSmsPackage(context) -> SMS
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
