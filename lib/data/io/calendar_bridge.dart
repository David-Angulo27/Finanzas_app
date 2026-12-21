import 'package:flutter/services.dart';

import '../../core/external_activity.dart';
import '../../domain/recurring/calendar_event.dart';

/// Abre la app de calendario del teléfono con un evento ya lleno (D86), sin
/// permisos de calendario: la persona lo revisa y lo guarda. Las pruebas lo
/// sustituyen.
abstract interface class CalendarBridge {
  /// En iPhone, el editor sin permiso existe desde iOS 17.
  Future<bool> isAvailable();

  /// `false` si no hay app de calendario.
  Future<bool> addEvent(CalendarEventDraft event);
}

final class SystemCalendarBridge implements CalendarBridge {
  const SystemCalendarBridge(this._external);

  final ExternalActivity _external;

  static const _channel = MethodChannel('finanzas/calendar');

  @override
  Future<bool> isAvailable() async {
    try {
      return await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Se espera a que la persona vuelva del calendario, para que el regreso
  /// no pida el PIN.
  @override
  Future<bool> addEvent(CalendarEventDraft event) => _external.run(() async {
    try {
      return await _channel.invokeMethod<bool>('addEvent', event.toMap()) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  });
}
