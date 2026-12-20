import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../core/date_labels.dart';
import '../../../domain/attachments/attachment.dart';
import '../../../domain/attachments/attachment_storage.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import 'attachment_thumb.dart';

/// Ver un comprobante en toda la pantalla: las fotos y los PDF, aquí mismo;
/// los demás se abren con otra app (D84).
///
/// [onDelete] lo elimina (con su confirmación) y devuelve si lo hizo.
/// [movement] y [onOpenMovement], desde Ajustes: a qué movimiento pertenece.
Future<void> showAttachmentViewer(
  BuildContext context,
  Attachment attachment, {
  required String path,
  Future<bool> Function(BuildContext context)? onDelete,
  StoredAttachment? movement,
  ValueChanged<BuildContext>? onOpenMovement,
}) => Navigator.of(context, rootNavigator: true).push(
  MaterialPageRoute(
    builder: (_) => AttachmentViewer(
      attachment,
      path: path,
      onDelete: onDelete,
      movement: movement,
      onOpenMovement: onOpenMovement,
    ),
  ),
);

class AttachmentViewer extends ConsumerWidget {
  const AttachmentViewer(
    this.attachment, {
    required this.path,
    this.onDelete,
    this.movement,
    this.onOpenMovement,
    super.key,
  });

  final Attachment attachment;
  final String path;
  final Future<bool> Function(BuildContext context)? onDelete;
  final StoredAttachment? movement;
  final ValueChanged<BuildContext>? onOpenMovement;

  Future<void> _try(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } on Object catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _openOutside(BuildContext context, WidgetRef ref) => _try(
    context,
    () => ref
        .read(attachmentToolsProvider)
        .open(path, name: attachment.originalName, mime: attachment.mimeType),
  );

  Future<void> _delete(BuildContext context) => _try(context, () async {
    final deleted = await onDelete!(context);
    if (deleted && context.mounted) Navigator.of(context).pop();
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final exists = File(path).existsSync();
    final kind = attachment.kind;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: Text(
          attachment.originalName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (exists && kind == AttachmentKind.pdf)
            IconButton(
              key: const Key('attachment-open'),
              tooltip: 'Abrir con otra app',
              onPressed: () => unawaited(_openOutside(context, ref)),
              icon: const Icon(Icons.open_in_new),
            ),
          if (exists)
            IconButton(
              key: const Key('attachment-share'),
              tooltip: 'Compartir',
              onPressed: () => unawaited(
                _try(
                  context,
                  () => ref
                      .read(fileSharerProvider)
                      .shareAttachment(attachment, path),
                ),
              ),
              icon: const Icon(Icons.share_outlined),
            ),
          if (onDelete != null)
            IconButton(
              key: const Key('attachment-delete'),
              tooltip: 'Eliminar comprobante',
              onPressed: () => unawaited(_delete(context)),
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: switch (kind) {
                _ when !exists => const _Message(
                  icon: Icons.cloud_off_outlined,
                  title: 'Este archivo no está en el teléfono',
                  text:
                      'El movimiento sigue igual. Si restauraste una copia de '
                      'Google Drive, se descarga desde Ajustes › Copias de '
                      'seguridad.',
                ),
                AttachmentKind.image => _Zoom(
                  child: Image.file(
                    File(path),
                    fit: BoxFit.contain,
                    semanticLabel: 'Foto del comprobante',
                    errorBuilder: (_, _, _) => const _Message(
                      icon: Icons.broken_image_outlined,
                      title: 'No se puede mostrar esta foto',
                      text: 'El archivo está dañado.',
                    ),
                  ),
                ),
                AttachmentKind.pdf => _PdfPages(path),
                _ => _Message(
                  icon: kind.icon,
                  title: attachment.originalName,
                  text: '${kind.label} · ${attachment.sizeLabel}',
                  action: FilledButton.icon(
                    key: const Key('attachment-open'),
                    onPressed: () => unawaited(_openOutside(context, ref)),
                    icon: const Icon(Icons.open_in_new),
                    label: const Text('Abrir con otra app'),
                  ),
                ),
              },
            ),
            if (movement case final m?)
              _Movement(
                m,
                onOpenMovement == null ? null : () => onOpenMovement!(context),
              ),
          ],
        ),
      ),
    );
  }
}

/// A qué movimiento pertenece, y el botón para ir a él.
class _Movement extends ConsumerWidget {
  const _Movement(this.stored, this.onOpen);

  final StoredAttachment stored;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
    margin: const EdgeInsets.fromLTRB(16, 8, 16, 16),
    child: Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: EmojiAvatar(stored.emoji ?? '•'),
            title: Text(
              stored.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            subtitle: Text(
              [
                DateLabels.short(stored.date, today: ref.today),
                stored.attachment.sizeLabel,
                if (stored.isDeleted) 'movimiento eliminado',
              ].join(' · '),
            ),
          ),
          if (onOpen != null && !stored.isDeleted)
            FilledButton.tonalIcon(
              key: const Key('attachment-movement'),
              onPressed: onOpen,
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('Ir al movimiento'),
            ),
        ],
      ),
    ),
  );
}

