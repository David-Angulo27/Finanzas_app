import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../data/io/attachment_picker.dart';
import '../../../data/io/attachment_tools.dart';
import '../../../data/repositories/drift_attachment_repository.dart';
import '../../../domain/attachments/attachment.dart';
import '../../../domain/errors.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../permissions/permission_flow.dart';
import '../../permissions/permission_texts.dart';
import 'attachment_thumb.dart';
import 'attachment_viewer.dart';

/// Panel con los comprobantes de una operación (acción rápida del
/// historial).
Future<void> showAttachmentsSheet(BuildContext context, TransactionView tx) =>
    showSoftSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tx.description ?? tx.categoryName ?? tx.type.label,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 12),
            AttachmentsSection(transactionId: tx.id),
          ],
        ),
      ),
    );

/// Comprobantes elegidos para un movimiento que todavía no existe: se guardan
/// junto con él y, si se cancela, se descartan (D84).
final class AttachmentDrafts extends ValueNotifier<List<AttachmentFile>> {
  AttachmentDrafts([super.value = const []]);

  /// Mientras se prepara una foto recién tomada, guardar la espera.
  Future<void>? _picking;
  bool _isDisposed = false;

  Future<void> add(AttachmentFile file) async {
    if (_isDisposed) return discardFile(file);
    if (value.length >= AttachmentRules.maxPerTransaction) {
      discardFile(file);
      throw AttachmentRules.tooMany;
    }
    for (final f in value) {
      if (f.sizeBytes == file.sizeBytes &&
          await sameContent(File(f.path), File(file.path))) {
        discardFile(file);
        throw AttachmentRules.repeated(file.name);
      }
    }
    value = [...value, file];
  }

  void remove(AttachmentFile file) {
    value = [
      for (final f in value)
        if (f != file) f,
    ];
    discardFile(file);
  }

  /// Los entrega a otro panel: este ya no los descarta.
  List<AttachmentFile> release() {
    final files = value;
    value = const [];
    return files;
  }

  /// Hace [action], que registra un movimiento y devuelve su id, y le adjunta
  /// los comprobantes: todo o nada.
  Future<String> record(WidgetRef ref, Future<String> Function() action) =>
      recordWith(ref, action, (id) => id);

  /// Igual, si [action] crea una deuda o un préstamo: van a su primer
  /// movimiento, si lo tiene.
  Future<String> recordAccount(
    WidgetRef ref,
    Future<String> Function() action,
  ) => recordWith(
    ref,
    action,
    ref.read(attachmentRepositoryProvider).firstMovementOf,
  );

  Future<T> recordWith<T>(
    WidgetRef ref,
    Future<T> Function() action,
    FutureOr<String?> Function(T result) movementOf,
  ) async {
    final repo = ref.read(attachmentRepositoryProvider);
    if (_picking case final picking?) await picking;
    return repo.recordWith(value, action, movementOf: movementOf);
  }

  @override
  void dispose() {
    // Los que ya se guardaron no están en la carpeta temporal.
    value.forEach(discardFile);
    _isDisposed = true;
    super.dispose();
  }
}

/// "Comprobantes": agregar (cámara, galería o archivo), ver y quitar.
/// Con [transactionId], los de un movimiento ya registrado, que se guardan al
/// momento; si no, los de [drafts].
class AttachmentsSection extends ConsumerStatefulWidget {
  const AttachmentsSection({this.transactionId, this.drafts, super.key})
    : assert(transactionId != null || drafts != null, 'Falta dónde guardar');

  final String? transactionId;
  final AttachmentDrafts? drafts;

  @override
  ConsumerState<AttachmentsSection> createState() => _AttachmentsState();
}

/// Uno de la lista: guardado, o todavía un borrador.
typedef _Item = ({Attachment attachment, AttachmentFile? draft});

class _AttachmentsState extends ConsumerState<AttachmentsSection> {
  bool _busy = false;
  String? _problem;

