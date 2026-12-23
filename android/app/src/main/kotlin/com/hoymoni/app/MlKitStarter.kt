package com.hoymoni.app

import android.content.Context
import com.google.mlkit.common.MlKit

/// Arranca ML Kit una sola vez. Su arranque automático está quitado del
/// manifiesto (D66) para no frenar la apertura de la app; lo usan la IA del
/// teléfono (DeviceAi.kt), el escáner de QR (D102) y el lector de recibos
/// (D103). MlKit.initialize falla si ya estaba arrancado, así que todos pasan
/// por aquí.
object MlKitStarter {
    @Volatile private var started = false

    @Synchronized
    fun ensure(context: Context) {
        if (started) return
        try {
            MlKit.initialize(context.applicationContext)
        } catch (_: IllegalStateException) {
            // Ya estaba arrancado (por ejemplo, por una librería): sirve igual.
        }
        started = true
    }
}