class _Message extends StatelessWidget {
  const _Message({
    required this.icon,
    required this.title,
    required this.text,
    this.action,
  });

  final IconData icon;
  final String title;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          children: [
            Icon(icon, size: 56, color: theme.colorScheme.onSurfaceVariant),
            const SizedBox(height: 16),
            Text(
              title,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            Text(text, textAlign: TextAlign.center),
            if (action != null) ...[const SizedBox(height: 24), action!],
          ],
        ),
      ),
    );
  }
}

/// Acercar con dos dedos o con doble toque.
class _Zoom extends StatefulWidget {
  const _Zoom({required this.child, this.onZoomed});

  final Widget child;

  /// Con la imagen acercada, arrastrar la mueve: no debe pasar de página.
  final ValueChanged<bool>? onZoomed;

  @override
  State<_Zoom> createState() => _ZoomState();
}

class _ZoomState extends State<_Zoom> {
  final _transform = TransformationController();
  Offset _tap = Offset.zero;

  bool get _isZoomed => _transform.value.getMaxScaleOnAxis() > 1.01;

  @override
  void dispose() {
    _transform.dispose();
    super.dispose();
  }

  void _toggle() {
    const scale = 2.5;
    _transform.value = _isZoomed
        ? Matrix4.identity()
        : (Matrix4.identity()
            ..translateByDouble(
              _tap.dx * (1 - scale),
              _tap.dy * (1 - scale),
              0,
              1,
            )
            ..scaleByDouble(scale, scale, 1, 1));
    widget.onZoomed?.call(_isZoomed);
  }

  @override
  Widget build(BuildContext context) => GestureDetector(
    onDoubleTapDown: (d) => _tap = d.localPosition,
    onDoubleTap: _toggle,
    child: InteractiveViewer(
      transformationController: _transform,
      maxScale: 8,
      onInteractionEnd: (_) => widget.onZoomed?.call(_isZoomed),
      child: SizedBox.expand(child: widget.child),
    ),
  );
}

class _PdfPages extends ConsumerStatefulWidget {
  const _PdfPages(this.path);

  final String path;

  @override
  ConsumerState<_PdfPages> createState() => _PdfPagesState();
}

class _PdfPagesState extends ConsumerState<_PdfPages> {
  late final Future<int> _count = ref
      .read(attachmentToolsProvider)
      .pdfPageCount(widget.path);
  final _controller = PageController();
  int _page = 0;
  bool _zoomed = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(int page) => unawaited(
    _controller.animateToPage(
      page,
      duration: const Duration(milliseconds: 250),
      curve: Curves.easeOut,
    ),
  );

  @override
  Widget build(BuildContext context) => FutureBuilder<int>(
    future: _count,
    builder: (context, snapshot) {
      if (snapshot.error case final error?) return _PdfError(error);
      final count = snapshot.data;
      if (count == null) {
        return const Center(child: CircularProgressIndicator());
      }
      return Column(
        children: [
          Expanded(
            child: PageView.builder(
              controller: _controller,
              physics: _zoomed ? const NeverScrollableScrollPhysics() : null,
              itemCount: count,
              onPageChanged: (p) => setState(() {
                _page = p;
                _zoomed = false;
              }),
              itemBuilder: (context, index) => _Zoom(
                onZoomed: (zoomed) {
                  if (zoomed != _zoomed) setState(() => _zoomed = zoomed);
                },
                child: _PdfPage(widget.path, index),
              ),
            ),
          ),
          if (count > 1)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Página anterior',
                  onPressed: _page > 0 ? () => _go(_page - 1) : null,
                  icon: const Icon(Icons.chevron_left),
                ),
                Text('${_page + 1} de $count'),
                IconButton(
                  tooltip: 'Página siguiente',
                  onPressed: _page < count - 1 ? () => _go(_page + 1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
        ],
      );
    },
  );
}

class _PdfPage extends ConsumerStatefulWidget {
  const _PdfPage(this.path, this.index);

  final String path;
  final int index;

  @override
  ConsumerState<_PdfPage> createState() => _PdfPageState();
}

class _PdfPageState extends ConsumerState<_PdfPage> {
  Future<Uint8List>? _image;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    // Más ancha que la pantalla, para que se lea al acercarla.
    final width = media.size.width * media.devicePixelRatio * 1.5;
    _image ??= ref
        .read(attachmentToolsProvider)
        .pdfPage(widget.path, widget.index, width.round().clamp(600, 2400));
    return FutureBuilder<Uint8List>(
      future: _image,
      builder: (context, snapshot) {
        if (snapshot.error case final error?) return _PdfError(error);
        final bytes = snapshot.data;
        return bytes == null
            ? const Center(child: CircularProgressIndicator())
            : Image.memory(
                bytes,
                fit: BoxFit.contain,
                semanticLabel: 'Página ${widget.index + 1}',
              );
      },
    );
  }
}

class _PdfError extends StatelessWidget {
  const _PdfError(this.error);

  final Object error;

  @override
  Widget build(BuildContext context) => _Message(
    icon: Icons.picture_as_pdf_outlined,
    title: 'No se puede mostrar aquí',
    text: errorMessage(error),
  );
}
