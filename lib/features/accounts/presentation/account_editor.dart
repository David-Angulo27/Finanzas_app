import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/money/money_input_formatter.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/accounts/payment_key.dart';
import '../../../domain/errors.dart';
import '../../../domain/institutions/account_look.dart';
import '../../../shared/widgets/currency_picker.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../institutions/look_controller.dart';
import '../../institutions/presentation/look_section.dart';
import '../../reconciliation/presentation/reconcile_sheet.dart';

Future<void> showAccountEditor(
  BuildContext context, {
  AccountBalance? existing,
}) => showSoftSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => AccountEditor(existing: existing),
);

class AccountEditor extends ConsumerStatefulWidget {
  const AccountEditor({this.existing, super.key});

  final AccountBalance? existing;

  @override
  ConsumerState<AccountEditor> createState() => _AccountEditorState();
}

class _AccountEditorState extends ConsumerState<AccountEditor> {
  late final Account? _account = widget.existing?.account;
  late final _name = TextEditingController(text: _account?.name);
  late final _look = LookController(
    _name,
    LookDraft.from(
      _account?.look ?? const AccountLook(),
      institutionName: _account?.institution,
    ),
    country: ref.read(homeCountryProvider),
  );
  late final _opening = TextEditingController(
    text: _account == null || _account.openingBalance.isZero
        ? ''
        : MoneyFormatter.format(_account.openingBalance, withSymbol: false),
  );
  late final _digits = TextEditingController(text: _account?.lastDigits);
  late PaymentKeyType _keyType =
      _account?.paymentKey?.type ?? PaymentKeyType.phone;
  late final _key = TextEditingController(text: _account?.paymentKey?.value);
  late AccountKind _kind = _account?.kind ?? AccountKind.bank;
  late String _currencyCode =
      _account?.currencyCode ??
      ref.read(profileProvider).value?.mainCurrencyCode ??
      Currencies.cop.code;
  late LocalDate _openingDate = _account?.openingDate ?? ref.today;
  String? _error;
  bool _saving = false;

  bool get _isEditing => _account != null;

  @override
  void dispose() {
    _look.dispose();
    _name.dispose();
    _opening.dispose();
    _digits.dispose();
    _key.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final currency = Currencies.byCode(_currencyCode);
    final opening = _opening.text.trim().isEmpty
        ? Money.zero(_currencyCode)
        : MoneyFormatter.tryParse(_opening.text, currency);
    if (opening == null) {
      setState(() => _error = 'El saldo inicial no es un importe válido.');
      return;
    }
    // La llave Bre-B, solo en bancos y billeteras en pesos (D96).
    final PaymentKey? paymentKey;
    try {
      paymentKey =
          PaymentKey.allowedFor(_kind, _currencyCode) &&
              _key.text.trim().isNotEmpty
          ? PaymentKey.parse(_keyType, _key.text)
          : null;
    } on DomainException catch (e) {
      setState(() => _error = e.message);
      return;
    }
    _look.flush();
    final isCash = _kind == AccountKind.cash;
    final input = AccountInput(
      name: _name.text,
      kind: _kind,
      currencyCode: _currencyCode,
      openingBalance: opening,
      openingDate: _openingDate,
      institution: _look.value.institutionName(isCash: isCash),
      lastDigits: isCash ? null : _digits.text,
      paymentKey: paymentKey,
      look: _look.value.toLook(_name.text, isCash: isCash),
    );
    await _run(() async {
      final repo = ref.read(accountRepositoryProvider);
      if (_isEditing) {
        await repo.update(_account!.id, input);
      } else {
        await repo.create(input);
      }
    });
  }

  Future<void> _toggleArchive() async {
    final account = _account!;
    if (!account.isArchived) {
      final balance = widget.existing!.balance;
      final ok = await confirmAction(
        context,
        title: '¿Archivar "${account.name}"?',
        message: [
          'Se conserva todo su historial, pero no aparecerá para registrar '
              'movimientos nuevos.',
          if (!balance.isZero)
            '\nAtención: tiene un saldo de ${MoneyFormatter.format(balance)} '
                'que seguirá contando en tu dinero disponible. Si ese dinero ya '
                'no está ahí, transfiérelo o registra el gasto antes.',
        ].join('\n'),
        confirmLabel: 'Archivar',
      );
      if (!ok) return;
    }
    await _run(
      () => ref
          .read(accountRepositoryProvider)
          .setArchived(account.id, archived: !account.isArchived),
    );
  }

