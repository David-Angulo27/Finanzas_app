import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../domain/categories/category.dart';
import '../../../shared/widgets/dialogs.dart';

class CategoriesPage extends ConsumerStatefulWidget {
  const CategoriesPage({super.key});

  @override
  ConsumerState<CategoriesPage> createState() => _CategoriesPageState();
}

class _CategoriesPageState extends ConsumerState<CategoriesPage> {
  CategoryKind _kind = CategoryKind.expense;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(categoriesProvider).value ?? const [];
    final list = all.where((c) => c.kind == _kind).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Categorías')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => unawaited(_edit(context, kind: _kind)),
        icon: const Icon(Icons.add),
        label: const Text('Nueva'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: SegmentedButton<CategoryKind>(
              segments: const [
                ButtonSegment(
                  value: CategoryKind.expense,
                  label: Text('Gastos'),
                ),
                ButtonSegment(
                  value: CategoryKind.income,
                  label: Text('Ingresos'),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.only(bottom: 96),
              children: [
                for (final c in list)
                  ListTile(
                    leading: Text(
                      c.emoji,
                      style: const TextStyle(fontSize: 24),
                    ),
                    title: Text(c.name),
                    subtitle: c.isArchived ? const Text('Desactivada') : null,
                    enabled: true,
                    onTap: () => unawaited(_edit(context, existing: c)),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _edit(
    BuildContext context, {
    Category? existing,
    CategoryKind? kind,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _CategoryEditor(
      existing: existing,
      kind: existing?.kind ?? kind ?? CategoryKind.expense,
    ),
  );
}

class _CategoryEditor extends ConsumerStatefulWidget {
  const _CategoryEditor({required this.kind, this.existing});

  final Category? existing;
  final CategoryKind kind;

  @override
  ConsumerState<_CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends ConsumerState<_CategoryEditor> {
  static const _suggestions = [
    '🍽️',
    '☕',
    '🛒',
    '🚌',
    '🚗',
    '⛽',
    '🏠',
    '💡',
    '📱',
    '🩺',
    '💊',
    '📚',
    '🎬',
    '🎮',
    '🎵',
    '✈️',
    '👕',
    '🛍️',
    '🎁',
    '🐶',
    '🐷',
    '💼',
    '💰',
    '🏷️',
    '🤝',
    '🏢',
    '💳',
    '🧾',
    '🔧',
    '📦',
  ];

  late final _name = TextEditingController(text: widget.existing?.name);
  late String _emoji = widget.existing?.emoji ?? '📦';
  late CategoryKind _kind = widget.kind;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final existing = widget.existing;
    final repo = ref.read(categoryRepositoryProvider);
    final input = CategoryInput(name: _name.text, kind: _kind, emoji: _emoji);

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Text(_emoji, style: const TextStyle(fontSize: 40)),
                const SizedBox(width: 16),
                Expanded(
                  child: TextField(
                    controller: _name,
                    autofocus: existing == null,
                    maxLength: 40,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Nombre'),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            SegmentedButton<CategoryKind>(
              segments: const [
                ButtonSegment(
                  value: CategoryKind.expense,
                  label: Text('Gasto'),
                ),
                ButtonSegment(
                  value: CategoryKind.income,
                  label: Text('Ingreso'),
                ),
              ],
              selected: {_kind},
              onSelectionChanged: (s) => setState(() => _kind = s.first),
            ),
            const SizedBox(height: 16),
            Text('Ícono', style: theme.textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final e in _suggestions)
                  ChoiceChip(
                    label: Text(e, style: const TextStyle(fontSize: 20)),
                    selected: e == _emoji,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _emoji = e),
                  ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _saving
                  ? null
                  : () => unawaited(
                      _run(
                        () => existing == null
                            ? repo.create(input)
                            : repo.update(existing.id, input),
                      ),
                    ),
              child: Text(existing == null ? 'Crear' : 'Guardar cambios'),
            ),
            if (existing != null) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _saving
                    ? null
                    : () => unawaited(
                        _run(
                          () => repo.setArchived(
                            existing.id,
                            archived: !existing.isArchived,
                          ),
                        ),
                      ),
                child: Text(existing.isArchived ? 'Reactivar' : 'Desactivar'),
              ),
              TextButton(
                onPressed: _saving
                    ? null
                    : () async {
                        final ok = await confirmAction(
                          context,
                          title: '¿Eliminar "${existing.name}"?',
                          message:
                              'Solo se puede eliminar si ningún movimiento '
                              'la usa. Si tiene historial, desactívala.',
                          confirmLabel: 'Eliminar',
                          destructive: true,
                        );
                        if (ok) {
                          await _run(() => repo.deleteIfUnused(existing.id));
                        }
                      },
                style: TextButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                child: const Text('Eliminar'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
