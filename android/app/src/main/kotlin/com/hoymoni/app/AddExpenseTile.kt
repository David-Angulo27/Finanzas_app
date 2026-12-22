package com.hoymoni.app

import android.app.Activity
import android.app.PendingIntent
import android.app.StatusBarManager
import android.content.ComponentName
import android.graphics.drawable.Icon
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService

/// Mosaico "Agregar gasto" de los ajustes rápidos (D89). No muestra montos ni
/// saldos: solo abre la app en el registro (AppShortcuts). Con el teléfono
/// bloqueado, primero pide desbloquearlo; después, Hoymoni pide su PIN o huella
/// si los tiene. Solo el sistema puede conectarse a él (BIND_QUICK_SETTINGS_TILE).
class AddExpenseTile : TileService() {
    override fun onStartListening() {
        qsTile?.apply {
            state = Tile.STATE_INACTIVE
            label = LABEL
            updateTile()
        }
    }

    override fun onClick() {
        if (isLocked) unlockAndRun { open() } else open()
    }

    private fun open() {
        val intent = AppShortcuts.intent(this)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            // Desde Android 14 solo se acepta un PendingIntent.
            startActivityAndCollapse(
                PendingIntent.getActivity(
                    this, 0, intent,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                ),
            )
        } else {
            @Suppress("DEPRECATION")
            startActivityAndCollapse(intent)
        }
    }

    companion object {
        private const val LABEL = "Agregar gasto"

        /// Le pide al teléfono que ofrezca agregar el mosaico (Android 13+).
        /// Algunos teléfonos no lo permiten: entonces se agrega a mano.
        fun offer(activity: Activity, done: (String) -> Unit) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return done("unsupported")
            val bar = activity.getSystemService(StatusBarManager::class.java)
                ?: return done("unavailable")
            try {
                bar.requestAddTileService(
                    ComponentName(activity, AddExpenseTile::class.java),
                    LABEL,
                    Icon.createWithResource(activity, R.drawable.ic_tile_expense),
                    activity.mainExecutor,
                ) { code ->
                    done(
                        when (code) {
                            StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED -> "added"
                            StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED -> "already"
                            StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_NOT_ADDED -> "declined"
                            else -> "unavailable"
                        },
                    )
                }
            } catch (e: Exception) {
                done("unavailable")
            }
        }
    }
}
