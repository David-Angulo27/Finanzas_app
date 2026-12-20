import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/money/money_input_formatter.dart';
import '../../../core/year_month.dart';
import '../../../domain/budgets/budget.dart';
import '../../../domain/categories/category.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../permissions/permission_flow.dart';

/// Presupuestos mensuales: límite, gastado (derivado) y lo que queda.
class BudgetsPage extends ConsumerStatefulWidget {
  const BudgetsPage({super.key});

  @override
  ConsumerState<BudgetsPage> createState() => _BudgetsPageState();
}

class _BudgetsPageState extends ConsumerState<BudgetsPage> {
  late YearMonth _month = YearMonth.of(ref.today);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final statuses = ref.watch(budgetStatusesProvider(_month));
    final today = ref.today;
    final isCurrent = _month == YearMonth.of(today);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Presupuestos')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => unawaited(showBudgetEditor(context)),
        icon: const Icon(Icons.add),
        label: const Text('Nuevo presupuesto'),
      ),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 0, 16, 96)),
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Mes anterior',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => setState(() => _month = _month.previous),
              ),
              Expanded(
                child: Text(
                  DateLabels.monthYear(_month),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
              ),
              IconButton(
                tooltip: 'Mes siguiente',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => setState(() => _month = _month.next),
              ),
            ],
          ),
          if (statuses.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                'Aún no tienes presupuestos. Crea uno para una categoría de '
                'gasto (por ejemplo, Alimentación) y verás cuánto te queda '
                'cada mes.',
              ),
            )
          else
            for (final s in statuses)
              BudgetCard(
                status: s,
                today: isCurrent ? today : null,
                onTap: () =>
                    unawaited(showBudgetEditor(context, existing: s.budget)),
              ),
        ],
      ),
    );
  }
}

/// Tarjeta de un presupuesto con su barra de avance.
class BudgetCard extends StatelessWidget {
  const BudgetCard({
    required this.status,
    this.today,
    this.onTap,
    this.dense = false,
    this.bar,
    super.key,
  });

  final BudgetStatus status;

  /// Barra de avance propia (Informes usa la de sus gráficos).
  final Widget? bar;

  /// Si se indica (mes actual), muestra el gasto diario sugerido.
  final LocalDate? today;
  final VoidCallback? onTap;
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final s = status;
    final color = switch (s.level) {
      BudgetLevel.ok => theme.colorScheme.primary,
      BudgetLevel.warning => colors.debt,
      BudgetLevel.exceeded => theme.colorScheme.error,
    };
    final detail = switch (s.level) {
      BudgetLevel.exceeded =>
        'Te pasaste por ${MoneyFormatter.format(-s.remaining)}',
      _ when today != null && s.dailyAllowance(today!).isPositive =>
        'Quedan ${MoneyFormatter.format(s.remaining)} · '
            '${MoneyFormatter.format(s.dailyAllowance(today!))} por día',
      _ => 'Quedan ${MoneyFormatter.format(s.remaining)}',
    };

    // Gastado / límite (en dos líneas si ni siquiera solo cabe).
    final amounts = Wrap(
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        MoneyText(s.spent, style: theme.textTheme.titleSmall),
        Text(
          ' / ${MoneyFormatter.format(s.limit)}',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
    final content = Padding(
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: dense ? 8 : 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Nombre a la izquierda e importes a la derecha; si no caben en
          // una línea (letra grande), los importes bajan a la siguiente.
          SizedBox(
            width: double.infinity,
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      s.category.emoji,
                      style: const TextStyle(fontSize: 20),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        s.category.name,
                        style: theme.textTheme.titleSmall,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                amounts,
              ],
            ),
          ),
          const SizedBox(height: 8),
          Semantics(
            label: '${s.percentUsed} por ciento usado',
            child:
                bar ??
                LinearProgressIndicator(
                  value: (s.percentUsed / 100).clamp(0.0, 1.0),
                  minHeight: 8,
                  color: color,
                  borderRadius: BorderRadius.circular(4),
                ),
          ),
          const SizedBox(height: 6),
          Text(
            '${s.percentUsed} % · $detail',
            style: theme.textTheme.bodySmall?.copyWith(
              color: s.level == BudgetLevel.ok ? null : color,
            ),
          ),
        ],
      ),
    );
    return dense
        ? InkWell(onTap: onTap, child: content)
        : Card(
            clipBehavior: Clip.antiAlias,
            child: InkWell(onTap: onTap, child: content),
          );
  }
}

Future<void> showBudgetEditor(BuildContext context, {Budget? existing}) async {
  final saved = await showSoftSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _BudgetEditor(existing: existing),
  );
  // Para avisarle si llega al límite (D72).
  if (saved == true && existing == null && context.mounted) {
    await offerNotifications(context);
  }
}

