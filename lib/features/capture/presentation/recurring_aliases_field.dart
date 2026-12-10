import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../shared/widgets/dialogs.dart';
import '../capture_providers.dart';

/// Otros nombres con los que llega el cobro de un recurrente: Netflix puede
/// llegar como "NFLX".
class RecurringAliasesField extends ConsumerWidget {
  const RecurringAliasesField({required this.ruleId, super.key});

  final String ruleId;

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } on Object catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final repo = ref.read(captureSettingsRepositoryProvider);
    final aliases =
        ref.watch(recurringAliasesProvider).value?[ruleId] ?? const <String>{};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('También llega como', style: theme.textTheme.labelLarge),
        const SizedBox(height: 4),
        Text(
          'Nombres con los que tu banco cobra esto, para reconocerlo.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final alias in aliases)
              InputChip(
                label: Text(alias),
                deleteButtonTooltipMessage: 'Quitar',
                onDeleted: () => unawaited(
                  _run(context, () => repo.deleteRecurringAlias(ruleId, alias)),
                ),
              ),
            ActionChip(
              key: const Key('add-alias'),
              avatar: const Icon(Icons.add, size: 18),
              label: const Text('Agregar nombre'),
              onPressed: () => unawaited(
                _run(context, () async {
                  final alias = await showSoftDialog<String>(
                    context: context,
                    builder: (_) => const _AliasDialog(),
                  );
                  if (alias != null) {
                    await repo.saveRecurringAlias(ruleId, alias);
                  }
                }),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

class _AliasDialog extends StatefulWidget {
  const _AliasDialog();

  @override
  State<_AliasDialog> createState() => _AliasDialogState();
}

class _AliasDialogState extends State<_AliasDialog> {
  final _name = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Agregar nombre'),
    content: TextField(
      controller: _name,
      autofocus: true,
      maxLength: 60,
      decoration: const InputDecoration(
        labelText: 'Como sale en el mensaje',
        hintText: 'NFLX',
        counterText: '',
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_name.text),
        child: const Text('Agregar'),
      ),
    ],
  );
}
