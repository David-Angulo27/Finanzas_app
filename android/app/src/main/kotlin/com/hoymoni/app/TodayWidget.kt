package com.hoymoni.app

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.view.View
import android.widget.RemoteViews
import java.util.Calendar

/// "Gastos de hoy" en la pantalla de inicio del teléfono (D71). Solo muestra:
/// todo el widget abre la app, como su ícono, así que pasa por el PIN.
///
/// Son dos (D82): este, largo, con el avatar de cuerpo completo y los últimos
/// gastos, y [TodayWidgetSquare], con el avatar asomado y el total. Qué dicen
/// lo decide Dart y lo guarda en [TodayWidgetStore].
open class TodayWidget : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) =
        refresh(context)

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        options: Bundle,
    ) = refresh(context)

    /// Al quitar el último de su clase; puede quedar alguno de la otra.
    override fun onDisabled(context: Context) {
        val manager = AppWidgetManager.getInstance(context) ?: return
        if (kinds.all { ids(context, manager, it).isEmpty() }) {
            alarms(context).cancel(midnight(context))
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            NEW_DAY, Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED ->
                refresh(context)
            else -> super.onReceive(context, intent)
        }
    }

    companion object {
        private const val NEW_DAY = "com.hoymoni.app.NUEVO_DIA"

        /// El menor margen que Android respeta.
        private const val MARGIN = 10 * 60 * 1000L

        private val kinds = listOf(TodayWidget::class.java, TodayWidgetSquare::class.java)

        /// Desde aquí (en dp) caben la lista y el avatar de cuerpo completo. El
        /// largo no se deja achicar más, pero los puestos antes de D82 pueden
        /// medir menos: se ven como el cuadrado.
        private const val WIDE = 230

        /// Altos (en dp) desde los que caben uno, dos y tres gastos.
        private val heights = listOf(40, 130, 155)

        /// Si hay algún widget de Hoymoni en la pantalla de inicio (logro "A un
        /// toque", D111).
        fun hasAny(context: Context): Boolean {
            val manager = AppWidgetManager.getInstance(context) ?: return false
            return kinds.any { ids(context, manager, it).isNotEmpty() }
        }

        /// Vuelve a dibujar todos los widgets.
        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val long = ids(context, manager, TodayWidget::class.java)
            val squares = ids(context, manager, TodayWidgetSquare::class.java)
            if (long.isEmpty() && squares.isEmpty()) return
            val day = TodayWidgetStore.today(context)
            val peek = TodayWidgetStore.peek(context, waving = day.count == 0)
            if (squares.isNotEmpty()) manager.updateAppWidget(squares, square(context, day, peek))
            if (long.isNotEmpty()) {
                val body = TodayWidgetStore.body(context, waving = day.count == 0)
                for (id in long) {
                    val options = manager.getAppWidgetOptions(id)
                    manager.updateAppWidget(id, long(context, day, body, peek, options))
                }
            }
            awaitMidnight(context)
        }

        private fun ids(context: Context, manager: AppWidgetManager, kind: Class<*>) =
            manager.getAppWidgetIds(ComponentName(context, kind))

        private fun long(
            context: Context,
            day: TodayWidgetStore.Day,
            body: Bitmap,
            peek: Bitmap,
            options: Bundle,
        ): RemoteViews {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                // El propio widget escoge, sin volver a preguntar.
                val sizes = mutableMapOf(SizeF(40f, 40f) to square(context, day, peek))
                heights.forEachIndexed { i, height ->
                    sizes[SizeF(WIDE.toFloat(), height.toFloat())] =
                        wide(context, day, body, rows = i + 1)
                }
                return RemoteViews(sizes)
            }
            val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH)
            val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT)
            if (width in 1 until WIDE) return square(context, day, peek)
            val rows = heights.count { height == 0 || height >= it }
            return wide(context, day, body, rows.coerceAtLeast(1))
        }

        private fun square(context: Context, day: TodayWidgetStore.Day, peek: Bitmap) =
            RemoteViews(context.packageName, R.layout.today_widget_square).apply {
                setImageViewBitmap(R.id.widget_avatar, peek)
                setTextViewText(R.id.widget_total, day.total)
                setOnClickPendingIntent(R.id.widget_root, open(context))
            }

        private fun wide(context: Context, day: TodayWidgetStore.Day, body: Bitmap, rows: Int) =
            RemoteViews(context.packageName, R.layout.today_widget).apply {
                setImageViewBitmap(R.id.widget_avatar, body)
                setTextViewText(R.id.widget_total, day.total)
                setViewVisibility(R.id.widget_total, if (day.ready) View.VISIBLE else View.GONE)
                setViewVisibility(R.id.widget_empty, if (day.count == 0) View.VISIBLE else View.GONE)
                setTextViewText(
                    R.id.widget_empty,
                    context.getString(
                        if (day.ready) R.string.today_widget_empty else R.string.today_widget_start,
                    ),
                )
                val shown = day.rows.take(rows)
                lines.forEachIndexed { i, line ->
                    val row = shown.getOrNull(i)
                    setViewVisibility(line.row, if (row == null) View.GONE else View.VISIBLE)
                    setTextViewText(line.name, row?.name.orEmpty())
                    setTextViewText(line.amount, row?.amount.orEmpty())
                }
                val rest = day.count - shown.size
                setViewVisibility(R.id.widget_more, if (rest > 0) View.VISIBLE else View.GONE)
                setTextViewText(R.id.widget_more, context.getString(R.string.today_widget_more, rest))
                setOnClickPendingIntent(R.id.widget_root, open(context))
            }

        private class Line(val row: Int, val name: Int, val amount: Int)

        private val lines = listOf(
            Line(R.id.widget_row_1, R.id.widget_name_1, R.id.widget_amount_1),
            Line(R.id.widget_row_2, R.id.widget_name_2, R.id.widget_amount_2),
            Line(R.id.widget_row_3, R.id.widget_name_3, R.id.widget_amount_3),
        )

        /// Lo mismo que tocar el ícono de la app.
        private fun open(context: Context): PendingIntent {
            val intent = Intent(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .setClass(context, MainActivity::class.java)
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_RESET_TASK_IF_NEEDED,
                )
            return PendingIntent.getActivity(
                context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        private fun alarms(context: Context) =
            context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

        private fun midnight(context: Context) = PendingIntent.getBroadcast(
            context,
            0,
            Intent(context, TodayWidget::class.java).setAction(NEW_DAY),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        /// Con unos minutos de margen (la exacta pide un permiso) y sin
        /// despertar al teléfono: si está dormido, al encenderlo.
        private fun awaitMidnight(context: Context) {
            val time = Calendar.getInstance().apply {
                add(Calendar.DAY_OF_MONTH, 1)
                set(Calendar.HOUR_OF_DAY, 0)
                set(Calendar.MINUTE, 0)
                set(Calendar.SECOND, 1)
                set(Calendar.MILLISECOND, 0)
            }
            alarms(context).setWindow(
                AlarmManager.RTC, time.timeInMillis, MARGIN, midnight(context),
            )
        }
    }
}

/// El mismo widget, cuadrado (D82): el total y el avatar asomado.
class TodayWidgetSquare : TodayWidget()
