package com.hoymoni.app

import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.CalendarContract
import androidx.activity.result.contract.ActivityResultContracts
import androidx.fragment.app.FragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Calendar

/// Canal "finanzas/calendar" (D86): "Agregar al calendario" de un pago
/// recurrente.
/// - isAvailable: siempre true en Android.
/// - addEvent: abre Google Calendar (o, si no está, la app de calendario del
///   teléfono) con el evento ya lleno (ACTION_INSERT); la persona lo revisa y lo
///   guarda. `false` si no hay app de calendario.
///
/// Sin permisos de calendario: la app no lee ni escribe el calendario, solo le
/// pasa los datos a la app que la persona use. Se crea con la actividad, como
/// AttachmentChannel, para registrar la espera del regreso antes de que arranque.
class CalendarChannel(private val activity: FragmentActivity) {
    private var pending: MethodChannel.Result? = null

    /// Se espera a que la persona vuelva, para que el regreso no pida el PIN.
    private val editor = activity.registerForActivityResult(
        ActivityResultContracts.StartActivityForResult(),
    ) {
        pending?.success(true)
        pending = null
    }

    fun attach(messenger: BinaryMessenger) {
        MethodChannel(messenger, "finanzas/calendar").setMethodCallHandler { call, result ->
            when (call.method) {
                "isAvailable" -> result.success(true)
                "addEvent" -> addEvent(call, result)
                else -> result.notImplemented()
            }
        }
    }

    fun detach() {
        pending = null
    }

    private fun addEvent(call: MethodCall, result: MethodChannel.Result) {
        val begin = startOfDay(call.argument<String>("date")!!)
        val event = Intent(Intent.ACTION_INSERT).apply {
            // Con el tipo escrito, Android no tiene que preguntárselo al
            // proveedor del calendario (que la app no ve desde Android 11).
            setDataAndType(CalendarContract.Events.CONTENT_URI, EVENT_TYPE)
            putExtra(CalendarContract.Events.TITLE, call.argument<String>("title"))
            putExtra(CalendarContract.Events.DESCRIPTION, call.argument<String>("description"))
            putExtra(CalendarContract.EXTRA_EVENT_ALL_DAY, true)
            putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, begin)
            putExtra(CalendarContract.EXTRA_EVENT_END_TIME, begin + DAY_MILLIS)
            // Un recordatorio no ocupa el día.
            putExtra(
                CalendarContract.Events.AVAILABILITY,
                CalendarContract.Events.AVAILABILITY_FREE,
            )
            val recurrence = call.argument<Map<String, Any?>>("recurrence")
            (recurrence?.get("rrule") as? String)?.let {
                putExtra(CalendarContract.Events.RRULE, it)
            }
        }
        // Google Calendar si está instalado, aunque otra app de calendario sea
        // la predeterminada (pedido del usuario); si no, la que tenga el
        // teléfono. Con el <queries> del manifiesto, Android 11+ deja verlas.
        val google = Intent(event).setPackage(GOOGLE_CALENDAR)
        val intent = when {
            google.resolveActivity(activity.packageManager) != null -> google
            event.resolveActivity(activity.packageManager) != null -> event
            else -> return result.success(false)
        }
        pending?.success(true)
        try {
            pending = result
            editor.launch(intent)
        } catch (e: ActivityNotFoundException) {
            pending = null
            result.success(false)
        }
    }

    /// Medianoche del día `yyyy-MM-dd` en la zona del teléfono.
    private fun startOfDay(iso: String): Long {
        val (year, month, day) = iso.split("-").map { it.toInt() }
        return Calendar.getInstance().apply {
            clear()
            set(year, month - 1, day)
        }.timeInMillis
    }

    companion object {
        private const val DAY_MILLIS = 24L * 60 * 60 * 1000
        private const val EVENT_TYPE = "vnd.android.cursor.dir/event"
        private const val GOOGLE_CALENDAR = "com.google.android.calendar"
    }
}
