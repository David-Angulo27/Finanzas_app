import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/app_shapes.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/money/money_input_formatter.dart';
import '../../../core/year_month.dart';
import '../../../domain/cards/installment_terms.dart';
import '../../../domain/errors.dart';
import 'saved_rates_sheet.dart';

/// Lo que el usuario escribe sobre los intereses de una compra a cuotas.
class TermsForm {
  TermsForm([InstallmentTerms terms = InstallmentTerms.zero]) {
    load(terms);
  }

  final rate = TextEditingController();
  final note = TextEditingController();
  bool hasInterest = false;
  InterestBasis basis = InterestBasis.monthly;
  int from = 1;

  void load(InstallmentTerms terms) {
    hasInterest = !terms.isZero;
    rate.text = terms.rate?.valueText ?? '';
    basis = terms.rate?.basis ?? InterestBasis.monthly;
    from = terms.fromNumber;
    note.text = terms.note ?? '';
  }

  /// Lanza una `DomainException` si la tasa no es válida.
  InstallmentTerms build() {
    final text = note.text.trim().isEmpty ? null : note.text.trim();
    if (!hasInterest) return InstallmentTerms(note: text);
    final parsed = InterestRate.tryParse(rate.text, basis);
    if (parsed == null) {
      throw const DomainException(
        'Escribe la tasa de interés, por ejemplo 1,85. Si no tiene, elige '
        'tasa cero.',
      );
    }
    return InstallmentTerms(rate: parsed, fromNumber: from, note: text);
  }

  void dispose() {
    rate.dispose();
    note.dispose();
  }
}

/// Una cuota del calendario, para elegir desde cuál se cobran intereses.
typedef TermsInstallment = ({int number, LocalDate dueDate, Money? principal});

/// Tasa cero o tasa propia desde cierto mes, con una nota.
class InstallmentTermsFields extends ConsumerWidget {
  const InstallmentTermsFields({
    required this.form,
    required this.installments,
    required this.onChanged,
    super.key,
  });

  final TermsForm form;
  final List<TermsInstallment> installments;
  final VoidCallback onChanged;

  Future<void> _openHistory(BuildContext context) async {
    final saved = await showInterestRatesSheet(context);
    if (saved == null) return;
    form
      ..rate.text = saved.rate.valueText
      ..basis = saved.rate.basis;
    if (form.note.text.trim().isEmpty) form.note.text = saved.note ?? '';
    onChanged();
  }

  static String _month(LocalDate date) =>
      DateLabels.monthShort(YearMonth(date.year, date.month), withYear: true);

  /// "Cuota 1: $333.333 + $18.500 de interés. En total, unos $37.000 de
  /// intereses."
  String? _estimate() {
    final principals = [for (final i in installments) ?i.principal];
    if (principals.isEmpty || principals.length != installments.length) {
      return null;
    }
    final rate = InterestRate.tryParse(form.rate.text, form.basis);
    if (rate == null) return null;
    final interests = InstallmentTerms(
      rate: rate,
      fromNumber: form.from,
    ).interests(principals, firstNumber: installments.first.number);
    final first = interests.indexWhere((m) => m.isPositive);
    if (first < 0) return null;
    final total = interests.reduce((a, b) => a + b);
    return 'Cuota ${installments[first].number}: '
        '${MoneyFormatter.format(principals[first])} + '
        '${MoneyFormatter.format(interests[first])} de interés. En total, '
        'unos ${MoneyFormatter.format(total)} de intereses.';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final numbers = {for (final i in installments) i.number};
    if (numbers.isNotEmpty && !numbers.contains(form.from)) {
      form.from = installments.first.number;
    }
    final estimate = form.hasInterest ? _estimate() : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Intereses', style: theme.textTheme.labelLarge),
        const SizedBox(height: 8),
        SegmentedButton<bool>(
          key: const Key('terms-kind'),
          segments: const [
            ButtonSegment(value: false, label: Text('Tasa cero')),
            ButtonSegment(value: true, label: Text('Con interés')),
          ],
          selected: {form.hasInterest},
          showSelectedIcon: false,
          onSelectionChanged: (s) {
            form.hasInterest = s.first;
            onChanged();
          },
        ),
        if (form.hasInterest) ...[
          const SizedBox(height: 12),
          TextField(
            key: const Key('terms-rate'),
            controller: form.rate,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              MoneyInputFormatter(
                maxDecimals: InterestRate.maxDecimals,
                dotAfter: 1,
              ),
            ],
            decoration: InputDecoration(
              labelText: 'Tasa de interés',
              hintText: '1,85',
              suffixText: '%',
              suffixIcon: IconButton(
                key: const Key('terms-history'),
                tooltip: 'Tasas guardadas',
                icon: const Icon(Icons.history),
                onPressed: () => unawaited(_openHistory(context)),
              ),
            ),
            onChanged: (_) => onChanged(),
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<InterestBasis>(
            key: ValueKey('terms-basis-${form.basis.name}'),
            borderRadius: BorderRadius.circular(AppRadii.field),
            isExpanded: true,
            initialValue: form.basis,
            decoration: const InputDecoration(labelText: 'La tasa es'),
            items: [
              for (final b in InterestBasis.values)
                DropdownMenuItem(value: b, child: Text(b.label)),
            ],
            onChanged: (b) {
              form.basis = b ?? form.basis;
              onChanged();
            },
          ),
          const SizedBox(height: 12),
          DropdownButtonFormField<int>(
            key: ValueKey('terms-from-${form.from}-${installments.length}'),
            borderRadius: BorderRadius.circular(AppRadii.field),
            isExpanded: true,
            initialValue: numbers.contains(form.from) ? form.from : null,
            decoration: InputDecoration(
              labelText: 'Se cobra desde',
              helperText: form.from > (installments.firstOrNull?.number ?? 1)
                  ? 'Las cuotas anteriores quedan a tasa cero.'
                  : 'Elige otro mes si las primeras son a tasa cero.',
            ),
            items: [
              for (final i in installments)
                DropdownMenuItem(
                  value: i.number,
                  child: Text('Cuota ${i.number} · ${_month(i.dueDate)}'),
                ),
            ],
            onChanged: (n) {
              form.from = n ?? form.from;
              onChanged();
            },
          ),
          const SizedBox(height: 8),
          Text(
            [
              ?estimate,
              'Es un estimado sobre lo que falta por pagar: el valor exacto '
                  'lo dice tu extracto.',
            ].join(' '),
            key: const Key('terms-estimate'),
            style: theme.textTheme.bodySmall,
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          key: const Key('terms-note'),
          controller: form.note,
          maxLength: InstallmentTerms.maxNote,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Nota (opcional)',
            hintText: 'Cómo funciona: 0 % los 3 primeros meses…',
            counterText: '',
          ),
        ),
      ],
    );
  }
}
