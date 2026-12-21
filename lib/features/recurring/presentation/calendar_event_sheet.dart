import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../domain/recurring/calendar_event.dart';
import '../../../domain/recurring/recurring.dart';
import '../../../shared/widgets/sheet_form.dart';

/// "Agregar al calendario" de un pago recurrente (D86): muestra el evento y
/// abre la app de calendario del teléfono con él ya lleno.
Future<void> showCalendarEventSheet(BuildContext context, RecurringRule rule) =>
    showSoftSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _CalendarEventSheet(rule: rule),
    );

class _CalendarEventSheet extends ConsumerStatefulWidget {
  const _CalendarEventSheet({required this.rule});

  final RecurringRule rule;

  @override
  ConsumerState<_CalendarEventSheet> createState() =>
      _CalendarEventSheetState();
}

class _CalendarEventSheetState extends ConsumerState<_CalendarEventSheet> {
  /// Apagado cada vez: el monto solo va si la persona lo pide.
  bool _withAmount = false;
  bool _opening = false;
  String? _error;

  CalendarEventDraft get _event =>
      CalendarEvents.forRule(widget.rule, includeAmount: _withAmount);

  Future<void> _open() async {
    setState(() {
      _opening = true;
      _error = null;
    });
    final opened = await ref.read(calendarBridgeProvider).addEvent(_event);
    if (!mounted) return;
    if (opened) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _opening = false;
      _error =
          'No encontramos una app de calendario en tu teléfono. Instala una, '
          'como Google Calendar, y vuelve a intentarlo.';
    });
  }

  /// En Android va a Google Calendar si lo tiene (CalendarChannel.kt).
  static String _opensIn(TargetPlatform platform) =>
      platform == TargetPlatform.iOS
      ? 'Se abre el calendario del iPhone'
      : 'Se abre Google Calendar (o tu app de calendario, si no lo tienes)';

  String _repeats(CalendarEventDraft event) {
    final rule = widget.rule;
    final today = ref.today;
    if (event.recurrence == null) return 'Una sola vez';
    return [
      rule.frequency.label,
      if (rule.endDate case final end?)
        'hasta el ${DateLabels.short(end, today: today)}',
      if (CalendarEvents.needsMonthEnd(rule))
        'el último día en los meses más cortos',
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final event = _event;
    final today = ref.today;
    return SheetForm(
      error: _error,
      footer: FilledButton.icon(
        key: const Key('open-calendar'),
        onPressed: _opening ? null : () => unawaited(_open()),
        icon: const Icon(Icons.open_in_new),
        label: const Text('Abrir calendario'),
      ),
      children: [
        Text('Agregar al calendario', style: theme.textTheme.titleLarge),
        const SizedBox(height: 16),
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(event.title, style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                _Line(
                  icon: Icons.event_outlined,
                  text: DateLabels.header(event.date, today: today),
                ),
                _Line(icon: Icons.repeat, text: _repeats(event)),
                if (_withAmount)
                  _Line(
                    icon: Icons.payments_outlined,
                    text: event.description.split('\n').last,
                  ),
              ],
            ),
          ),
        ),
        if (event.repeatNote case final note?) ...[
          const SizedBox(height: 8),
          Text(note, style: theme.textTheme.bodySmall),
        ],
        const SizedBox(height: 8),
        SwitchListTile(
          key: const Key('calendar-amount'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Incluir monto en el evento'),
          subtitle: const Text('Lo verá quien vea tu calendario.'),
          value: _withAmount,
          onChanged: (v) => setState(() => _withAmount = v),
        ),
        const SizedBox(height: 4),
        Text(
          '${_opensIn(theme.platform)} con estos datos y tú decides si lo '
          'guardas. Hoymoni no lee ni cambia tu calendario.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
        ],
      ),
    );
  }
}
