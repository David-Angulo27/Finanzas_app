import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/capture/merchant_catalog.dart';
import '../../../domain/categories/category.dart';
import '../../../domain/invoices/invoice_repository.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../capture_providers.dart';
import 'capture_widgets.dart';

/// Captura automática → Comercios que recuerda: lo que el usuario pidió
/// recordar al confirmar un movimiento.
class MerchantRulesPage extends ConsumerWidget {
  const MerchantRulesPage({super.key});

  Future<void> _edit(
    BuildContext context,
    WidgetRef ref,
    MerchantRule rule,
  ) async {
    final repo = ref.read(captureSettingsRepositoryProvider);
    final changed = await showSoftSheet<MerchantRule>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _MerchantRuleSheet(rule),
    );
    if (changed == null) return;
    try {
      await repo.saveMerchantRule(changed);
    } on Object catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _delete(
    BuildContext context,
    WidgetRef ref,
    MerchantRule rule,
  ) async {
    final repo = ref.read(captureSettingsRepositoryProvider);
    final ok = await confirmAction(
      context,
      title: '¿Olvidar ${rule.name}?',
      message:
          'La próxima vez llegará sin esta categoría ni cuenta. Lo que ya '
          'registraste no cambia.',
      confirmLabel: 'Olvidar',
      destructive: true,
    );
    if (!ok) return;
    try {
      await repo.deleteMerchantRule(rule.merchantKey);
    } on Object catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules =
        ref.watch(merchantRulesProvider).value ?? const <MerchantRule>[];
    final categories = {
      for (final c in ref.watch(categoriesProvider).value ?? const <Category>[])
        c.id: '${c.emoji} ${c.name}',
    };
    final accounts = {
      for (final b
          in ref.watch(accountBalancesProvider).value ??
              const <AccountBalance>[])
        b.account.id: b.account.name,
    };
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Comercios que recuerda')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(0, 8, 0, 32)),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              rules.isEmpty
                  ? 'Todavía ninguno. Cuando corrijas la categoría de un '
                        'movimiento detectado, te ofreceremos recordarla para '
                        'la próxima.'
                  : 'Sus movimientos llegan con esta categoría y cuenta.',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ),
          for (final r in rules)
            ListTile(
              leading: Icon(
                InvoiceRules.isNitKey(r.merchantKey)
                    ? Icons.receipt_long_outlined
                    : Icons.storefront_outlined,
              ),
              title: Text(r.name),
              subtitle: EmojiText(
                [
                  if (InvoiceRules.nitOf(r.merchantKey) case final nit?)
                    'NIT $nit',
                  categories[r.categoryId] ?? 'Sin categoría',
                  ?accounts[r.accountId],
                ].join(' · '),
              ),
              trailing: IconButton(
                tooltip: 'Olvidar',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => unawaited(_delete(context, ref, r)),
              ),
              onTap: () => unawaited(_edit(context, ref, r)),
            ),
        ],
      ),
    );
  }
}

class _MerchantRuleSheet extends ConsumerStatefulWidget {
  const _MerchantRuleSheet(this.rule);

  final MerchantRule rule;

  @override
  ConsumerState<_MerchantRuleSheet> createState() => _MerchantRuleSheetState();
}

class _MerchantRuleSheetState extends ConsumerState<_MerchantRuleSheet> {
  late String? _categoryId = widget.rule.categoryId;
  late String? _accountId = widget.rule.accountId;

  @override
  Widget build(BuildContext context) {
    final rule = widget.rule;
    final all = ref.watch(categoriesProvider).value ?? const <Category>[];
    // Un gasto no pasa a ser ingreso: solo categorías del mismo tipo.
    final kind = all.where((c) => c.id == rule.categoryId).firstOrNull?.kind;
    final categories = [
      for (final c in all)
        if (c.id == _categoryId ||
            (!c.isArchived && (kind == null || c.kind == kind)))
          c,
    ];
    final accounts = [
      for (final b
          in ref.watch(accountBalancesProvider).value ??
              const <AccountBalance>[])
        if (b.account.id == _accountId ||
            (!b.account.isArchived && !b.account.kind.isInternal))
          b.account,
    ];
    return SheetForm(
      footer: CaptureButton(
        label: 'Guardar',
        onPressed: () => Navigator.of(context).pop(
          MerchantRule(
            merchantKey: rule.merchantKey,
            name: rule.name,
            categoryId: _categoryId,
            accountId: _accountId,
          ),
        ),
      ),
      children: [
        Text(rule.name, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 16),
        DropdownButtonFormField<String>(
          key: const Key('merchant-category'),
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
                child: EmojiText(
                  '${c.emoji} ${c.name}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
          onChanged: (id) => setState(() => _categoryId = id),
        ),
        const SizedBox(height: 16),
        DropdownButtonFormField<String?>(
          borderRadius: BorderRadius.circular(AppRadii.field),
          isExpanded: true,
          initialValue: accounts.any((a) => a.id == _accountId)
              ? _accountId
              : null,
          decoration: const InputDecoration(
            labelText: 'Cuenta',
            helperText: 'Solo se usa si el mensaje no trae los 4 dígitos.',
            helperMaxLines: 2,
          ),
          items: [
            const DropdownMenuItem(child: Text('La que diga el mensaje')),
            for (final a in accounts)
              DropdownMenuItem(
                value: a.id,
                child: Text(a.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (id) => setState(() => _accountId = id),
        ),
        const SizedBox(height: 8),
      ],
    );
  }
}
