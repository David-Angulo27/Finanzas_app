import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../core/date_labels.dart';
import '../../../domain/attachments/attachment.dart';
import '../../../domain/attachments/attachment_storage.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/empty_state.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../transactions/presentation/transaction_editor.dart';
import 'attachment_thumb.dart';
import 'attachment_viewer.dart';

/// Ajustes › Comprobantes y almacenamiento (D84): cuánto ocupan, por mes del
/// movimiento, y borrar los que ya no hagan falta.
class StoragePage extends ConsumerStatefulWidget {
  const StoragePage({super.key});

  @override
  ConsumerState<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends ConsumerState<StoragePage> {
  bool _images = true;

  /// Elegidos para borrar; `null` si no se está eligiendo.
  Set<String>? _selected;

  static const _columns = 4;

  void _toggle(Iterable<StoredAttachment> items) {
    final ids = {for (final s in items) s.attachment.id};
    final selected = {...?_selected};
    setState(
      () => _selected = selected.containsAll(ids)
          ? selected.difference(ids)
          : selected.union(ids),
    );
  }

  Future<void> _open(StoredAttachment stored) async {
    final a = stored.attachment;
    final path = await ref.read(attachmentRepositoryProvider).pathOf(a);
    if (!mounted) return;
    await showAttachmentViewer(
      context,
      a,
      path: path,
      movement: stored,
      onDelete: (context) => _delete(context, [stored]),
      onOpenMovement: (viewer) {
        final tx = (ref.read(transactionsProvider).value ?? const [])
            .where((t) => t.id == a.transactionId)
            .firstOrNull;
        Navigator.of(viewer).pop();
        if (tx != null && mounted) unawaited(_edit(tx));
      },
    );
  }

  Future<void> _edit(TransactionView tx) =>
      showTransactionEditor(context, existing: tx);

  Future<bool> _delete(
    BuildContext context,
    List<StoredAttachment> items,
  ) async {
    final one = items.length == 1;
    final size = AttachmentRules.sizeLabel(AttachmentStorage.bytesOf(items));
    final ok = await confirmAction(
      context,
      title: one
          ? '¿Eliminar este comprobante?'
          : '¿Eliminar ${items.length} comprobantes?',
      message:
          'Se ${one ? 'borra' : 'borran'} del teléfono y se '
          '${one ? 'libera' : 'liberan'} $size.\n\n'
          'Solo se ${one ? 'borra el comprobante' : 'borran los comprobantes'}: '
          '${one ? 'el movimiento sigue igual' : 'los movimientos siguen igual'}. '
          'No se puede deshacer.',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (!ok) return false;
    try {
      await ref.read(attachmentRepositoryProvider).delete([
        for (final s in items) s.attachment.id,
      ]);
      if (mounted) {
        setState(() => _selected = null);
        ScaffoldMessenger.of(this.context)
          ..hideCurrentSnackBar()
          ..showSnackBar(SnackBar(content: Text('Se liberaron $size')));
      }
      return true;
    } on Object catch (e) {
      if (context.mounted) showErrorSnack(context, e);
      return false;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Para abrir el movimiento de un comprobante.
    ref.watch(transactionsProvider);
    final all = ref.watch(storedAttachmentsProvider).value;
    final images = [...?all?.where((s) => s.attachment.isImage)];
    final files = [...?all?.where((s) => !s.attachment.isImage)];
    final shown = _images ? images : files;
    final selected = _selected;
    final chosen = [
      for (final s in shown)
        if (selected?.contains(s.attachment.id) ?? false) s,
    ];
    final groups = AttachmentStorage.group(shown);

    return PopScope(
      canPop: selected == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _selected = null);
      },
      child: Scaffold(
        extendBodyBehindAppBar: true,
        appBar: GlassAppBar(
          title: const Text('Comprobantes y almacenamiento'),
          header: _Header(
            all: all ?? const [],
            images: images.length,
            files: files.length,
            showImages: _images,
            onTab: (images) => setState(() {
              _images = images;
              _selected = null;
            }),
            selection: selected == null ? null : chosen,
            onSelect: shown.isEmpty
                ? null
                : () => setState(() => _selected = {}),
            onCancel: () => setState(() => _selected = null),
            onDelete: () => unawaited(_delete(context, chosen)),
          ),
        ),
        body: PageListView(
          padding: pageInsets(context, const EdgeInsets.only(bottom: 24)),
          children: [
            if (all != null && shown.isEmpty)
              EmptyState(
                icon: _images ? Icons.image_outlined : Icons.attach_file,
                title: _images ? 'No hay imágenes' : 'No hay archivos',
                message: _images
                    ? 'Las fotos que agregues a tus movimientos aparecerán '
                          'aquí.'
                    : 'Los PDF y documentos que agregues a tus movimientos '
                          'aparecerán aquí.',
              ),
            for (final g in groups) ...[
              _GroupTitle(
                group: g,
                selected: selected == null
                    ? null
                    : g.items.every((s) => selected.contains(s.attachment.id)),
                onToggle: () => _toggle(g.items),
              ),
              if (_images)
                for (var i = 0; i < g.items.length; i += _columns)
                  _ThumbRow(
                    items: g.items.skip(i).take(_columns).toList(),
                    columns: _columns,
                    selected: selected,
                    onTap: _tap,
                    onLongPress: (s) => _toggle([s]),
                  )
              else
                for (final s in g.items)
                  _FileTile(
                    stored: s,
                    selected: selected?.contains(s.attachment.id),
                    onTap: () => _tap(s),
                    onLongPress: () => _toggle([s]),
                  ),
            ],
          ],
        ),
      ),
    );
  }

  void _tap(StoredAttachment s) =>
      _selected == null ? unawaited(_open(s)) : _toggle([s]);
}

/// Lo fijo de arriba: cuánto ocupan, las pestañas y, al elegir, qué hacer.
class _Header extends StatelessWidget {
  const _Header({
    required this.all,
    required this.images,
    required this.files,
    required this.showImages,
    required this.onTab,
    required this.selection,
    required this.onSelect,
    required this.onCancel,
    required this.onDelete,
  });

