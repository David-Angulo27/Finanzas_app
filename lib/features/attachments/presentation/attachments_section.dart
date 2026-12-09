import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../domain/attachments/attachment.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../shared/widgets/dialogs.dart';

/// Panel con los comprobantes de una operación (acción rápida del
/// historial).
Future<void> showAttachmentsSheet(BuildContext context, TransactionView tx) =>
    showSoftSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tx.description ?? tx.categoryName ?? tx.type.label,
              style: Theme.of(context).textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            AttachmentsSection(transactionId: tx.id),
          ],
        ),
      ),
    );

/// Fotos, facturas y recibos de una operación: agregar (cámara o archivo),
/// ver y quitar.
class AttachmentsSection extends ConsumerStatefulWidget {
  const AttachmentsSection({required this.transactionId, super.key});

  final String transactionId;

  @override
  ConsumerState<AttachmentsSection> createState() => _AttachmentsState();
}

class _AttachmentsState extends ConsumerState<AttachmentsSection> {
  bool _busy = false;

  Future<void> _add({required bool camera}) async {
    final picker = ref.read(attachmentPickerProvider);
    final repo = ref.read(attachmentRepositoryProvider);
    setState(() => _busy = true);
    try {
      final file = camera ? await picker.takePhoto() : await picker.pickFile();
      if (file == null) return;
      await repo.add(widget.transactionId, file);
    } on PlatformException catch (e) {
      if (mounted) {
        showErrorSnack(context, e.message ?? 'No se pudo adjuntar el archivo.');
      }
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _open(Attachment a) async {
    final repo = ref.read(attachmentRepositoryProvider);
    final path = await repo.pathOf(a);
    if (!mounted) return;
    if (a.isImage) {
      await showSoftDialog<void>(
        context: context,
        builder: (context) => Dialog.fullscreen(
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  maxScale: 5,
                  child: Image.file(File(path), fit: BoxFit.contain),
                ),
              ),
              Positioned(
                top: 8,
                left: 8,
                child: IconButton.filledTonal(
                  tooltip: 'Cerrar',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                ),
              ),
            ],
          ),
        ),
      );
      return;
    }
    // Un PDF se abre con otra app desde la hoja "Compartir".
    try {
      await ref
          .read(fileSharerProvider)
          .share(
            a.originalName,
            await File(path).readAsBytes(),
            mimeType: a.mimeType,
          );
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _delete(Attachment a) async {
    final ok = await confirmAction(
      context,
      title: 'Quitar comprobante',
      message: 'Se borrará "${a.originalName}" del teléfono.',
      confirmLabel: 'Quitar',
      destructive: true,
    );
    if (!ok) return;
    try {
      await ref.read(attachmentRepositoryProvider).delete(a.id);
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final list =
        ref.watch(attachmentsProvider(widget.transactionId)).value ??
        const <Attachment>[];
    final full = list.length >= AttachmentRules.maxPerTransaction;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                list.isEmpty ? 'Comprobantes' : 'Comprobantes (${list.length})',
                style: theme.textTheme.labelLarge,
              ),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(12),
                child: SizedBox.square(
                  dimension: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              )
            else ...[
              IconButton(
                key: const Key('attach-photo'),
                tooltip: 'Tomar foto',
                onPressed: full ? null : () => unawaited(_add(camera: true)),
                icon: const Icon(Icons.photo_camera_outlined),
              ),
              IconButton(
                key: const Key('attach-file'),
                tooltip: 'Adjuntar foto o PDF',
                onPressed: full ? null : () => unawaited(_add(camera: false)),
                icon: const Icon(Icons.attach_file),
              ),
            ],
          ],
        ),
        if (list.isEmpty)
          Text(
            'Fotos de facturas o recibos. Se guardan comprimidas, solo en '
            'este teléfono.',
            style: theme.textTheme.bodySmall,
          ),
        for (final a in list)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              a.isPdf ? Icons.picture_as_pdf_outlined : Icons.image_outlined,
            ),
            title: Text(
              a.originalName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(a.sizeLabel),
            onTap: () => unawaited(_open(a)),
            trailing: IconButton(
              tooltip: 'Quitar',
              onPressed: () => unawaited(_delete(a)),
              icon: const Icon(Icons.delete_outline),
            ),
          ),
      ],
    );
  }
}
