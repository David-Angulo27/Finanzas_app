import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/reference_rates.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/exchange_rate.dart';
import '../../../core/money/money_input_formatter.dart';
import '../../../domain/cards/installment_terms.dart';
import '../../../domain/errors.dart';
import '../../../domain/rates/reference_rates.dart';
import '../../../domain/rates/saved_rates.dart';
import '../../../shared/widgets/currency_picker.dart';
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
          const _ReferenceSection(),
          const Divider(height: 32),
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
  final _value = TextEditingController();
  var _from = Currencies.usd.code;
  var _to = Currencies.cop.code;
  String? _error;

  /// En su orden habitual: "1 USD = … COP".
  ({String base, String quote}) get _pair => ExchangeRate.pairOf(_from, _to);

  void _choose({String? from, String? to}) => setState(() {
    final a = from ?? _from;
    final b = to ?? _to;
    // Dos veces la misma no es una tasa: se intercambian.
    final swap = a == b;
    final newFrom = swap ? _to : a;
    final newTo = swap ? _from : b;
    _from = newFrom;
    _to = newTo;
    _value.clear();
  });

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
      Row(
        children: [
          Expanded(
            child: CurrencyPickerField(
              key: const Key('rate-from'),
              label: 'De',
              compact: true,
              value: _from,
              onChanged: (c) => _choose(from: c),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: CurrencyPickerField(
              key: const Key('rate-to'),
              label: 'A',
              compact: true,
              value: _to,
              onChanged: (c) => _choose(to: c),
            ),
          ),
        ],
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

/// Tasas de referencia automáticas (D93): encenderlas o apagarlas, cuándo se
/// publicaron y las de la moneda principal frente al dólar y al euro.
class _ReferenceSection extends ConsumerStatefulWidget {
  const _ReferenceSection();

  @override
  ConsumerState<_ReferenceSection> createState() => _ReferenceSectionState();
}

class _ReferenceSectionState extends ConsumerState<_ReferenceSection> {
  bool _refreshing = false;

  /// "hoy", "ayer" o "el 19 dic".
  String _onDay(LocalDate date) {
    final label = DateLabels.short(date, today: ref.today);
    return switch (label) {
      'Hoy' => 'hoy',
      'Ayer' => 'ayer',
      _ => 'el $label',
    };
  }

  Future<void> _refresh() async {
    setState(() => _refreshing = true);
    final outcome = await ref.read(referenceRatesUpdaterProvider).refreshNow();
    if (!mounted) return;
    setState(() => _refreshing = false);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            outcome == RefreshOutcome.updated
                ? 'Tasas de referencia actualizadas.'
                : 'No se pudieron actualizar. Revisa tu conexión; mientras '
                      'tanto se usan las guardadas.',
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profile = ref.watch(profileProvider).value;
    final enabled = profile?.autoExchangeRates ?? false;
    final legs = ref.watch(referenceLegsProvider).value ?? const {};
    final main = profile?.mainCurrencyCode ?? Currencies.cop.code;
    final shown = [
      for (final other in [Currencies.usd.code, Currencies.eur.code])
        if (other != main) ReferenceRates.between(legs, main, other),
    ].nonNulls.toList();
    final latest = legs.values.isEmpty
        ? null
        : legs.values.map((l) => l.date).reduce((a, b) => a.isAfter(b) ? a : b);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SwitchListTile(
          key: const Key('auto-rates'),
          value: enabled,
          title: const Text('Tasas de referencia automáticas'),
          subtitle: const Text(
            'Una vez al día, la tasa oficial de cada banco central (en '
            'Colombia, la TRM), por medio de Frankfurter. Solo se piden los '
            'códigos de las monedas, nunca tus montos ni tus cuentas.',
          ),
          onChanged: profile == null
              ? null
              : (on) async {
                  await ref
                      .read(profileRepositoryProvider)
                      .setAutoExchangeRates(enabled: on);
                  if (on) unawaited(_refresh());
                },
        ),
        if (enabled) ...[
          for (final r in shown)
            ListTile(
              dense: true,
              leading: const Icon(Icons.public),
              title: Text(r.rate.label),
              subtitle: Text(r.sourceText),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    latest == null
                        ? 'Aún no se han descargado.'
                        : 'Publicadas ${_onDay(latest)}. '
                              'Son de referencia: tu banco puede aplicar '
                              'otra, y siempre la puedes cambiar a mano.',
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                TextButton(
                  key: const Key('refresh-rates'),
                  onPressed: _refreshing ? null : () => unawaited(_refresh()),
                  child: Text(_refreshing ? 'Actualizando…' : 'Actualizar'),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}
