package com.hoymoni.app

import android.annotation.SuppressLint
import android.app.Notification
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.service.notification.StatusBarNotification
import androidx.core.app.NotificationChannelCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/// Avisos de los movimientos detectados (D66). Qué dicen lo decide Dart; aquí
/// solo se muestran.
///
/// - "Revisar" abre ese pendiente.
/// - "Confirmar" no abre la app: se lo pasa a [CaptureHub], que lo registra
///   en Dart. Pide desbloquear el teléfono.
/// - Dos o más se agrupan bajo un resumen.
object CaptureNotices {
    const val EXTRA_ID = "hoymoni.detectado"
    private const val ACTION_OPEN = "com.hoymoni.app.REVISAR"
    private const val GROUP = "hoymoni.detectados"
    private const val SUMMARY = "resumen"

    /// El número distingue qué es cada aviso; la etiqueta, de qué movimiento.
    private const val NOTICE = 1
    private const val RESULT = 2
    private const val RESULT_TIME = 8_000L

    private val channels = mapOf(
        "sms" to "Movimientos de tu banco",
        "wallet" to "Pagos con Google Wallet",
        "match" to "Posibles coincidencias y duplicados",
        "unreadable" to "Movimientos por revisar",
    )

    /// El pendiente cuyo aviso se tocó; vacío si fue el resumen.
    private var opened: String? = null

    fun handle(context: Context, call: MethodCall, result: MethodChannel.Result): Boolean {
        when (call.method) {
            "showNotice" -> show(context, call)
            "closeNotice" -> close(context, call)
            "keepNotices" -> keep(context, call.argument<List<String>>("ids").orEmpty().toSet())
            "takeOpened" -> return true.also { result.success(opened.also { opened = null }) }
            else -> return false
        }
        result.success(null)
        return true
    }

