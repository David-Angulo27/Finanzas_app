import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_shapes.dart';
import '../../app/theme/soft_transitions.dart';
import '../../core/date_labels.dart';
import '../../core/local_date.dart';
import '../../core/money/currency.dart';
import '../../core/money/money_input_formatter.dart';
import '../../domain/accounts/account.dart';

/// Lista desplegable de cuentas.
class AccountDropdown extends StatelessWidget {
  const AccountDropdown({
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    super.key,
  });

  final String label;
  final String? value;
  final List<Account> options;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final valid = options.any((a) => a.id == value) ? value : null;
    return DropdownButtonFormField<String>(
      borderRadius: BorderRadius.circular(AppRadii.field),
      isExpanded: true,
      // La clave fuerza a reconstruir el campo cuando cambia la selección
      // desde fuera (p. ej. al cambiar el tipo de movimiento).
      key: ValueKey('$label-$valid-${options.length}'),
      initialValue: valid,
      decoration: InputDecoration(labelText: label),
      hint: options.isEmpty ? const Text('No hay cuentas disponibles') : null,
      items: [
        for (final a in options)
          DropdownMenuItem(
            value: a.id,
            child: Text(
              a.isArchived ? '${a.name} (archivada)' : a.name,
              overflow: TextOverflow.ellipsis,
            ),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// Últimos 4 dígitos de una cuenta o tarjeta. Sirven para saber de cuál es
/// un movimiento detectado.
class LastDigitsField extends StatelessWidget {
  const LastDigitsField(this.controller, {super.key});

  final TextEditingController controller;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    keyboardType: TextInputType.number,
    maxLength: 4,
    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
    decoration: const InputDecoration(
      labelText: 'Últimos 4 dígitos (opcional)',
      helperText:
          'Para reconocerla en los mensajes del banco. Nunca escribas el '
          'número completo.',
      helperMaxLines: 2,
    ),
  );
}

/// Campo de importe en una moneda (solo enteros en unidad mínima).
class MoneyField extends StatelessWidget {
  const MoneyField({
    required this.controller,
    required this.currency,
    this.label = 'Importe',
    this.helperText,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
    super.key,
  });

  final TextEditingController controller;
  final Currency currency;
  final String label;
  final String? helperText;
  final bool autofocus;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => TextField(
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
    ),
    onChanged: onChanged,
    onSubmitted: onSubmitted,
  );
}

/// Fecha seleccionable como chip.
class DateChip extends StatelessWidget {
  const DateChip({
    required this.date,
    required this.today,
    required this.onChanged,
    this.firstDate,
    this.lastDate,
    super.key,
  });

  final LocalDate date;
  final LocalDate today;
  final ValueChanged<LocalDate> onChanged;
  final LocalDate? firstDate;

  /// Por defecto, hasta un año después de hoy.
  final LocalDate? lastDate;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.centerLeft,
    child: ActionChip(
      avatar: const Icon(Icons.calendar_today_outlined, size: 18),
      label: Text(DateLabels.short(date, today: today)),
      onPressed: () => unawaited(() async {
        // Si no, al cerrar el calendario vuelve a abrirse el teclado.
        FocusManager.instance.primaryFocus?.unfocus();
        final picked = await showSoftDatePicker(
          context: context,
          initialDate: date.toDateTime(),
          firstDate: (firstDate ?? LocalDate(2000, 1, 1)).toDateTime(),
          lastDate: (lastDate ?? today.addDays(366)).toDateTime(),
        );
        if (picked != null) onChanged(LocalDate.fromDateTime(picked));
      }()),
    ),
  );
}

/// Pie de un panel (va en `SheetForm.footer`): eliminar (si se edita) y
/// guardar.
class SheetActions extends StatelessWidget {
  const SheetActions({
    required this.saveLabel,
    required this.onSave,
    this.onDelete,
    this.busy = false,
    super.key,
  });

  final String saveLabel;
  final VoidCallback onSave;
  final VoidCallback? onDelete;
  final bool busy;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      if (onDelete != null) ...[
        IconButton.outlined(
          tooltip: 'Eliminar',
          onPressed: busy ? null : onDelete,
          icon: const Icon(Icons.delete_outline),
          color: Theme.of(context).colorScheme.error,
        ),
        const SizedBox(width: 12),
      ],
      Expanded(
        child: FilledButton(
          onPressed: busy ? null : onSave,
          child: Text(saveLabel),
        ),
      ),
    ],
  );
}
