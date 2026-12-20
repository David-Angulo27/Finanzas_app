package com.hoymoni.app

import android.app.AppOpsManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.Process
import android.provider.Settings
import android.service.notification.NotificationListenerService

/// La conexión de Android con [CaptureListenerService] (D69).
///
/// Tener el permiso no basta: hay teléfonos (Xiaomi) que no dejan que el
/// sistema arranque la app sola, y entonces el servicio queda desconectado
/// después de actualizarla o de cerrarla, sin que nadie se entere.
object CaptureLink {
    /// "Inicio automático" de MIUI, entre los permisos internos de Android.
    private const val MIUI_AUTO_START = 10008
    private const val CHECK_EVERY = 200L
    private const val MAX_CHECKS = 15

    private val handler = Handler(Looper.getMainLooper())

    /// Pide la conexión si se perdió. [done] dice si quedó conectado.
    fun reconnect(context: Context, done: (Boolean) -> Unit) {
        if (!CaptureSettings.isAllowed(context)) return done(false)
        if (CaptureListenerService.isConnected) return done(true)
        val service = ComponentName(context, CaptureListenerService::class.java)
        try {
            // Solo se vuelve a conectar lo que se desconectó a propósito: sin
            // esto, Android no hace nada.
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                NotificationListenerService.requestUnbind(service)
            }
            NotificationListenerService.requestRebind(service)
        } catch (e: RuntimeException) {
            // Sin poder pedirlo, solo queda esperar a que lo haga Android.
        }
        waitFor(MAX_CHECKS, done)
    }

    private fun waitFor(checks: Int, done: (Boolean) -> Unit) {
        if (CaptureListenerService.isConnected || checks == 0) {
            return done(CaptureListenerService.isConnected)
        }
        handler.postDelayed({ waitFor(checks - 1, done) }, CHECK_EVERY)
    }

    private val isXiaomi: Boolean
        get() = Build.MANUFACTURER.lowercase() in setOf("xiaomi", "redmi", "poco")

    /// ¿El teléfono deja que la app arranque sola? `null`: no se sabe, o no es
    /// de los que lo impiden.
    fun autoStart(context: Context): Boolean? {
        if (!isXiaomi) return null
        return try {
            // No hay forma pública de preguntarlo.
            val mode = AppOpsManager::class.java
                .getMethod(
                    "checkOpNoThrow",
                    Int::class.javaPrimitiveType,
                    Int::class.javaPrimitiveType,
                    String::class.java,
                )
                .invoke(
                    context.getSystemService(Context.APP_OPS_SERVICE),
                    MIUI_AUTO_START,
                    Process.myUid(),
                    context.packageName,
                )
            when (mode) {
                AppOpsManager.MODE_ALLOWED -> true
                AppOpsManager.MODE_IGNORED, AppOpsManager.MODE_ERRORED -> false
                else -> null
            }
        } catch (e: Exception) {
            null
        }
    }

    /// Qué teléfono es y si le ahorra batería a la app. Solo se consulta: no
    /// necesita ningún permiso.
    fun phoneCare(context: Context): Map<String, Any> = mapOf(
        "maker" to "${Build.MANUFACTURER} ${Build.BRAND}",
        "batteryFree" to (
            context.getSystemService(PowerManager::class.java)
                ?.isIgnoringBatteryOptimizations(context.packageName) ?: false
            ),
    )

    /// La lista de optimización de batería, para que la persona la cambie. Sin
    /// REQUEST_IGNORE_BATTERY_OPTIMIZATIONS: Google Play lo restringe.
    fun batteryScreens(): List<Intent> =
        listOf(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))

    /// "Inicio automático", o si no los ajustes de la app, donde también está.
    fun autoStartScreens(context: Context): List<Intent> = buildList {
        if (isXiaomi) {
            add(
                Intent().setClassName(
                    "com.miui.securitycenter",
                    "com.miui.permcenter.autostart.AutoStartManagementActivity",
                ),
            )
        }
        add(
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", context.packageName, null),
            ),
        )
    }
}
