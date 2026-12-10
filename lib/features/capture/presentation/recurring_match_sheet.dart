import 'package:material_ui/material_ui.dart';

import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/capture/capture.dart';
import '../../../domain/capture/capture_inbox.dart';
import '../../../domain/capture/recurring_matcher.dart';
import '../../../shared/widgets/sheet_form.dart';
import 'capture_widgets.dart';

/// El recurrente que es y el importe que se registra.
typedef RecurringChoice = ({RecurringMatch match, Money amount});

/// "12/12".
String shortDay(LocalDate date) => DateLabels.numeric(date).substring(0, 5);

/// Pregunta solo lo que haga falta: cuál recurrente es, si hay varios, y qué
/// importe registrar, si no es el programado.
Future<RecurringChoice?> chooseRecurring(
  BuildContext context,
  InboxItem item,
) async {
  final matches = item.matches;
  final scheduled = matches.first.rule.scheduledIn(
    item.transaction.currencyCode,
  );
  if (matches.length == 1 && item.transaction.amount == scheduled) {
    return (match: matches.single, amount: scheduled);
  }
  return showSoftSheet<RecurringChoice>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _RecurringMatchSheet(item),
  );
}

class _RecurringMatchSheet extends StatefulWidget {
  const _RecurringMatchSheet(this.item);

  final InboxItem item;

  @override
  State<_RecurringMatchSheet> createState() => _RecurringMatchSheetState();
}

class _RecurringMatchSheetState extends State<_RecurringMatchSheet> {
  late RecurringMatch _match = widget.item.matches.first;
  bool _useDetected = true;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = widget.item.transaction;
    final matches = widget.item.matches;
    final detected = t.amount;
    final scheduled = _match.rule.scheduledIn(t.currencyCode);
    final difference = _match.differenceFrom(detected);
    return SheetForm(
      footer: CaptureButton(
        label: 'Registrar',
        onPressed: () => Navigator.of(context).pop((
          match: _match,
          amount: _useDetected ? detected ?? scheduled : scheduled,
        )),
      ),
      children: [
        Text(
          matches.length > 1 ? '¿Cuál es?' : _match.rule.title,
          style: theme.textTheme.titleLarge,
        ),
        if (matches.length > 1) ...[
          const SizedBox(height: 8),
          RadioGroup<RecurringMatch>(
            groupValue: _match,
            onChanged: (m) => setState(() => _match = m ?? _match),
            child: Column(
              children: [
                for (final m in matches)
                  RadioListTile<RecurringMatch>(
                    contentPadding: EdgeInsets.zero,
                    value: m,
                    title: Text(m.rule.title),
                    subtitle: Text(
                      'Programado para el ${shortDay(m.date)} · '
                      '${MoneyFormatter.format(m.rule.scheduledIn(t.currencyCode))}',
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (difference != null) ...[
          const SizedBox(height: 8),
          Text(
            [
              if (t.type == DetectedType.income) 'Llegaron' else 'Te cobraron',
              MoneyFormatter.format(difference.abs()),
              if (difference.isPositive) 'más' else 'menos',
              'de lo programado. ¿Cuánto registramos?',
            ].join(' '),
          ),
          RadioGroup<bool>(
            groupValue: _useDetected,
            onChanged: (v) => setState(() => _useDetected = v ?? true),
            child: Column(
              children: [
                RadioListTile<bool>(
                  contentPadding: EdgeInsets.zero,
                  value: true,
                  title: Text(MoneyFormatter.format(detected!)),
                  subtitle: const Text('Lo que dice el mensaje'),
                ),
                RadioListTile<bool>(
                  contentPadding: EdgeInsets.zero,
                  value: false,
                  title: Text(MoneyFormatter.format(scheduled)),
                  subtitle: const Text('Lo programado'),
                ),
              ],
            ),
          ),
        ],
        if (detected == null) ...[
          const SizedBox(height: 8),
          Text(
            'No pudimos leer el importe: se registrará lo programado, '
            '${MoneyFormatter.format(scheduled)}.',
          ),
        ],
      ],
    );
  }
}
