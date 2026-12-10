import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/cards/card.dart';
import '../../../domain/cards/installment_schedule.dart';
import '../../../domain/errors.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../rates/presentation/terms_fields.dart';

/// Registra una compra a cuotas hecha antes de usar la app (D24): solo su
/// calendario, sin mover dinero.
Future<void> showLegacyPlanSheet(BuildContext context, CardSummary card) =>
    showSoftSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _LegacyPlanSheet(card: card),
    );

class _LegacyPlanSheet extends ConsumerStatefulWidget {
  const _LegacyPlanSheet({required this.card});

  final CardSummary card;

  @override
  ConsumerState<_LegacyPlanSheet> createState() => _LegacyPlanState();
}

class _LegacyPlanState extends ConsumerState<_LegacyPlanSheet> {
  final _description = TextEditingController();
  final _pending = TextEditingController();
  final _total = TextEditingController();
  final _paid = TextEditingController();
  final _terms = TermsForm();
  late var _nextDue = widget.card.nextDue(ref.today);
  String? _error;
  bool _saving = false;

  Currency get _currency => Currencies.byCode(widget.card.account.currencyCode);

  @override
  void dispose() {
    _description.dispose();
    _pending.dispose();
    _total.dispose();
    _paid.dispose();
    _terms.dispose();
    super.dispose();
  }

  /// Cuotas que faltan, con su capital si ya se sabe cuánto es.
  List<TermsInstallment> _schedule() {
    final total = int.tryParse(_total.text) ?? 0;
    final paid = int.tryParse(_paid.text) ?? 0;
    if (total < 2 ||
        total > InstallmentSchedule.maxInstallments ||
        paid >= total) {
      return const [];
    }
    final cycle = widget.card.details.cycle;
    final pending = MoneyFormatter.tryParse(_pending.text, _currency);
    List<ScheduledInstallment>? built;
    if (pending != null) {
      try {
        built = InstallmentSchedule.build(
          total: pending,
          count: total - paid,
          firstDue: _nextDue,
          cycle: cycle,
          firstNumber: paid + 1,
        );
      } on DomainException {
        // Se avisa al guardar.
      }
    }
    return [
      for (var i = 0; i < total - paid; i++)
        (
          number: paid + 1 + i,
          dueDate: cycle.addMonths(_nextDue, i),
          principal: built?[i].principal,
        ),
    ];
  }

  Future<void> _save() async {
    final pending = MoneyFormatter.tryParse(_pending.text, _currency);
    final total = int.tryParse(_total.text);
    final paid = int.tryParse(_paid.text.isEmpty ? '0' : _paid.text);
    if (pending == null || total == null || paid == null) {
      setState(
        () => _error = 'Escribe el valor pendiente y el número de cuotas.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(cardRepositoryProvider)
          .createLegacyPlan(
            LegacyPlanInput(
              cardId: widget.card.account.id,
              description: _description.text,
              totalCount: total,
              paidCount: paid,
              pending: pending,
              nextDue: _nextDue,
              terms: _terms.build(),
            ),
          );
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = errorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final digits = [FilteringTextInputFormatter.digitsOnly];
    return SheetForm(
      error: _error,
      footer: SheetActions(
        saveLabel: 'Agregar cuotas',
        onSave: () => unawaited(_save()),
        busy: _saving,
      ),
      children: [
        Text('Compra a cuotas anterior', style: theme.textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          'Para compras que ya venías pagando al empezar a usar la app. Su '
          'deuda ya está en la deuda inicial de la tarjeta: aquí solo se '
          'registra el calendario de las cuotas que faltan.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('legacy-description'),
          controller: _description,
          maxLength: 60,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: '¿Qué compraste?',
            counterText: '',
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('legacy-paid'),
                controller: _paid,
                keyboardType: TextInputType.number,
                inputFormatters: digits,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Cuotas pagadas'),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: TextField(
                key: const Key('legacy-total'),
                controller: _total,
                keyboardType: TextInputType.number,
                inputFormatters: digits,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'de (total)'),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        MoneyField(
          key: const Key('legacy-pending'),
          controller: _pending,
          currency: _currency,
          label: 'Capital que falta por pagar',
          helperText: 'Lo indica el extracto de la tarjeta.',
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        Text('Próxima cuota', style: theme.textTheme.labelLarge),
        const SizedBox(height: 4),
        DateChip(
          date: _nextDue,
          today: ref.today,
          onChanged: (d) => setState(() => _nextDue = d),
        ),
        if (_schedule() case final schedule when schedule.isNotEmpty) ...[
          const SizedBox(height: 16),
          InstallmentTermsFields(
            form: _terms,
            installments: schedule,
            onChanged: () => setState(() {}),
          ),
        ],
      ],
    );
  }
}
