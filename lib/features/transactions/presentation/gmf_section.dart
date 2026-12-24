import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/money/money_input_formatter.dart';
import '../../../domain/ledger/gmf.dart';

/// Lo que la persona decide sobre el cuatro por mil (D106) en el formulario.
/// Siempre empieza apagado: solo se aplica si ella lo enciende.
class GmfForm {
  final amount = TextEditingController();

  bool isOn = false;

  /// Escribió otro valor (lo que cobró su banco): ya no se recalcula.
  bool _edited = false;

  /// Al editar un movimiento que ya lo tenía.
  void load(Money? gmf) {
    if (gmf == null) return;
    isOn = true;
    _edited = true;
    amount.text = MoneyFormatter.format(gmf, withSymbol: false);
  }

  void toggle(bool on, Money? base) {
    isOn = on;
    if (on && (!_edited || amount.text.isEmpty)) {
      _edited = false;
      _suggest(base);
    }
  }

  /// Cambió el importe: si el impuesto es el calculado, se calcula de nuevo.
  void baseChanged(Money? base) {
    if (isOn && !_edited) _suggest(base);
  }

  void edited() => _edited = true;

  void _suggest(Money? base) {
    amount.text = base == null
        ? ''
        : MoneyFormatter.format(Gmf.suggest(base), withSymbol: false);
  }

  /// El valor escrito, o `null` si está apagado. Lanza si está encendido
  /// pero no se puede leer.
  Money? value(String currencyCode) {
    if (!isOn) return null;
    return MoneyFormatter.tryParse(
      amount.text,
      Currencies.byCode(currencyCode),
    );
  }

  void dispose() => amount.dispose();
}

/// "Aplicar cuatro por mil": el interruptor y, encendido, el valor que se
/// puede corregir y el desglose (valor original, 4×1.000 y total).
class GmfSection extends StatelessWidget {
  const GmfSection({
    required this.form,
    required this.base,
    required this.isIncome,
    required this.onChanged,
    super.key,
  });

  final GmfForm form;

  /// El valor original que se escribió, si ya se puede leer. Se lee al
  /// tocar el interruptor: el importe pudo cambiar sin redibujar esto.
  final Money? Function() base;

  /// En un ingreso se descuenta de lo que llega.
  final bool isIncome;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final typed = base();
    final gmf = typed == null ? null : form.value(typed.currencyCode);
    // Material (no una caja pintada): así se ve el toque del interruptor.
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Material(
        color: form.isOn
            ? scheme.primaryContainer.withValues(alpha: 0.35)
            : scheme.surfaceContainerHighest.withValues(alpha: 0.5),
        borderRadius: BorderRadius.circular(16),
        clipBehavior: Clip.antiAlias,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SwitchListTile(
                key: const Key('gmf-switch'),
                contentPadding: EdgeInsets.zero,
                value: form.isOn,
                onChanged: (on) {
                  form.toggle(on, base());
                  onChanged();
                },
                title: const Text('Aplicar cuatro por mil (${Gmf.label})'),
                subtitle: Text(
                  form.isOn
                      ? isIncome
                            ? 'Se descuenta de lo que recibes.'
                            : 'Se suma a lo que sale de la cuenta.'
                      : 'Solo si tu banco te lo cobró.',
                ),
              ),
              if (form.isOn) ...[
                Padding(
                  padding: const EdgeInsets.only(right: 8, bottom: 8),
                  child: TextField(
                    key: const Key('gmf-amount'),
                    controller: form.amount,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: <TextInputFormatter>[
                      MoneyInputFormatter.forCurrency(Currencies.cop),
                    ],
                    decoration: InputDecoration(
                      labelText: 'Valor del ${Gmf.label}',
                      prefixText: '${Currencies.cop.symbol} ',
                      helperText:
                          'Calculado al 0,4 %. Cámbialo si tu banco '
                          'cobró otro valor.',
                      helperMaxLines: 2,
                    ),
                    onChanged: (_) {
                      form.edited();
                      onChanged();
                    },
                  ),
                ),
                if (typed case final base? when gmf != null && base.isPositive)
                  _Breakdown(base: base, gmf: gmf, isIncome: isIncome),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Breakdown extends StatelessWidget {
  const _Breakdown({
    required this.base,
    required this.gmf,
    required this.isIncome,
  });

  final Money base;
  final Money gmf;
  final bool isIncome;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final strong = theme.textTheme.titleSmall;
    Widget row(String label, String value, TextStyle? style, Key key) =>
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            children: [
              Expanded(child: Text(label, style: style)),
              Text(value, key: key, style: style),
            ],
          ),
        );
    final total = isIncome ? base - gmf : base + gmf;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 0, 8, 12),
      child: Column(
        children: [
          row(
            'Valor original',
            MoneyFormatter.format(base),
            muted,
            const Key('gmf-original'),
          ),
          row(
            Gmf.label,
            '${isIncome ? '−' : '+'} ${MoneyFormatter.format(gmf)}',
            muted,
            const Key('gmf-value'),
          ),
          const Divider(height: 12),
          row(
            isIncome ? 'Recibes' : 'Total',
            MoneyFormatter.format(total),
            strong,
            const Key('gmf-total'),
          ),
        ],
      ),
    );
  }
}
