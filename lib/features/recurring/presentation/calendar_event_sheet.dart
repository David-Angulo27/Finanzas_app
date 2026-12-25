import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../domain/achievements/achievement.dart';
import '../../../domain/cards/card.dart';
import '../../../domain/loans/loan.dart';
import '../../../domain/recurring/calendar_event.dart';
import '../../../domain/recurring/recurring.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../achievements/achievement_providers.dart';

/// "Agregar al calendario" de un pago recurrente (D86): muestra el evento y
/// abre la app de calendario del teléfono con él ya lleno.
Future<void> showCalendarEventSheet(BuildContext context, RecurringRule rule) =>
    _show(
      context,
      event: (withAmount) =>
          CalendarEvents.forRule(rule, includeAmount: withAmount),
      repeats: (event, today) => event.recurrence == null
          ? 'Una sola vez'
          : [
              rule.frequency.label,
              if (rule.endDate case final end?)
                'hasta el ${DateLabels.short(end, today: today)}',
              if (CalendarEvents.needsMonthEnd(rule))
                'el último día en los meses más cortos',
            ].join(', '),
    );

/// La cuota de un préstamo (D98). No hace nada si ya se pagó todo.
Future<void> showLoanCalendarSheet(BuildContext context, Loan loan) async {
  if (CalendarEvents.forLoan(loan, includeAmount: false) == null) return;
  await _show(
    context,
    event: (withAmount) =>
        CalendarEvents.forLoan(loan, includeAmount: withAmount)!,
    repeats: (event, today) => switch ((event.recurrence, loan.lastDue)) {
      (null, _) when event.repeatNote == null => 'Es la última cuota',
      (null, _) => 'Una sola vez',
      (_, final last?) =>
        'Cada mes, hasta el ${DateLabels.short(last, today: today)}',
      (_, null) => 'Cada mes',
    },
  );
}

/// Las cuotas de un avance (D100), hasta la última.
Future<void> showPlanCalendarSheet(
  BuildContext context,
  InstallmentPlanView plan,
) async {
  if (CalendarEvents.forPlan(plan, includeAmount: false) == null) return;
  final last = plan.installments.last.dueDate;
  await _show(
    context,
    event: (withAmount) =>
        CalendarEvents.forPlan(plan, includeAmount: withAmount)!,
    repeats: (event, today) => switch (event.recurrence) {
      null when event.repeatNote == null => 'Es la última cuota',
      null => 'Una sola vez',
      _ => 'Cada mes, hasta el ${DateLabels.short(last, today: today)}',
    },
  );
}

/// El día de pago de una tarjeta de crédito (D98). Sin monto: cambia cada
/// mes.
Future<void> showCardCalendarSheet(
  BuildContext context,
  CardSummary card,
  LocalDate today,
) => _show(
  context,
  event: (_) => CalendarEvents.forCard(card, today),
  repeats: (event, _) => event.recurrence == null ? 'Una sola vez' : 'Cada mes',
  offersAmount: false,
);

Future<void> _show(
  BuildContext context, {
  required CalendarEventDraft Function(bool withAmount) event,
  required String Function(CalendarEventDraft event, LocalDate today) repeats,
  bool offersAmount = true,
}) => showSoftSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _CalendarEventSheet(
    event: event,
    repeats: repeats,
    offersAmount: offersAmount,
  ),
);

class _CalendarEventSheet extends ConsumerStatefulWidget {
  const _CalendarEventSheet({
    required this.event,
    required this.repeats,
    required this.offersAmount,
  });

  final CalendarEventDraft Function(bool withAmount) event;
  final String Function(CalendarEventDraft event, LocalDate today) repeats;

  /// Con el interruptor del monto (no en las tarjetas: cambia cada mes).
  final bool offersAmount;

  @override
  ConsumerState<_CalendarEventSheet> createState() =>
      _CalendarEventSheetState();
}

class _CalendarEventSheetState extends ConsumerState<_CalendarEventSheet> {
  /// Apagado cada vez: el monto solo va si la persona lo pide.
  bool _withAmount = false;
  bool _opening = false;
  String? _error;

  CalendarEventDraft get _event => widget.event(_withAmount);

  Future<void> _open() async {
    setState(() {
      _opening = true;
      _error = null;
    });
    final opened = await ref.read(calendarBridgeProvider).addEvent(_event);
    if (!mounted) return;
    if (opened) {
      ref.read(unlockAchievementProvider)(Achievement.inCalendar);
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
                _Line(icon: Icons.repeat, text: widget.repeats(event, today)),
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
        if (widget.offersAmount)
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