    /// La app se abrió (o volvió) por un aviso. No cuenta si se vuelve a ella
    /// desde "recientes".
    fun readOpened(intent: Intent?) {
        if (intent?.action != ACTION_OPEN) return
        if (intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return
        opened = intent.getStringExtra(EXTRA_ID)
    }

    /// Para que se puedan apagar desde los ajustes del teléfono antes del
    /// primer aviso.
    fun createChannels(context: Context) =
        NotificationManagerCompat.from(context).createNotificationChannelsCompat(
            channels.map { (kind, name) ->
                NotificationChannelCompat
                    .Builder(channelOf(kind), NotificationManagerCompat.IMPORTANCE_DEFAULT)
                    .setName(name)
                    .build()
            },
        )

    private fun channelOf(kind: String) = "captura_$kind"

    private fun show(context: Context, call: MethodCall) {
        val id = call.argument<String>("id") ?: return
        val shown = shown(context)
        if (call.argument<Boolean>("onlyIfShown") == true && shown.none { it.tag == id }) return
        createChannels(context)
        val channel = channelOf(call.argument<String>("kind") ?: "sms")
        val title = call.argument<String>("title").orEmpty()
        val notice = base(context, channel, title, call.argument<String>("body").orEmpty(), id)
            .setGroup(GROUP)
            .addAction(0, "Revisar", open(context, id))
        if (call.argument<Boolean>("confirm") == true) {
            notice.addAction(
                NotificationCompat.Action.Builder(0, "Confirmar", confirm(context, id))
                    .setAuthenticationRequired(true)
                    .build(),
            )
        }
        post(context, id, NOTICE, notice.build())
        val others = shown.filter { it.tag != id }
        summarize(context, others.map { titleOf(it) } + title, channel)
    }

    private fun close(context: Context, call: MethodCall) {
        val id = call.argument<String>("id") ?: return
        val rest = shown(context).filter { it.tag != id }
        NotificationManagerCompat.from(context).cancel(id, NOTICE)
        summarize(context, rest)
        val title = call.argument<String>("title") ?: return
        val result = base(
            context, channelOf("sms"), title, call.argument<String>("body").orEmpty(), id,
        ).setSilent(true)
        if (call.argument<Boolean>("stays") != true) result.setTimeoutAfter(RESULT_TIME)
        createChannels(context)
        post(context, id, RESULT, result.build())
    }

    private fun keep(context: Context, ids: Set<String>) {
        val (stay, go) = shown(context).partition { it.tag in ids }
        if (go.isEmpty()) return
        go.forEach { NotificationManagerCompat.from(context).cancel(it.tag, NOTICE) }
        summarize(context, stay)
    }

    private fun base(
        context: Context,
        channel: String,
        title: String,
        body: String,
        id: String,
    ) = NotificationCompat.Builder(context, channel)
        .setSmallIcon(R.drawable.ic_notice_capture)
        .setColor(ContextCompat.getColor(context, R.color.capture_accent))
        .setContentTitle(title)
        .setContentText(body)
        .setStyle(NotificationCompat.BigTextStyle().bigText(body))
        .setContentIntent(open(context, id))
        .setAutoCancel(true)
        .setOnlyAlertOnce(true)
        // Con el teléfono bloqueado no se ve cuánto ni dónde, si así está
        // puesto en sus ajustes.
        .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
        .setPublicVersion(
            NotificationCompat.Builder(context, channel)
                .setSmallIcon(R.drawable.ic_notice_capture)
                .setColor(ContextCompat.getColor(context, R.color.capture_accent))
                .setContentTitle("Movimiento detectado")
                .build(),
        )

    private fun summarize(context: Context, rest: List<StatusBarNotification>) =
        summarize(
            context,
            rest.map { titleOf(it) },
            rest.firstOrNull()?.let { NotificationCompat.getChannelId(it.notification) },
        )

    private fun summarize(context: Context, titles: List<String>, channel: String?) {
        if (titles.size < 2 || channel == null) {
            return NotificationManagerCompat.from(context).cancel(SUMMARY, NOTICE)
        }
        val title = "🔔 ${titles.size} movimientos nuevos por confirmar"
        val style = NotificationCompat.InboxStyle().setSummaryText("Movimientos detectados")
        titles.forEach { style.addLine(it) }
        val summary = base(context, channel, title, "Toca para revisarlos.", "")
            .setStyle(style)
            .setGroup(GROUP)
            .setGroupSummary(true)
            // Suena el aviso de cada movimiento, no el resumen.
            .setGroupAlertBehavior(NotificationCompat.GROUP_ALERT_CHILDREN)
        post(context, SUMMARY, NOTICE, summary.build())
    }

    /// Los avisos de movimientos que siguen a la vista.
    private fun shown(context: Context): List<StatusBarNotification> =
        NotificationManagerCompat.from(context).activeNotifications
            .filter { it.id == NOTICE && it.tag != null && it.tag != SUMMARY }

    private fun titleOf(n: StatusBarNotification): String =
        n.notification.extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()

    /// Sin permiso, Android no lo muestra y ya.
    @SuppressLint("MissingPermission")
    private fun post(context: Context, tag: String, id: Int, notice: Notification) {
        try {
            NotificationManagerCompat.from(context).notify(tag, id, notice)
        } catch (e: SecurityException) {
            // El movimiento igual está en la bandeja.
        }
    }

    private const val FLAGS = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT

    private fun open(context: Context, id: String): PendingIntent {
        val intent = context.packageManager.getLaunchIntentForPackage(context.packageName)
            ?: Intent(context, MainActivity::class.java)
        intent.setAction(ACTION_OPEN).putExtra(EXTRA_ID, id)
        return PendingIntent.getActivity(context, id.hashCode(), intent, FLAGS)
    }

    private fun confirm(context: Context, id: String): PendingIntent =
        PendingIntent.getBroadcast(
            context,
            id.hashCode(),
            Intent(context, ConfirmReceiver::class.java).putExtra(EXTRA_ID, id),
            FLAGS,
        )
}

/// "Confirmar" en un aviso. Solo lo puede llamar la propia app.
class ConfirmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.getStringExtra(CaptureNotices.EXTRA_ID) ?: return
        CaptureHub.confirm(context, id)
    }
}