  final List<StoredAttachment> all;
  final int images;
  final int files;
  final bool showImages;
  final ValueChanged<bool> onTab;
  final List<StoredAttachment>? selection;
  final VoidCallback? onSelect;
  final VoidCallback onCancel;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final selection = this.selection;
    String size(Iterable<StoredAttachment> items) =>
        AttachmentRules.sizeLabel(AttachmentStorage.bytesOf(items));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      size(selection ?? all),
                      key: const Key('storage-total'),
                      style: theme.textTheme.headlineSmall,
                    ),
                    Text(switch (selection?.length) {
                      null => 'en ${AttachmentRules.countLabel(all.length)}',
                      0 => 'Toca los que quieras eliminar',
                      1 => '1 elegido',
                      final n => '$n elegidos',
                    }, style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              if (selection == null)
                TextButton.icon(
                  key: const Key('storage-select'),
                  onPressed: onSelect,
                  icon: const Icon(Icons.check_circle_outline),
                  label: const Text('Elegir'),
                )
              else ...[
                TextButton(
                  key: const Key('storage-cancel'),
                  onPressed: onCancel,
                  child: const Text('Cancelar'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  key: const Key('storage-delete'),
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.error,
                    foregroundColor: theme.colorScheme.onError,
                  ),
                  onPressed: selection.isEmpty ? null : onDelete,
                  child: const Text('Eliminar'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 8),
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, label: Text('Imágenes ($images)')),
              ButtonSegment(value: false, label: Text('Archivos ($files)')),
            ],
            selected: {showImages},
            showSelectedIcon: false,
            onSelectionChanged: (s) => onTab(s.first),
          ),
        ],
      ),
    );
  }
}

/// "Diciembre 2026 · 12 · 3,4 MB". Al elegir, marca el mes completo.
class _GroupTitle extends StatelessWidget {
  const _GroupTitle({
    required this.group,
    required this.selected,
    required this.onToggle,
  });

  final AttachmentGroup group;
  final bool? selected;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final month = group.month;
    final selected = this.selected;
    final title = month == null
        ? 'De movimientos eliminados'
        : DateLabels.monthYear(month);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 8, 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                Text(
                  [
                    AttachmentRules.countLabel(group.items.length),
                    AttachmentRules.sizeLabel(group.bytes),
                  ].join(' · '),
                  style: theme.textTheme.bodySmall,
                ),
                if (month == null)
                  Text(
                    'Se borran solos a los ${deletedRetention.inDays} días de '
                    'eliminar el movimiento.',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          if (selected != null)
            Checkbox(
              key: ValueKey('storage-group-${month ?? 'deleted'}'),
              semanticLabel: 'Elegir todos: $title',
              value: selected,
              onChanged: (_) => onToggle(),
            ),
        ],
      ),
    );
  }
}

class _ThumbRow extends StatelessWidget {
  const _ThumbRow({
    required this.items,
    required this.columns,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final List<StoredAttachment> items;
  final int columns;
  final Set<String>? selected;
  final ValueChanged<StoredAttachment> onTap;
  final ValueChanged<StoredAttachment> onLongPress;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
    child: Row(
      children: [
        for (var i = 0; i < columns; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: i >= items.length
                ? const SizedBox.shrink()
                : AspectRatio(
                    aspectRatio: 1,
                    child: _Thumb(
                      key: ValueKey(items[i].attachment.id),
                      stored: items[i],
                      selected: selected?.contains(items[i].attachment.id),
                      onTap: () => onTap(items[i]),
                      onLongPress: () => onLongPress(items[i]),
                    ),
                  ),
          ),
        ],
      ],
    ),
  );
}

class _Thumb extends StatelessWidget {
  const _Thumb({
    required this.stored,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
    super.key,
  });

  final StoredAttachment stored;
  final bool? selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final selected = this.selected;
    return Semantics(
      button: true,
      selected: selected,
      label: 'Foto de ${stored.title}, ${stored.attachment.sizeLabel}',
      excludeSemantics: true,
      onTap: onTap,
      onLongPress: onLongPress,
      child: GestureDetector(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Stack(
          fit: StackFit.expand,
          children: [
            AttachmentThumb(stored.attachment),
            if (selected != null)
              DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(AppRadii.field),
                  border: selected
                      ? Border.all(color: scheme.primary, width: 3)
                      : null,
                  color: selected
                      ? scheme.primary.withValues(alpha: 0.25)
                      : null,
                ),
                child: Align(
                  alignment: Alignment.topRight,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        selected
                            ? Icons.check_circle
                            : Icons.radio_button_unchecked,
                        size: 22,
                        color: selected
                            ? scheme.primary
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _FileTile extends ConsumerWidget {
  const _FileTile({
    required this.stored,
    required this.selected,
    required this.onTap,
    required this.onLongPress,
  });

  final StoredAttachment stored;
  final bool? selected;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final a = stored.attachment;
    return ListTile(
      key: ValueKey(a.id),
      onTap: onTap,
      onLongPress: onLongPress,
      selected: selected ?? false,
      leading: SizedBox.square(dimension: 48, child: AttachmentThumb(a)),
      title: Text(a.originalName, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        [
          a.sizeLabel,
          stored.title,
          DateLabels.short(stored.date, today: ref.today),
        ].join(' · '),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: selected == null
          ? null
          : Checkbox(value: selected, onChanged: (_) => onTap()),
    );
  }
}