  Future<void> _pick(
    Future<PickedAttachments> Function({String? transactionId}) pick,
  ) async {
    final id = widget.transactionId;
    final drafts = widget.drafts;
    final repo = ref.read(attachmentRepositoryProvider);
    setState(() {
      _busy = true;
      _problem = null;
    });
    final problems = <String>[];
    final done = Completer<void>();
    if (id == null) drafts!._picking = done.future;
    try {
      final picked = await pick(transactionId: id);
      if (picked.problem case final p?) problems.add(p);
      for (final file in picked.files) {
        try {
          if (id != null) {
            await repo.add(id, file);
          } else {
            await drafts!.add(file);
          }
        } on DomainException catch (e) {
          problems.add(e.message);
        }
      }
    } on Object catch (e) {
      problems.add(errorMessage(e));
    } finally {
      done.complete();
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = problems.isEmpty ? null : problems.toSet().join('\n');
        });
      }
    }
  }

  Future<void> _open(_Item item) async {
    final repo = ref.read(attachmentRepositoryProvider);
    final path = item.draft?.path ?? await repo.pathOf(item.attachment);
    if (!mounted) return;
    FocusScope.of(context).unfocus();
    await showAttachmentViewer(
      context,
      item.attachment,
      path: path,
      onDelete: (context) => _delete(context, item),
    );
  }

  Future<bool> _delete(BuildContext context, _Item item) async {
    final name = item.attachment.originalName;
    final ok = await confirmAction(
      context,
      title: 'Quitar comprobante',
      message: item.draft != null
          ? '"$name" no se guardará.'
          : 'Se borrará "$name" del teléfono. El movimiento sigue igual.',
      confirmLabel: 'Quitar',
      destructive: true,
    );
    if (!ok) return false;
    if (item.draft case final draft?) {
      widget.drafts!.remove(draft);
      return true;
    }
    try {
      await ref.read(attachmentRepositoryProvider).delete([item.attachment.id]);
      return true;
    } on Object catch (e) {
      if (context.mounted) showErrorSnack(context, e);
      return false;
    }
  }

  static _Item _draftItem(AttachmentFile f) => (
    attachment: Attachment(
      id: f.path,
      transactionId: '',
      fileName: f.path,
      originalName: f.name,
      mimeType: f.mimeType,
      sizeBytes: f.sizeBytes,
      createdAt: DateTime(0),
    ),
    draft: f,
  );

  @override
  Widget build(BuildContext context) {
    final id = widget.transactionId;
    if (id == null) {
      return ValueListenableBuilder(
        valueListenable: widget.drafts!,
        builder: (context, files, _) =>
            _content(context, files.map(_draftItem).toList()),
      );
    }
    final saved =
        ref.watch(attachmentsProvider(id)).value ?? const <Attachment>[];
    return _content(context, [
      for (final a in saved) (attachment: a, draft: null),
    ]);
  }

  Widget _content(BuildContext context, List<_Item> items) {
    final theme = Theme.of(context);
    final picker = ref.read(attachmentPickerProvider);
    final isFull = items.length >= AttachmentRules.maxPerTransaction;
    final enabled = !_busy && !isFull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          items.isEmpty ? 'Comprobantes' : 'Comprobantes (${items.length})',
          style: theme.textTheme.labelLarge,
        ),
        const SizedBox(height: 8),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _AddButton(
                key: const Key('attach-photo'),
                icon: Icons.photo_camera_outlined,
                label: 'Tomar foto',
                onPressed: enabled
                    ? () => unawaited(() async {
                        // La cámara se pide aquí si falta (D102).
                        if (await requestCameraAccess(
                          context,
                          PermissionTexts.cameraForPhoto,
                        )) {
                          await _pick(picker.takePhoto);
                        }
                      }())
                    : null,
              ),
              const SizedBox(width: 8),
              _AddButton(
                key: const Key('attach-gallery'),
                icon: Icons.photo_library_outlined,
                label: 'Galería',
                onPressed: enabled
                    ? () => unawaited(_pick(picker.pickPhotos))
                    : null,
              ),
              const SizedBox(width: 8),
              _AddButton(
                key: const Key('attach-file'),
                icon: Icons.attach_file,
                label: 'Archivo',
                onPressed: enabled
                    ? () => unawaited(_pick(picker.pickFiles))
                    : null,
              ),
            ],
          ),
        ),
        if (_busy) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(semanticsLabel: 'Preparando'),
        ],
        if (_problem case final problem?) ...[
          const SizedBox(height: 8),
          Text(
            problem,
            key: const Key('attach-problem'),
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ],
        if (isFull) ...[
          const SizedBox(height: 8),
          Text(
            'Ya tiene ${AttachmentRules.maxPerTransaction}, el máximo.',
            style: theme.textTheme.bodySmall,
          ),
        ],
        if (items.isNotEmpty) ...[
          const SizedBox(height: 12),
          SizedBox(
            height: _ItemTile.size,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(width: 8),
              itemBuilder: (context, i) => _ItemTile(
                key: ValueKey(items[i].attachment.id),
                item: items[i],
                onOpen: () => unawaited(_open(items[i])),
                onDelete: () => unawaited(_delete(context, items[i])),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// Ícono arriba y texto abajo: los tres caben en una fila.
class _AddButton extends StatelessWidget {
  const _AddButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Expanded(
    child: OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
        minimumSize: const Size(0, 56),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.field),
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, size: 22),
          const SizedBox(height: 4),
          Text(label, textAlign: TextAlign.center),
        ],
      ),
    ),
  );
}

/// Una foto o un PDF, con su miniatura; lo demás, con su nombre y peso.
class _ItemTile extends StatelessWidget {
  const _ItemTile({
    required this.item,
    required this.onOpen,
    required this.onDelete,
    super.key,
  });

  /// Que la "x", con su zona para el dedo, no llegue al centro: ahí se toca
  /// para ver.
  static const size = 100.0;

  final _Item item;
  final VoidCallback onOpen;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final a = item.attachment;
    final hasPicture = a.kind.hasThumbnail && (item.draft == null || a.isImage);
    return SizedBox(
      width: hasPicture ? size : 200,
      child: Stack(
        children: [
          Positioned.fill(
            child: Semantics(
              button: true,
              label: '${a.kind.label}: ${a.originalName}, ${a.sizeLabel}',
              excludeSemantics: true,
              onTap: onOpen,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onOpen,
                child: hasPicture
                    ? AttachmentThumb(a, draftPath: item.draft?.path)
                    : _FileCard(a),
              ),
            ),
          ),
          Positioned(
            top: 0,
            right: 0,
            child: IconButton(
              tooltip: 'Quitar ${a.originalName}',
              onPressed: onDelete,
              padding: const EdgeInsets.all(4),
              alignment: Alignment.topRight,
              constraints: const BoxConstraints.tightFor(width: 48, height: 48),
              icon: DecoratedBox(
                decoration: BoxDecoration(
                  color: scheme.surface.withValues(alpha: 0.85),
                  shape: BoxShape.circle,
                ),
                child: Padding(
                  padding: const EdgeInsets.all(3),
                  child: Icon(Icons.close, size: 16, color: scheme.onSurface),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _FileCard extends StatelessWidget {
  const _FileCard(this.attachment);

  final Attachment attachment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(AppRadii.field),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 44, 8),
        child: Row(
          children: [
            Icon(attachment.kind.icon, color: scheme.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Flexible(
                    child: Text(
                      attachment.originalName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium,
                    ),
                  ),
                  Text(
                    attachment.sizeLabel,
                    maxLines: 1,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
