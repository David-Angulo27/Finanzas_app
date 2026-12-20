import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../domain/categories/category.dart';
import '../../../shared/emojis/hoymoni_emoji.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/list_divider.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';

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
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: const Text('Categorías'),
        header: Padding(
          padding: const EdgeInsets.all(16),
          child: SegmentedButton<CategoryKind>(
            segments: const [
              ButtonSegment(value: CategoryKind.expense, label: Text('Gastos')),
              ButtonSegment(
                value: CategoryKind.income,
                label: Text('Ingresos'),
              ),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() => _kind = s.first),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => unawaited(_edit(context, kind: _kind)),
        icon: const Icon(Icons.add),
        label: const Text('Nueva'),
      ),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.only(bottom: 96)),
        children: withDividers([
          for (final c in list)
            ListTile(
              leading: EmojiAvatar(c.emoji),
              title: Text(c.name),
              subtitle: c.isArchived ? const Text('Desactivada') : null,
              enabled: true,
              onTap: () => unawaited(_edit(context, existing: c)),
            ),
        ], indent: RowDivider.avatarIndent),
      ),
    );
  }

  Future<void> _edit(
    BuildContext context, {
    Category? existing,
    CategoryKind? kind,
  }) => showCategoryEditor(
    context,
    existing: existing,
    kind: existing?.kind ?? kind ?? CategoryKind.expense,
  );
}

/// Crea (o edita) una categoría en un panel. Devuelve el id de la
/// categoría guardada, o `null` si se canceló. Con [lockKind] no se puede
/// cambiar entre gasto e ingreso (desde el registro de un movimiento, la
/// categoría nueva debe ser del tipo del movimiento).
Future<String?> showCategoryEditor(
  BuildContext context, {
  required CategoryKind kind,
  Category? existing,
  bool lockKind = false,
}) => showSoftSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) =>
      _CategoryEditor(existing: existing, kind: kind, lockKind: lockKind),
);

class _CategoryEditor extends ConsumerStatefulWidget {
  const _CategoryEditor({
    required this.kind,
    required this.lockKind,
    this.existing,
  });

  final Category? existing;
  final CategoryKind kind;
  final bool lockKind;

  @override
  ConsumerState<_CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends ConsumerState<_CategoryEditor> {
  late final _name = TextEditingController(text: widget.existing?.name);
  late String _emoji = widget.existing?.emoji ?? '📦';

  /// Emoji escrito con el teclado (si no es uno de los dibujos).
  late final _customEmoji = TextEditingController(
    text: HoymoniEmoji.of(_emoji) != null ? '' : _emoji,
  );
  final _iconsScroll = ScrollController();
  late CategoryKind _kind = widget.kind;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    _customEmoji.dispose();
    _iconsScroll.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final id = await action();
      if (mounted) Navigator.of(context).pop(id);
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
    final protected = existing?.isProtected ?? false;
    final repo = ref.read(categoryRepositoryProvider);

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
                EmojiIcon(_emoji, size: 48),
                const SizedBox(width: 16),
                Expanded(
                  child: TextField(
                    key: const Key('category-name'),
                    controller: _name,
                    autofocus: existing == null,
                    enabled: !protected,
                    maxLength: 40,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: 'Nombre',
                      helperText: protected
                          ? 'La usan los cobros automáticos de las '
                                'tarjetas: solo se puede cambiar el ícono.'
                          : null,
                      helperMaxLines: 3,
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
            if (!protected && !widget.lockKind)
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
            // Son muchos: se deslizan dentro de su espacio, para que el
            // botón de guardar no quede lejos.
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 248),
              child: Scrollbar(
                controller: _iconsScroll,
                thumbVisibility: true,
                child: SingleChildScrollView(
                  key: const Key('category-icons'),
                  controller: _iconsScroll,
                  padding: const EdgeInsets.only(right: 8),
                  child: Wrap(
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final e in HoymoniEmoji.forCategories)
                        ChoiceChip(
                          label: Semantics(
                            label: e.label,
                            child: EmojiIcon.drawing(e, size: 28),
                          ),
                          tooltip: e.label,
                          selected: e == HoymoniEmoji.of(_emoji),
                          showCheckmark: false,
                          onSelected: (_) => setState(() {
                            _emoji = e.emoji!;
                            _customEmoji.clear();
                          }),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              key: const Key('category-emoji'),
              controller: _customEmoji,
              maxLength: 16,
              decoration: const InputDecoration(
                labelText: 'U otro emoji',
                helperText: 'Escríbelo con el teclado de emojis.',
                counterText: '',
              ),
              onChanged: (text) => setState(() {
                if (text.trim().isNotEmpty) _emoji = text.trim();
              }),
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
                      _run(() async {
                        // Se lee al tocar, no al dibujar: así se guarda
                        // lo último escrito aunque no se haya redibujado.
                        final input = CategoryInput(
                          name: _name.text,
                          kind: _kind,
                          emoji: _emoji,
                        );
                        return existing == null
                            ? repo.create(input)
                            : repo
                                  .update(existing.id, input)
                                  .then((_) => existing.id);
                      }),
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
                          () => repo
                              .setArchived(
                                existing.id,
                                archived: !existing.isArchived,
                              )
                              .then((_) => null),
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
                          await _run(
                            () => repo
                                .deleteIfUnused(existing.id)
                                .then((_) => null),
                          );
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
