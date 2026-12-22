package com.hoymoni.app

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Build
import android.util.Log
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/// Accesos directos a "Agregar gasto" (D89): los atajos al mantener
/// presionado el ícono y el mosaico de los ajustes rápidos (AddExpenseTile).
/// Todos abren MainActivity con una de dos acciones y nada más: el acceso no
/// trae datos, así que lo que otra app agregue al Intent no se lee. Dart lo
/// recoge cuando la app está lista y desbloqueada.
///
/// Los atajos se crean desde el código y no en shortcuts.xml: Android abre los
/// fijos reiniciando la app, y se perdería lo que estaba abierto.
///
/// Canal "finanzas/shortcuts":
/// - take: "expense", "income" o nulo; lo entrega una sola vez.
/// - addTile: ofrece agregar el mosaico (Android 13+); responde "added",
///   "already", "declined", "unsupported" o "unavailable".
/// - Hacia Dart, "changed": llegó un acceso con la app ya abierta.
object AppShortcuts {
    const val CHANNEL = "finanzas/shortcuts"
    private const val ACTION_EXPENSE = "com.hoymoni.app.AGREGAR_GASTO"
    private const val ACTION_INCOME = "com.hoymoni.app.AGREGAR_INGRESO"

    private var pending: String? = null
    private var channel: MethodChannel? = null

    /// Trae al frente la app que ya estaba abierta, sin reiniciarla.
    fun intent(context: Context, income: Boolean = false): Intent =
        Intent(context, MainActivity::class.java)
            .setAction(if (income) ACTION_INCOME else ACTION_EXPENSE)
            .addFlags(
                Intent.FLAG_ACTIVITY_NEW_TASK or
                    Intent.FLAG_ACTIVITY_SINGLE_TOP or
                    Intent.FLAG_ACTIVITY_CLEAR_TOP,
            )

    /// Al abrir la app. Desde la API 25; antes no hay atajos.
    fun publish(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N_MR1) return
        try {
            ShortcutManagerCompat.setDynamicShortcuts(
                context,
                listOf(
                    shortcut(context, "agregar-gasto", "Agregar gasto", R.drawable.ic_shortcut_expense, false),
                    shortcut(context, "agregar-ingreso", "Agregar ingreso", R.drawable.ic_shortcut_income, true),
                ),
            )
        } catch (e: Exception) {
            Log.w("AppShortcuts", "No se pudieron crear los atajos: ${e.javaClass.simpleName}")
        }
    }

    private fun shortcut(context: Context, id: String, label: String, icon: Int, income: Boolean) =
        ShortcutInfoCompat.Builder(context, id)
            .setShortLabel(label)
            .setLongLabel(label)
            .setIcon(IconCompat.createWithResource(context, icon))
            .setIntent(intent(context, income))
            .setRank(if (income) 1 else 0)
            .build()

    /// La app se abrió (o volvió) por un acceso. No cuenta si se vuelve a ella
    /// desde "recientes".
    fun read(intent: Intent?) {
        val kind = when (intent?.action) {
            ACTION_EXPENSE -> "expense"
            ACTION_INCOME -> "income"
            else -> return
        }
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        pending = kind
        channel?.invokeMethod("changed", null)
    }

    fun attach(activity: Activity, messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, CHANNEL).also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "take" -> result.success(pending.also { pending = null })
                    "addTile" -> AddExpenseTile.offer(activity) { result.success(it) }
                    else -> result.notImplemented()
                }
            }
        }
    }

    fun detach() {
        channel?.setMethodCallHandler(null)
        channel = null
    }
}
