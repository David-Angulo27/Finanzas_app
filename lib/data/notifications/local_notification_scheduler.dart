import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../../domain/reminders/reminder_planner.dart';
import '../io/phone_permissions.dart';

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

  /// Un canal por clase de aviso, para poder apagarlo también desde los
  /// ajustes del teléfono.
  static const _channels = {
    ReminderKind.recurring: AndroidNotificationDetails(
      'recurring',
      'Recurrentes por confirmar',
      channelDescription: 'Lo que se repite y hay que confirmar',
    ),
    ReminderKind.card: AndroidNotificationDetails(
      'reminders',
      'Pagos de tarjetas',
      channelDescription: 'Cuando se acerca la fecha de pago',
    ),
    ReminderKind.backup: AndroidNotificationDetails(
      'backup',
      'Copia de seguridad',
      channelDescription: 'Recordatorio semanal',
    ),
    ReminderKind.budget: AndroidNotificationDetails(
      'budget_alerts',
      'Avisos de presupuesto',
      channelDescription: 'Cuando llegas al límite de un presupuesto',
      importance: Importance.high,
    ),
    ReminderKind.sheets: AndroidNotificationDetails(
      'sheets_alerts',
      'Hoja de Google Sheets',
      channelDescription: 'Cuando tu hoja no se puede actualizar',
    ),
  };

  late final _taps = StreamController<ReminderTarget>.broadcast(
    onListen: () => unawaited(_readLaunch()),
  );
  bool _launchRead = false;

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
      onDidReceiveNotificationResponse: (r) => _tapped(r.payload),
    );
  }();

  AndroidFlutterLocalNotificationsPlugin? get _android => _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();

  IOSFlutterLocalNotificationsPlugin? get _ios => _plugin
      .resolvePlatformSpecificImplementation<
        IOSFlutterLocalNotificationsPlugin
      >();

  void _tapped(String? payload) => _taps.add(ReminderTarget.decode(payload));

  /// ¿La app se abrió tocando un aviso?
  Future<void> _readLaunch() async {
    if (_launchRead) return;
    _launchRead = true;
    try {
      await _init();
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) {
        _tapped(launch?.notificationResponse?.payload);
      }
    } on Object catch (e) {
      debugPrint('No se pudo leer el aviso que abrió la app: ${e.runtimeType}');
    }
  }

  @override
  Stream<ReminderTarget> get taps => _taps.stream;

  @override
  Future<bool> isAllowed() async {
    await _init();
    final android = _android;
    if (android != null) return await android.areNotificationsEnabled() ?? true;
    final ios = await _ios?.checkPermissions();
    return ios?.isEnabled ?? true;
  }

  @override
  Future<void> openSettings() async {
    await const SystemPhonePermissions().openNotificationSettings();
  }

  @override
  Future<bool> requestPermission() async {
    await _init();
    final android = _android;
    if (android != null) {
      return await android.requestNotificationsPermission() ?? false;
    }
    return await _ios?.requestPermissions(alert: true, badge: true) ?? false;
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
        notificationDetails: NotificationDetails(android: _channels[r.kind]),
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        matchDateTimeComponents: r.repeatsWeekly
            ? DateTimeComponents.dayOfWeekAndTime
            : null,
        payload: r.target.encode(),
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
      notificationDetails: NotificationDetails(android: _channels[alert.kind]),
      payload: alert.target.encode(),
    );
  }

  @override
  Future<void> cancelScheduled() async {
    await _init();
    await _plugin.cancelAllPendingNotifications();
  }
}
