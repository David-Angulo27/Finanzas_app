import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/reference_rates.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/exchange_rate.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/money/money_input_formatter.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/rates/conversion.dart';
import '../../../domain/rates/saved_rates.dart';
import '../../../shared/widgets/currency_picker.dart';
import 'saved_rates_sheet.dart';

/// Lo que el usuario escribe sobre la moneda de un importe: cuál es, la tasa
/// y, si lo corrigió, el total ya convertido.
class ExchangeForm {
  final rate = TextEditingController();
  final total = TextEditingController();

  /// Moneda elegida; `null` = la de la cuenta.
  String? currency;

  /// Lo último que se escribió fue el total, así que la tasa sale de él.
  bool totalIsExact = false;

  /// Muestra en [field] un importe ya guardado. Si se pagó en otra moneda,
  /// lo que se pagó en ella; entre dos cuentas de monedas distintas
  /// ([second] es la de la segunda), lo que movió la primera.
  void show(
    TextEditingController field,
    Money amount,
    CurrencyExchange? exchange, {
    String? second,
  }) {
    final original = exchange?.original;
    final inOther = original != null && original.currencyCode != second;
    final typed = inOther ? original : amount;
    field.text = MoneyFormatter.format(typed, withSymbol: false);
    if (exchange == null) return;
    currency = typed.currencyCode;
    rate.text = exchange.rate.valueText;
    total.text = MoneyFormatter.format(
      inOther ? amount : exchange.original,
      withSymbol: false,
    );
    totalIsExact = true;
  }

  /// Aplica lo escrito a [typed]. Lanza una `DomainException` si falta la
  /// tasa.
  ({Money amount, CurrencyExchange? exchange}) resolve(
    Conversion conversion,
    Money typed,
  ) {
    final to = conversion.counter;
    return conversion.resolve(
      typed,
      rate: to == null
          ? null
          : ExchangeRate.tryParse(rate.text, conversion.currency, to),
      total: to == null || !totalIsExact
          ? null
          : MoneyFormatter.tryParse(total.text, Currencies.byCode(to)),
    );
  }

  /// Como [resolve], pero `null` mientras falte algo.
  ({Money amount, CurrencyExchange? exchange})? tryResolve(
    Conversion conversion,
    Money? typed,
  ) {
    if (typed == null || !typed.isPositive) return null;
    try {
      return resolve(conversion, typed);
    } on Exception {
      return null;
    }
  }

  void dispose() {
    rate.dispose();
    total.dispose();
  }
}

/// Moneda del importe, a la derecha del campo. Por defecto es la de la
/// cuenta.
class CurrencySelector extends StatelessWidget {
  const CurrencySelector({
    required this.conversion,
    required this.onChanged,
    super.key,
  });

  final Conversion conversion;
  final ValueChanged<String> onChanged;

  Future<void> _pick(BuildContext context) async {
    final code = await showCurrencyPicker(
      context,
      selected: conversion.currency,
      options: conversion.options,
      title: 'Moneda del importe',
    );
    if (code != null && code != conversion.currency) onChanged(code);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = Currencies.byCode(conversion.currency);
    return Tooltip(
      message: 'Elegir moneda',
      child: InkWell(
        key: const Key('currency-selector'),
        borderRadius: BorderRadius.circular(24),
        onTap: () => unawaited(_pick(context)),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CurrencyBadge(current, style: theme.textTheme.titleMedium),
              const Icon(Icons.arrow_drop_down),
            ],
          ),
        ),
      ),
    );
  }
}

