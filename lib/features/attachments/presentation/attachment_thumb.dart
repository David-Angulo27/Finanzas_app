import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../data/io/attachment_tools.dart';
import '../../../domain/attachments/attachment.dart';

extension AttachmentKindIcon on AttachmentKind {
  IconData get icon => switch (this) {
    AttachmentKind.image => Icons.image_outlined,
    AttachmentKind.pdf => Icons.picture_as_pdf_outlined,
    AttachmentKind.word => Icons.description_outlined,
    AttachmentKind.excel => Icons.table_chart_outlined,
    AttachmentKind.text => Icons.article_outlined,
    AttachmentKind.xml => Icons.code,
    AttachmentKind.zip => Icons.folder_zip_outlined,
  };
}

/// Miniatura cuadrada de un comprobante; si no tiene (un Word, un ZIP), el
/// ícono de su tipo. Se pide al mostrarse, nunca antes.
class AttachmentThumb extends ConsumerStatefulWidget {
  const AttachmentThumb(this.attachment, {this.draftPath, super.key});

  final Attachment attachment;

  /// Dónde está, si todavía no se guardó: no tiene miniatura.
  final String? draftPath;

  @override
  ConsumerState<AttachmentThumb> createState() => _AttachmentThumbState();
}

class _AttachmentThumbState extends ConsumerState<AttachmentThumb> {
  late Future<File?> _file = _load();

  Future<File?> _load() async {
    final a = widget.attachment;
    if (!a.kind.hasThumbnail) return null;
    if (widget.draftPath case final path?) {
      return a.isImage ? File(path) : null;
    }
    return ref.read(thumbnailStoreProvider).of(a);
  }

  @override
  void didUpdateWidget(AttachmentThumb old) {
    super.didUpdateWidget(old);
    if (old.attachment.id != widget.attachment.id ||
        old.draftPath != widget.draftPath) {
      _file = _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final a = widget.attachment;
    final icon = Center(
      child: Icon(a.kind.icon, color: scheme.onSurfaceVariant),
    );
    return ClipRRect(
      borderRadius: BorderRadius.circular(AppRadii.field),
      child: ColoredBox(
        color: scheme.surfaceContainerHighest,
        child: FutureBuilder<File?>(
          future: _file,
          builder: (context, snapshot) {
            final file = snapshot.data;
            if (file == null) return icon;
            return Image.file(
              file,
              fit: BoxFit.cover,
              alignment: Alignment.topCenter,
              width: double.infinity,
              height: double.infinity,
              // Una foto sin guardar es la completa: no cargarla entera.
              cacheWidth: 320,
              excludeFromSemantics: true,
              errorBuilder: (_, _, _) => icon,
            );
          },
        ),
      ),
    );
  }
}
