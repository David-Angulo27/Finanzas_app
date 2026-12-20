import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/reconciliation/reconciliation.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../attachments/presentation/attachments_section.dart';

/// Conciliar [account]: comparar su saldo en la app con el real. Si no
/// cuadra, la diferencia se registra como un ajuste con motivo; el saldo
/// nunca se cambia a mano.
Future<void> showReconcileSheet(BuildContext context, Account account) async {
  final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
  final result = await showSoftSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _ReconcileSheet(account),
  );
  if (result != null) messenger.showSnackBar(SnackBar(content: Text(result)));
}

/// Texto breve de la última conciliación de una cuenta, o `null`.
String? lastReconciliationLabel(
  Iterable<Reconciliation> all,
  String accountId,
  LocalDate today,
) {
  final last = all.where((r) => r.accountId == accountId).firstOrNull;
  if (last == null) return null;
  final when = DateLabels.short(last.date, today: today);
  if (last.adjustmentDeleted) return 'Ajuste del $when eliminado';
  return 'Conciliada: $when';
}

class _ReconcileSheet extends ConsumerStatefulWidget {
  const _ReconcileSheet(this.account);

  final Account account;

  @override
  ConsumerState<_ReconcileSheet> createState() => _ReconcileSheetState();
}

class _ReconcileSheetState extends ConsumerState<_ReconcileSheet> {
  final _real = TextEditingController();
  final _reason = TextEditingController();
  final _files = AttachmentDrafts();
  late LocalDate _date = ref.today;
  Money? _appBalance;
  String? _error;
  bool _saving = false;

  Account get _account => widget.account;
  bool get _isDebt => _account.kind.isBankDebt;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _real.dispose();
    _reason.dispose();
    _files.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final balance = await ref
        .read(reconciliationRepositoryProvider)
        .balanceAt(_account.id, _date);
    if (mounted) setState(() => _appBalance = balance);
  }

  /// Lo que el usuario escribió, con el signo de la cuenta.
  Money? get _realBalance {
    final typed = MoneyFormatter.tryParse(
      _real.text,
      Money.zero(_account.currencyCode).currency,
    );
    return typed == null
        ? null
        : ReconciliationRules.balanceFromStatement(_account, typed);
  }

  Future<void> _save() async {
    final real = _realBalance;
    if (real == null) {
      setState(
        () => _error = _isDebt
            ? 'Escribe la deuda que muestra el extracto.'
            : 'Escribe el saldo real.',
      );
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final repo = ref.read(reconciliationRepositoryProvider);
      final r = await _files.recordWith(
        ref,
        () => repo.reconcile(
          ReconciliationInput(
            accountId: _account.id,
            date: _date,
            realBalance: real,
            reason: _reason.text,
          ),
        ),
        // Si cuadra no hay ajuste, ni dónde guardarlos.
        (r) => r.adjustmentId,
      );
      if (!mounted) return;
      Navigator.of(context).pop(
        r.matched
            ? '"${_account.name}" cuadra con el saldo real'
            : 'Ajuste registrado: ${MoneyFormatter.format(r.difference)}',
      );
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
    // Si cambia un movimiento mientras el panel está abierto, se recalcula.
    ref.listen(transactionsProvider, (_, _) => unawaited(_load()));
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final today = ref.today;
    final app = _appBalance;
    final real = _realBalance;
    final difference = app == null || real == null ? null : real - app;
    final shownApp = app == null
        ? null
        : ReconciliationRules.statementFromBalance(_account, app);
    final last = lastReconciliationLabel(
      ref.watch(reconciliationsProvider).value ?? const [],
      _account.id,
      today,
    );

    return SheetForm(
      error: _error,
      footer: SheetActions(
        saveLabel: switch (difference) {
          null => 'Conciliar',
          final d when d.isZero => 'Confirmar que cuadra',
          final d => 'Registrar ajuste de ${MoneyFormatter.format(d)}',
        },
        onSave: () => unawaited(_save()),
        busy: _saving,
      ),
      children: [
        Text('Conciliar ${_account.name}', style: theme.textTheme.titleLarge),
        if (last != null) Text(last, style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        DateChip(
          date: _date,
          today: today,
          lastDate: today,
          onChanged: (d) {
            setState(() => _date = d);
            unawaited(_load());
          },
        ),
        const SizedBox(height: 8),
        ListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(
            _isDebt
                ? 'Deuda en la app al ${DateLabels.short(_date, today: today)}'
                : 'Saldo en la app al ${DateLabels.short(_date, today: today)}',
          ),
          trailing: Text(
            shownApp == null ? '…' : MoneyFormatter.format(shownApp),
            key: const Key('app-balance'),
            style: theme.textTheme.titleMedium,
          ),
        ),
        MoneyField(
          key: const Key('real-balance'),
          controller: _real,
          currency: Money.zero(_account.currencyCode).currency,
          label: _isDebt ? 'Deuda según el extracto' : 'Saldo real (banco)',
          autofocus: true,
          onChanged: (_) => setState(() {}),
        ),
        if (difference != null) ...[
          const SizedBox(height: 12),
          if (difference.isZero)
            Row(
              children: [
                Icon(Icons.check_circle_outline, color: colors.income),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Cuadra: no hace falta ningún ajuste.'),
                ),
              ],
            )
          else ...[
            Text(
              'Diferencia: ${MoneyFormatter.format(difference)} '
              '(${difference.isNegative ? 'la app tiene más que la realidad' : 'la app tiene menos que la realidad'})',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Text(
              'Si sabes qué falta (un gasto, una comisión, un ingreso), mejor '
              'regístralo como movimiento. El ajuste es para lo que no se '
              'puede explicar: no cuenta como ingreso ni gasto.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('adjustment-reason'),
              controller: _reason,
              maxLength: 200,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Motivo de la diferencia',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            AttachmentsSection(drafts: _files),
          ],
        ],
      ],
    );
  }
}
