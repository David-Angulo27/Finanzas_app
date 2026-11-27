import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../domain/reminders/reminder_planner.dart';

/// Notificaciones locales del sistema. Nada sale del teléfono.
///
/// Las fechas se convierten a UTC antes de programarlas: el instante es el
/// mismo y así no hace falta conocer la zona horaria del dispositivo.
/// Se usan alarmas no exactas (Android puede retrasarlas unos minutos para
/// ahorrar batería), por lo que no se necesita el permiso de alarmas exactas.
final class LocalNotificationScheduler implements NotificationScheduler {
  LocalNotificationScheduler([FlutterLocalNotificationsPlugin? plugin])
    : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  Future<void>? _ready;

  static const _channelReminders = AndroidNotificationDetails(
    'reminders',
    'Recordatorios',
    channelDescription: 'Pagos recurrentes y fechas de pago de tarjetas',
    importance: Importance.defaultImportance,
  );
  static const _channelAlerts = AndroidNotificationDetails(
    'budget_alerts',
    'Avisos de presupuesto',
    channelDescription: 'Cuando llegas al límite de un presupuesto',
    importance: Importance.high,
  );

  /// Ids de avisos inmediatos: lejos de los ids de recordatorios (1, 2, 3…).
  static const _alertIdBase = 1 << 20;

  Future<void> _init() => _ready ??= () async {
    tzdata.initializeTimeZones();
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
    );
  }();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  @override
  Future<bool> requestPermission() async {
    await _init();
    final android = _android;
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    final ios = _plugin
        .resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin
        >();
    return await ios?.requestPermissions(alert: true, badge: true) ?? false;
  }

  @override
  Future<void> replaceScheduled(List<Reminder> reminders) async {
    await _init();
    // Solo los programados: no borra avisos ya visibles en la bandeja.
    await _plugin.cancelAllPendingNotifications();
    for (final r in reminders) {
      await _plugin.zonedSchedule(
        id: r.id,
        title: r.title,
        body: r.body,
        scheduledDate: tz.TZDateTime.from(r.at.toUtc(), tz.UTC),
        notificationDetails: const NotificationDetails(
          android: _channelReminders,
        ),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }

  @override
  Future<void> showNow(OneTimeAlert alert) async {
    await _init();
    await _plugin.show(
      id: _alertIdBase + (alert.key.hashCode & 0xFFFFF),
      title: alert.title,
      body: alert.body,
      notificationDetails: const NotificationDetails(android: _channelAlerts),
    );
  }

  @override
  Future<void> cancelScheduled() async {
    await _init();
    await _plugin.cancelAllPendingNotifications();
  }
}
