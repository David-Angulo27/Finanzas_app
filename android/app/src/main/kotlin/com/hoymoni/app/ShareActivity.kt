package com.hoymoni.app

import android.app.Activity
import android.content.Intent
import android.os.Bundle

/// Recibe un mensaje compartido desde otra app (D66) y abre Hoymoni. No es la
/// pantalla principal la que lo recibe porque Android la abriría otra vez
/// dentro de la otra app, con la base de datos abierta dos veces.
///
/// El texto queda solo en memoria hasta que la app lo toma.
class ShareActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent?.action == Intent.ACTION_SEND && intent.type == "text/plain") {
            SharedText.pending = intent.getStringExtra(Intent.EXTRA_TEXT)?.take(MAX_LENGTH)
            packageManager.getLaunchIntentForPackage(packageName)?.let(::startActivity)
        }
        finish()
    }

    private companion object {
        const val MAX_LENGTH = 2000
    }
}

object SharedText {
    @Volatile
    var pending: String? = null

    /// Se entrega una sola vez.
    @Synchronized
    fun take(): String? = pending.also { pending = null }
}
