package com.hoymoni.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import org.json.JSONException
import org.json.JSONObject

/// Lo que muestran los widgets (D71, D82), en la carpeta privada de la app: el
/// texto de cada día y las imágenes del avatar. No entra en el respaldo de
/// Android.
///
/// Canal "finanzas/widget":
/// - save: guarda el texto (`TodayWidgetContent`, en Dart) y lo muestra.
/// - avatarKey / saveAvatar: de qué avatar son las imágenes, y cambiarlas.
object TodayWidgetStore {
    private const val CHANNEL = "finanzas/widget"
    private const val PREFERENCES = "hoymoni_widget"
    private const val CONTENT = "content"
    private const val AVATAR = "avatar"

    class Row(val name: String, val amount: String)

    /// [ready] es falso hasta que la app se abre por primera vez.
    class Day(val ready: Boolean, val total: String, val count: Int, val rows: List<Row>)

    fun attach(context: Context, messenger: BinaryMessenger) {
        val app = context.applicationContext
        MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
            when (call.method) {
                "save" -> {
                    preferences(app).edit().putString(CONTENT, call.arguments as String).apply()
                    TodayWidget.refresh(app)
                    result.success(null)
                }
                "hasWidget" -> result.success(TodayWidget.hasAny(app))
                "avatarKey" -> result.success(
                    preferences(app).getString(AVATAR, null)
                        ?.takeIf { IMAGES.all { name -> file(app, name).exists() } },
                )
                "saveAvatar" -> try {
                    for (name in IMAGES) write(file(app, name), call.argument<ByteArray>(name)!!)
                    // La cabeza sola, de antes de D82.
                    file(app, "head").delete()
                    preferences(app).edit()
                        .putString(AVATAR, call.argument<String>("key")).apply()
                    TodayWidget.refresh(app)
                    result.success(null)
                } catch (e: IOException) {
                    result.error("unavailable", "No se pudo guardar el avatar", null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /// Los gastos de hoy. Se buscan por fecha: pasada la medianoche, lo de ayer
    /// ya no aparece aunque la app no se haya abierto.
    fun today(context: Context): Day {
        val content = try {
            preferences(context).getString(CONTENT, null)?.let { JSONObject(it) }
        } catch (e: JSONException) {
            null
        } ?: return Day(ready = false, total = "—", count = 0, rows = emptyList())
        val date = SimpleDateFormat("yyyy-MM-dd", Locale.US).format(Date())
        val day = content.optJSONObject("days")?.optJSONObject(date)
            ?: return Day(ready = true, content.optString("zero"), count = 0, rows = emptyList())
        val rows = day.optJSONArray("rows")
        return Day(
            ready = true,
            total = day.optString("total"),
            count = day.optInt("count"),
            rows = List(rows?.length() ?: 0) { i ->
                rows!!.getJSONObject(i).let { Row(it.optString("name"), it.optString("amount")) }
            },
        )
    }

    /// Asomado, para el widget cuadrado.
    fun peek(context: Context, waving: Boolean): Bitmap =
        if (waving) {
            image(context, PEEK_WAVING, R.drawable.widget_avatar_peek_waving)
        } else {
            image(context, PEEK, R.drawable.widget_avatar_peek)
        }

    /// De cuerpo completo, para el largo.
    fun body(context: Context, waving: Boolean): Bitmap =
        if (waving) {
            image(context, WAVING, R.drawable.widget_avatar_waving)
        } else {
            image(context, STANDING, R.drawable.widget_avatar_standing)
        }

    /// La del avatar del usuario o, si aún no la hay, la del personaje genérico.
    private fun image(context: Context, name: String, generic: Int): Bitmap =
        BitmapFactory.decodeFile(file(context, name).path)
            ?: BitmapFactory.decodeResource(
                context.resources, generic, BitmapFactory.Options().apply { inScaled = false },
            )

    /// Primero aparte: que el widget nunca lea una imagen a medias.
    private fun write(file: File, bytes: ByteArray) {
        file.parentFile?.mkdirs()
        val whole = File(file.path + ".nueva")
        whole.writeBytes(bytes)
        if (!whole.renameTo(file)) throw IOException("No se pudo reemplazar ${file.name}")
    }

    private fun file(context: Context, name: String) =
        File(File(context.filesDir, "widget"), "$name.png")

    private fun preferences(context: Context) =
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)

    private const val STANDING = "standing"
    private const val WAVING = "waving"
    private const val PEEK = "peek"
    private const val PEEK_WAVING = "peekWaving"
    private val IMAGES = listOf(STANDING, WAVING, PEEK, PEEK_WAVING)
}