class _BudgetEditor extends ConsumerStatefulWidget {
  const _BudgetEditor({this.existing});

  final Budget? existing;

  @override
  ConsumerState<_BudgetEditor> createState() => _BudgetEditorState();
}

class _BudgetEditorState extends ConsumerState<_BudgetEditor> {
  late final Budget? _budget = widget.existing;
  late String? _categoryId = _budget?.categoryId;
  late String _currencyCode =
      _budget?.limit.currencyCode ??
      ref.read(profileProvider).value?.mainCurrencyCode ??
      Currencies.cop.code;
  late final _limit = TextEditingController(
    text: _budget == null
        ? ''
        : MoneyFormatter.format(_budget.limit, withSymbol: false),
  );
  late int _alert = _budget?.alertPercent ?? 80;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _limit.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop(true);
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = errorMessage(e);
        });
      }
    }
  }

  Future<void> _save() async {
    final limit = MoneyFormatter.tryParse(
      _limit.text,
      Currencies.byCode(_currencyCode),
    );
    if (limit == null || !limit.isPositive) {
      setState(() => _error = 'Escribe el límite mensual.');
      return;
    }
    if (_categoryId == null) {
      setState(() => _error = 'Selecciona una categoría.');
      return;
    }
    final input = BudgetInput(
      categoryId: _categoryId!,
      limit: limit,
      alertPercent: _alert,
    );
    final repo = ref.read(budgetRepositoryProvider);
    await _run(
      () =>
          _budget == null ? repo.create(input) : repo.update(_budget.id, input),
    );
  }

  Future<void> _delete() async {
    final ok = await confirmAction(
      context,
      title: '¿Eliminar este presupuesto?',
      message: 'Tus movimientos no cambian; solo se quita el límite.',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (ok) {
      await _run(() => ref.read(budgetRepositoryProvider).delete(_budget!.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currency = Currencies.byCode(_currencyCode);
    final categories = [
      for (final c in ref.watch(categoriesProvider).value ?? const <Category>[])
        if (c.kind == CategoryKind.expense &&
            (!c.isArchived || c.id == _categoryId))
          c,
    ];

    return SheetForm(
      error: _error,
      footer: Row(
        children: [
          if (_budget != null) ...[
            IconButton.outlined(
              tooltip: 'Eliminar presupuesto',
              onPressed: _saving ? null : () => unawaited(_delete()),
              icon: const Icon(Icons.delete_outline),
              color: theme.colorScheme.error,
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: FilledButton(
              onPressed: _saving ? null : () => unawaited(_save()),
              child: Text(
                _budget == null ? 'Crear presupuesto' : 'Guardar cambios',
              ),
            ),
          ),
        ],
      ),
      children: [
        Text(
          _budget == null ? 'Nuevo presupuesto mensual' : 'Editar presupuesto',
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          borderRadius: BorderRadius.circular(AppRadii.field),
          isExpanded: true,
          initialValue: categories.any((c) => c.id == _categoryId)
              ? _categoryId
              : null,
          decoration: const InputDecoration(labelText: 'Categoría'),
          items: [
            for (final c in categories)
              DropdownMenuItem(
                value: c.id,
                child: Text(
                  '${c.emoji} ${c.name}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (id) => setState(() => _categoryId = id),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('budget-limit'),
                controller: _limit,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                inputFormatters: [MoneyInputFormatter.forCurrency(currency)],
                decoration: InputDecoration(
                  labelText: 'Límite por mes',
                  prefixText: '${currency.symbol} ',
                  hintText: '0',
                ),
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 104,
              child: DropdownButtonFormField<String>(
                borderRadius: BorderRadius.circular(AppRadii.field),
                isExpanded: true,
                initialValue: _currencyCode,
                decoration: const InputDecoration(labelText: 'Moneda'),
                items: [
                  for (final c in Currencies.all)
                    DropdownMenuItem(value: c.code, child: Text(c.code)),
                ],
                onChanged: (c) {
                  if (c != null) setState(() => _currencyCode = c);
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Avisarme al llegar al $_alert %',
          style: theme.textTheme.labelLarge,
        ),
        Slider(
          value: _alert.toDouble(),
          min: 50,
          max: 100,
          divisions: 10,
          label: '$_alert %',
          onChanged: (v) => setState(() => _alert = v.round()),
        ),
        Text(
          'Cuentan los gastos y cargos de tarjeta de la categoría en el mes. '
          'Una compra a cuotas cuenta completa en el mes en que la hiciste.',
          style: theme.textTheme.bodySmall,
        ),
      ],
    );
  }
}