/// Importe con su moneda.
class CurrencyAmountField extends StatelessWidget {
  const CurrencyAmountField({
    required this.controller,
    required this.conversion,
    required this.onCurrency,
    this.label = 'Importe',
    this.helperText,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final Conversion conversion;
  final ValueChanged<String> onCurrency;
  final String label;
  final String? helperText;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final currency = Currencies.byCode(conversion.currency);
    return TextField(
      controller: controller,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [MoneyInputFormatter.forCurrency(currency)],
      style: Theme.of(context).textTheme.headlineMedium,
      decoration: InputDecoration(
        prefixText: '${currency.symbol} ',
        hintText: '0',
        labelText: label,
        helperText: helperText,
        helperMaxLines: 3,
        suffixIcon: CurrencySelector(
          conversion: conversion,
          onChanged: onCurrency,
        ),
      ),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    );
  }
}

/// Tasa de cambio y total convertido. No ocupa espacio si el importe ya está
/// en la moneda de la cuenta.
class ExchangeSection extends ConsumerStatefulWidget {
  const ExchangeSection({
    required this.form,
    required this.conversion,
    required this.amount,
    required this.onChanged,
    super.key,
  });

  final ExchangeForm form;
  final Conversion conversion;

  /// El campo del importe: al escribir en él se actualiza el total.
  final TextEditingController amount;
  final VoidCallback onChanged;

  @override
  ConsumerState<ExchangeSection> createState() => _ExchangeSectionState();
}

class _ExchangeSectionState extends ConsumerState<ExchangeSection> {
  bool _suggested = false;
  late String _lastAmount = widget.amount.text;

  ExchangeForm get _form => widget.form;
  Conversion get _conversion => widget.conversion;
  Currency get _from => Currencies.byCode(_conversion.currency);
  Currency get _to => Currencies.byCode(_conversion.counter!);

  Money? get _typed => MoneyFormatter.tryParse(widget.amount.text, _from);

  ExchangeRate? get _rate =>
      ExchangeRate.tryParse(_form.rate.text, _from.code, _to.code);

  @override
  void initState() {
    super.initState();
    widget.amount.addListener(_amountChanged);
  }

  @override
  void didUpdateWidget(ExchangeSection old) {
    super.didUpdateWidget(old);
    if (old.amount != widget.amount) {
      old.amount.removeListener(_amountChanged);
      widget.amount.addListener(_amountChanged);
    }
    final pair = {old.conversion.currency, old.conversion.counter};
    final now = {_conversion.currency, _conversion.counter};
    if (!now.containsAll(pair) || !pair.containsAll(now)) {
      // Otra pareja de monedas: la tasa anterior ya no sirve.
      _afterBuild(() {
        _form.rate.clear();
        _form.total.clear();
        _form.totalIsExact = false;
        _suggested = false;
      });
    } else if (old.conversion.currency != _conversion.currency) {
      // La misma pareja al revés: sirve la tasa, no el total.
      _afterBuild(_fromRate);
    }
  }

  @override
  void dispose() {
    widget.amount.removeListener(_amountChanged);
    super.dispose();
  }

