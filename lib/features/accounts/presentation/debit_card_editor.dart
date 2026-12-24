import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/accounts/debit_card.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/sheet_form.dart';

/// Crea o edita una tarjeta débito. [accountId] preselecciona la cuenta.
Future<void> showDebitCardEditor(
  BuildContext context, {
  DebitCard? existing,
  String? accountId,
}) => showSoftSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => DebitCardEditor(existing: existing, accountId: accountId),
);

class DebitCardEditor extends ConsumerStatefulWidget {
  const DebitCardEditor({this.existing, this.accountId, super.key});

  final DebitCard? existing;
  final String? accountId;

  @override
  ConsumerState<DebitCardEditor> createState() => _DebitCardEditorState();
}

class _DebitCardEditorState extends ConsumerState<DebitCardEditor> {
  late final DebitCard? _card = widget.existing;
  late final _name = TextEditingController(text: _card?.name);
  late final _digits = TextEditingController(text: _card?.lastDigits);
  late String? _accountId = _card?.accountId ?? widget.accountId;

  /// Con su bolsillo, como en Nequi (D104).
  late bool _separate = _card?.isSeparate ?? false;
  String? _error;
  bool _saving = false;

  bool get _isEditing => _card != null;

  @override
  void dispose() {
    _name.dispose();
    _digits.dispose();
    super.dispose();
  }

  List<Account> _eligibleAccounts() {
    final all = ref.watch(accountBalancesProvider).value ?? const [];
    return [
      for (final b in all)
        if (b.account.kind.supportsDebitCards &&
            (!b.account.isArchived || b.account.id == _accountId))
          b.account,
    ];
  }

  Future<void> _save() async {
    final accountId = _accountId;
    if (accountId == null) {
      setState(() => _error = 'Selecciona la cuenta de la tarjeta.');
      return;
    }
    var name = _name.text;
    if (name.trim().isEmpty) {
      // Nombre por defecto: "Débito Bancolombia".
      final account = _eligibleAccounts()
          .where((a) => a.id == accountId)
          .firstOrNull;
      name = 'Débito ${account?.name ?? ''}';
    }
    final input = DebitCardInput(
      accountId: accountId,
      name: name,
      lastDigits: _digits.text,
    );
    final repo = ref.read(debitCardRepositoryProvider);
    await _run(() async {
      final String id;
      if (_card case final card?) {
        await repo.update(card.id, input);
        id = card.id;
      } else {
        id = await repo.create(input);
      }
      if (_separate != (_card?.isSeparate ?? false)) {
        await repo.setSeparate(id, separate: _separate);
      }
    });
  }

  Future<void> _toggleArchive() => _run(
    () => ref
        .read(debitCardRepositoryProvider)
        .setArchived(_card!.id, archived: !_card.isArchived),
  );

  Future<void> _delete() async {
    final ok = await confirmAction(
      context,
      title: '¿Eliminar "${_card!.label}"?',
      message:
          'Solo se puede eliminar una tarjeta con la que nunca se registró un '
          'pago. Si ya la usaste, archívala: sus pagos conservan el dato.',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (!ok) return;
    await _run(
      () => ref.read(debitCardRepositoryProvider).deleteIfUnused(_card.id),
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
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accounts = _eligibleAccounts();

    return SheetForm(
      error: _error,
      footer: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          FilledButton(
            onPressed: _saving ? null : () => unawaited(_save()),
            child: Text(_isEditing ? 'Guardar cambios' : 'Agregar tarjeta'),
          ),
          if (_isEditing)
            Row(
              children: [
                Expanded(
                  child: TextButton.icon(
                    onPressed: _saving
                        ? null
                        : () => unawaited(_toggleArchive()),
                    icon: Icon(
                      _card!.isArchived
                          ? Icons.unarchive_outlined
                          : Icons.archive_outlined,
                    ),
                    label: Text(_card.isArchived ? 'Reactivar' : 'Archivar'),
                  ),
                ),
                Expanded(
                  child: TextButton.icon(
                    onPressed: _saving ? null : () => unawaited(_delete()),
                    icon: const Icon(Icons.delete_outline),
                    label: const Text('Eliminar'),
                    style: TextButton.styleFrom(
                      foregroundColor: theme.colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
      children: [
        Text(
          _isEditing ? 'Editar tarjeta débito' : 'Nueva tarjeta débito',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 4),
        Text(
          'Es un medio de pago de tu cuenta: lo que pagues con ella se '
          'descuenta del saldo de esa cuenta.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        if (accounts.isEmpty)
          const Text(
            'Primero crea una cuenta bancaria o billetera para vincular la '
            'tarjeta.',
          )
        else
          DropdownButtonFormField<String>(
            borderRadius: BorderRadius.circular(AppRadii.field),
            initialValue: accounts.any((a) => a.id == _accountId)
                ? _accountId
                : null,
            decoration: const InputDecoration(labelText: 'Cuenta vinculada'),
            items: [
              for (final a in accounts)
                DropdownMenuItem(
                  value: a.id,
                  child: Text(
                    '${a.name} · ${a.kind.label}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) => setState(() => _accountId = id),
          ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('debit-card-name'),
          controller: _name,
          textCapitalization: TextCapitalization.sentences,
          maxLength: DebitCardRules.maxNameLength,
          decoration: const InputDecoration(
            labelText: 'Nombre',
            hintText: 'Débito Bancolombia',
          ),
        ),
        TextField(
          key: const Key('debit-card-digits'),
          controller: _digits,
          keyboardType: TextInputType.number,
          maxLength: 4,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: 'Últimos 4 dígitos (opcional)',
            helperText:
                'Para distinguir tarjetas. Nunca escribas el número '
                'completo.',
          ),
        ),
        if (!(_card?.isArchived ?? false))
          SwitchListTile(
            key: const Key('debit-card-separate'),
            contentPadding: EdgeInsets.zero,
            value: _separate,
            onChanged: (v) => setState(() => _separate = v),
            title: const Text('Manejar aparte'),
            subtitle: Text(
              _separate || !(_card?.isSeparate ?? false)
                  ? 'Como un bolsillo: pasas dinero de la cuenta a la '
                        'tarjeta y sus pagos salen de ahí. El saldo total de '
                        'la cuenta no cambia.'
                  : 'Lo que tenga su bolsillo vuelve a lo disponible de la '
                        'cuenta.',
            ),
          ),
      ],
    );
  }
}