  Future<void> _delete() async {
    final ok = await confirmAction(
      context,
      title: '¿Eliminar "${_account!.name}"?',
      message:
          'Solo se puede eliminar una cuenta sin movimientos. '
          'Esta acción no se puede deshacer.',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (!ok) return;
    await _run(
      () => ref.read(accountRepositoryProvider).deleteIfUnused(_account.id),
    );
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  Future<void> _pickDate() async {
    final picked = await showSoftDatePicker(
      context: context,
      initialDate: _openingDate.toDateTime(),
      firstDate: DateTime(2000),
      lastDate: ref.today.toDateTime(),
      helpText: 'Fecha del saldo inicial',
    );
    if (picked != null) {
      setState(() => _openingDate = LocalDate.fromDateTime(picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currency = Currencies.byCode(_currencyCode);
    // Al editar se muestra también el tipo actual aunque no sea creable aquí.
    final kinds = {...AccountKind.userCreatable, ?_account?.kind}.toList();

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              _isEditing ? 'Editar cuenta' : 'Nueva cuenta',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              autofocus: !_isEditing,
              maxLength: 60,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nombre',
                hintText: 'Bancolombia, Nequi…',
                helperText: 'Nunca se guarda el número de la cuenta.',
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<AccountKind>(
              borderRadius: BorderRadius.circular(AppRadii.field),
              isExpanded: true,
              initialValue: _kind,
              decoration: const InputDecoration(labelText: 'Tipo'),
              items: [
                for (final k in kinds)
                  DropdownMenuItem(
                    value: k,
                    child: Text(k.label, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (k) {
                if (k != null) setState(() => _kind = k);
              },
            ),
            const SizedBox(height: 12),
            LookSection(controller: _look, kind: _kind),
            const SizedBox(height: 4),
            if (_kind != AccountKind.cash) ...[
              LastDigitsField(_digits, key: const Key('account-digits')),
              const SizedBox(height: 8),
            ],
            CurrencyPickerField(
              key: const Key('currency-field'),
              value: _currencyCode,
              onChanged: (c) => setState(() => _currencyCode = c),
            ),
            const SizedBox(height: 12),
            if (PaymentKey.allowedFor(_kind, _currencyCode)) ...[
              PaymentKeyFields(
                type: _keyType,
                controller: _key,
                onType: (t) => setState(() => _keyType = t),
              ),
              const SizedBox(height: 12),
            ],
            TextField(
              controller: _opening,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
                signed: true,
              ),
              inputFormatters: [
                MoneyInputFormatter.forCurrency(
                  currency,
                  allowNegative: _isEditing,
                ),
              ],
              decoration: InputDecoration(
                labelText: 'Saldo inicial',
                prefixText: '${currency.symbol} ',
                hintText: '0',
                helperText:
                    'Lo que tenía la cuenta al empezar a usar la app. El saldo '
                    'actual se calcula con los movimientos.',
                helperMaxLines: 2,
              ),
            ),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: ActionChip(
                avatar: const Icon(Icons.calendar_today_outlined, size: 18),
                label: Text(
                  'Saldo al ${DateLabels.short(_openingDate, today: ref.today)}',
                ),
                onPressed: () => unawaited(_pickDate()),
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving ? null : () => unawaited(_save()),
              child: Text(_isEditing ? 'Guardar cambios' : 'Crear cuenta'),
            ),
            if (_isEditing && !_account!.isArchived) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('reconcile'),
                onPressed: _saving
                    ? null
                    : () => unawaited(showReconcileSheet(context, _account)),
                icon: const Icon(Icons.fact_check_outlined),
                label: const Text('Conciliar con el saldo real'),
              ),
            ],
            if (_isEditing) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _saving ? null : () => unawaited(_toggleArchive()),
                icon: Icon(
                  _account!.isArchived
                      ? Icons.unarchive_outlined
                      : Icons.archive_outlined,
                ),
                label: Text(_account.isArchived ? 'Reactivar' : 'Archivar'),
              ),
              TextButton.icon(
                onPressed: _saving ? null : () => unawaited(_delete()),
                icon: const Icon(Icons.delete_outline),
                label: const Text('Eliminar'),
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Llave Bre-B opcional (D96): el tipo y la llave. Solo para recibir dinero.
class PaymentKeyFields extends StatelessWidget {
  const PaymentKeyFields({
    required this.type,
    required this.controller,
    required this.onType,
    super.key,
  });

  final PaymentKeyType type;
  final TextEditingController controller;
  final ValueChanged<PaymentKeyType> onType;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Plegada: es opcional y no alarga el formulario. Abierta si ya tiene.
    return ExpansionTile(
      key: const Key('account-key-section'),
      initiallyExpanded: controller.text.isNotEmpty,
      tilePadding: EdgeInsets.zero,
      childrenPadding: const EdgeInsets.only(bottom: 4),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      shape: const Border(),
      collapsedShape: const Border(),
      leading: const Icon(Icons.call_received),
      title: const Text('Llave Bre-B (opcional)'),
      subtitle: const Text('Para que te envíen dinero a esta cuenta'),
      children: [
        Text(
          'No es una clave: nunca escribas contraseñas ni códigos. Se queda '
          'en tu teléfono.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<PaymentKeyType>(
          key: const Key('account-key-type'),
          initialValue: type,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Tipo de llave'),
          items: [
            for (final t in PaymentKeyType.values)
              DropdownMenuItem(
                value: t,
                child: Text(t.label, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (t) {
            if (t != null) onType(t);
          },
        ),
        const SizedBox(height: 8),
        TextField(
          key: const Key('account-key'),
          controller: controller,
          maxLength: 100,
          autocorrect: false,
          enableSuggestions: false,
          keyboardType: switch (type) {
            PaymentKeyType.phone ||
            PaymentKeyType.document => TextInputType.number,
            PaymentKeyType.email => TextInputType.emailAddress,
            PaymentKeyType.alias => TextInputType.text,
          },
          decoration: InputDecoration(
            labelText: 'Llave',
            hintText: switch (type) {
              PaymentKeyType.phone => '300 123 4567',
              PaymentKeyType.document => 'Solo números',
              PaymentKeyType.email => 'tu@correo.com',
              PaymentKeyType.alias => '@tunombre',
            },
            counterText: '',
          ),
        ),
      ],
    );
  }
}