  /// Los campos no se pueden cambiar mientras se dibuja.
  void _afterBuild(VoidCallback change) =>
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        change();
        setState(() {});
        widget.onChanged();
      });

  void _amountChanged() {
    // También avisa al mover el cursor.
    if (widget.amount.text == _lastAmount) return;
    _lastAmount = widget.amount.text;
    _fromRate();
  }

  /// El total sale del importe y la tasa.
  void _fromRate() {
    _form.totalIsExact = false;
    if (!_conversion.isNeeded) return;
    final typed = _typed;
    final rate = _rate;
    _form.total.text = typed == null || rate == null
        ? ''
        : MoneyFormatter.format(rate.convert(typed), withSymbol: false);
  }

  /// La tasa sale del importe y del total que cobraron.
  void _fromTotal() {
    final typed = _typed;
    final total = MoneyFormatter.tryParse(_form.total.text, _to);
    final rate = typed == null || total == null
        ? null
        : ExchangeRate.between(typed, total);
    if (rate == null) return;
    _form
      ..rate.text = rate.valueText
      ..totalIsExact = true;
  }

  /// "de hoy", "de ayer" o "del 19 dic".
  String _when(LocalDate date) {
    final label = DateLabels.short(date, today: ref.today);
    return switch (label) {
      'Hoy' => 'de hoy',
      'Ayer' => 'de ayer',
      _ => 'del $label',
    };
  }

  void _use(ExchangeRate rate) {
    _form.rate.text = rate.valueText;
    _fromRate();
    setState(() {});
    widget.onChanged();
  }

  Future<void> _openHistory() async {
    final rate = await showExchangeRatesSheet(
      context,
      base: _from.code,
      quote: _to.code,
    );
    if (rate != null && mounted) _use(rate);
  }

  @override
  Widget build(BuildContext context) {
    if (!_conversion.isNeeded) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final ratesAsync = ref.watch(exchangeRatesProvider);
    final saved = [
      for (final r in ratesAsync.value ?? const <SavedExchangeRate>[])
        if (r.rate.isFor(_from.code, _to.code)) r.rate,
    ];
    // La de referencia del día (D93), si están encendidas y ya llegaron.
    final legsAsync = ref.watch(referenceLegsProvider);
    final reference = ref.watch(referenceRateProvider((_from.code, _to.code)));
    // Propone la de referencia; si no hay, la última que se usó entre estas
    // monedas. Nunca reemplaza lo que ya se escribió.
    if (!_suggested && ratesAsync.hasValue && !legsAsync.isLoading) {
      _suggested = true;
      final proposed = reference?.rate ?? (saved.isEmpty ? null : saved.first);
      if (_form.rate.text.isEmpty && proposed != null) {
        _afterBuild(() {
          if (_form.rate.text.isNotEmpty) return;
          _form.rate.text = proposed.valueText;
          _fromRate();
        });
      }
    }
    final pair = ExchangeRate.pairOf(_from.code, _to.code);
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('exchange-rate'),
            controller: _form.rate,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              MoneyInputFormatter.forExchange(
                Currencies.byCode(pair.quote),
                maxDecimals: ExchangeRate.maxDecimals,
              ),
            ],
            decoration: InputDecoration(
              labelText: 'Tasa de cambio',
              prefixText:
                  '1 ${pair.base} = '
                  '${Currencies.byCode(pair.quote).symbol} ',
              hintText: '0',
              suffixIcon: IconButton(
                key: const Key('exchange-history'),
                tooltip: 'Tasas guardadas',
                icon: const Icon(Icons.history),
                onPressed: () => unawaited(_openHistory()),
              ),
            ),
            onChanged: (_) {
              _fromRate();
              setState(() {});
              widget.onChanged();
            },
          ),
          if (reference != null || saved.length > 1) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                if (reference != null)
                  ChoiceChip(
                    key: const Key('exchange-reference'),
                    avatar: const Icon(Icons.public, size: 18),
                    label: Text(
                      'Referencia ${_when(reference.date)}: '
                      '${reference.rate.valueText}',
                    ),
                    selected: reference.rate == _rate,
                    onSelected: (_) => _use(reference.rate),
                  ),
                for (final r in saved.take(3))
                  if (r != reference?.rate)
                    ChoiceChip(
                      label: Text(r.valueText),
                      selected: r == _rate,
                      onSelected: (_) => _use(r),
                    ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            key: const Key('exchange-total'),
            controller: _form.total,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [MoneyInputFormatter.forCurrency(_to)],
            decoration: InputDecoration(
              labelText: 'Total en ${_to.code}',
              prefixText: '${_to.symbol} ',
              hintText: '0',
            ),
            onChanged: (_) {
              _fromTotal();
              setState(() {});
              widget.onChanged();
            },
          ),
          const SizedBox(height: 8),
          Text(
            [
              if (reference != null && reference.rate == _rate)
                'Tasa de referencia ${_when(reference.date)} '
                    '(${reference.sourceText}), no la de tu banco.',
              if (saved.isEmpty && reference == null && _form.rate.text.isEmpty)
                'Escribe la tasa, o el total si ya sabes cuánto fue.'
              else
                'Corrige la tasa o el total si tu banco aplicó otra.',
            ].join(' '),
            key: const Key('exchange-help'),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
