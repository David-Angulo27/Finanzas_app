import 'package:finanzas_app/data/io/calendar_bridge.dart';
import 'package:finanzas_app/domain/recurring/calendar_event.dart';

/// Calendario de mentira: guarda los eventos que se le piden (D86, D98).
final class FakeCalendarBridge implements CalendarBridge {
  FakeCalendarBridge({this.available = true, this.hasApp = true});

  final bool available;
  final bool hasApp;
  final events = <CalendarEventDraft>[];

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> addEvent(CalendarEventDraft event) async {
    if (!hasApp) return false;
    events.add(event);
    return true;
  }
}
