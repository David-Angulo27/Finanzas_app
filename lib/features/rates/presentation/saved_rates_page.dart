import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/exchange_rate.dart';
import '../../../core/money/money_input_formatter.dart';
import '../../../domain/cards/installment_terms.dart';
import '../../../domain/errors.dart';
import '../../../domain/rates/saved_rates.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../../shared/widgets/sheet_form.dart';
import 'saved_rates_sheet.dart';

/// Ajustes → Tasas guardadas: las de cambio y las de interés que se han
/// usado.
class SavedRatesPage extends ConsumerWidget {
  const SavedRatesPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final exchange =
        ref.watch(exchangeRatesProvider).value ?? const <SavedExchangeRate>[];
    final interest =
        ref.watch(interestRatesProvider).value ?? const <SavedInterestRate>[];

    Widget text(String value) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Text(value, style: theme.textTheme.bodyMedium),
    );
    Widget header(String title, Key key, VoidCallback onAdd) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 4, 0),
      child: Row(
        children: [
          Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
          TextButton.icon(
            key: key,
            onPressed: onAdd,
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Agregar'),
          ),
        ],
      ),
    );

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Tasas guardadas')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(0, 8, 0, 32)),
        children: [
          text(
            'Cada tasa que usas queda aquí para elegirla otra vez, sin '
            'internet. Borrar una no cambia lo que ya registraste.',
          ),
          header(
            'De cambio',
            const Key('add-exchange-rate'),
            () => unawaited(_open(context, const _ExchangeRateSheet())),
          ),
          if (exchange.isEmpty) text('Todavía no hay.'),
          for (final r in exchange) ExchangeRateTile(r),
          const Divider(height: 32),
          header(
            'De interés',
            const Key('add-interest-rate'),
            () => unawaited(_open(context, const _InterestRateSheet())),
          ),
          if (interest.isEmpty) text('Todavía no hay.'),
          for (final r in interest) InterestRateTile(r),
        ],
      ),
    );
  }

  static Future<void> _open(BuildContext context, Widget sheet) =>
      showSoftSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        showDragHandle: true,
        builder: (_) => sheet,
      );
}

class _ExchangeRateSheet extends ConsumerStatefulWidget {
  const _ExchangeRateSheet();

  @override
  ConsumerState<_ExchangeRateSheet> createState() => _ExchangeRateSheetState();
}

class _ExchangeRateSheetState extends ConsumerState<_ExchangeRateSheet> {
  /// Todas las parejas de monedas, en su orden habitual.
  static final _pairs = [
    for (final (i, a) in Currencies.all.indexed)
      for (final b in Currencies.all.skip(i + 1))
        ExchangeRate.pairOf(a.code, b.code),
  ];

  final _value = TextEditingController();
  var _pair = _pairs.first;
  String? _error;

  @override
  void dispose() {
    _value.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final rate = ExchangeRate.tryParse(_value.text, _pair.base, _pair.quote);
    if (rate == null) {
      setState(() => _error = 'Escribe la tasa de cambio.');
      return;
    }
    try {
      await ref.read(ratesRepositoryProvider).saveExchangeRate(rate);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) => SheetForm(
    error: _error,
    footer: SheetActions(
      saveLabel: 'Guardar',
      onSave: () => unawaited(_save()),
    ),
    children: [
      Text('Tasa de cambio', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 16),
      DropdownButtonFormField<({String base, String quote})>(
        borderRadius: BorderRadius.circular(AppRadii.field),
        initialValue: _pair,
        decoration: const InputDecoration(labelText: 'Monedas'),
        items: [
          for (final p in _pairs)
            DropdownMenuItem(value: p, child: Text('${p.base} a ${p.quote}')),
        ],
        onChanged: (p) => setState(() => _pair = p ?? _pair),
      ),
      const SizedBox(height: 12),
      TextField(
        key: const Key('new-exchange-rate'),
        controller: _value,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          MoneyInputFormatter.forExchange(
            Currencies.byCode(_pair.quote),
            maxDecimals: ExchangeRate.maxDecimals,
          ),
        ],
        decoration: InputDecoration(
          labelText: 'Tasa',
          prefixText:
              '1 ${_pair.base} = ${Currencies.byCode(_pair.quote).symbol} ',
          hintText: '0',
        ),
        onSubmitted: (_) => unawaited(_save()),
      ),
    ],
  );
}

class _InterestRateSheet extends ConsumerStatefulWidget {
  const _InterestRateSheet();

  @override
  ConsumerState<_InterestRateSheet> createState() => _InterestRateSheetState();
}

class _InterestRateSheetState extends ConsumerState<_InterestRateSheet> {
  final _value = TextEditingController();
  final _note = TextEditingController();
  InterestBasis _basis = InterestBasis.monthly;
  String? _error;

  @override
  void dispose() {
    _value.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    try {
      final rate = InterestRate.tryParse(_value.text, _basis);
      if (rate == null) {
        throw const DomainException(
          'Escribe la tasa de interés, por ejemplo 1,85.',
        );
      }
      await ref
          .read(ratesRepositoryProvider)
          .saveInterestRate(rate, note: _note.text);
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    }
  }

  @override
  Widget build(BuildContext context) => SheetForm(
    error: _error,
    footer: SheetActions(
      saveLabel: 'Guardar',
      onSave: () => unawaited(_save()),
    ),
    children: [
      Text('Tasa de interés', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 16),
      TextField(
        key: const Key('new-interest-rate'),
        controller: _value,
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          MoneyInputFormatter(
            maxDecimals: InterestRate.maxDecimals,
            dotAfter: 1,
          ),
        ],
        decoration: const InputDecoration(
          labelText: 'Tasa',
          hintText: '1,85',
          suffixText: '%',
        ),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<InterestBasis>(
        borderRadius: BorderRadius.circular(AppRadii.field),
        isExpanded: true,
        initialValue: _basis,
        decoration: const InputDecoration(labelText: 'La tasa es'),
        items: [
          for (final b in InterestBasis.values)
            DropdownMenuItem(value: b, child: Text(b.label)),
        ],
        onChanged: (b) => setState(() => _basis = b ?? _basis),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _note,
        maxLength: InstallmentTerms.maxNote,
        minLines: 1,
        maxLines: 3,
        textCapitalization: TextCapitalization.sentences,
        decoration: const InputDecoration(
          labelText: 'Nota (opcional)',
          hintText: 'De qué tarjeta es, cómo funciona…',
          counterText: '',
        ),
      ),
    ],
  );
}
