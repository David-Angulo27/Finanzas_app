import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../domain/attachments/attachment.dart';

/// Entrega un archivo generado por la app (exportación) al usuario: en el
/// teléfono, la hoja "Compartir" del sistema (guardar en Drive, enviar por
/// correo…). Las pruebas lo sustituyen.
abstract interface class FileSharer {
  Future<void> share(
    String fileName,
    List<int> bytes, {
    required String mimeType,
  });

  /// Un comprobante, desde su archivo en [path].
  Future<void> shareAttachment(Attachment attachment, String path);

  /// Un resumen de Hoymoni (D88): como imagen ([png]) o como [text], y los
  /// comprobantes que la persona eligió en la vista previa. Antes borra la
  /// imagen del resumen anterior.
  Future<void> shareSummary({
    String? text,
    List<int>? png,
    List<({Attachment attachment, String path})> attachments,
  });

  /// Borra lo que quedó de compartir resúmenes. Al abrir la app.
  Future<void> clearSummaries();
}

final class SystemFileSharer implements FileSharer {
  const SystemFileSharer();

  @override
  Future<void> share(
    String fileName,
    List<int> bytes, {
    required String mimeType,
  }) async {
    final file = await _outgoing(fileName);
    await file.writeAsBytes(bytes, flush: true);
    await _share(file, mimeType, 'Movimientos — Hoymoni');
  }

  @override
  Future<void> shareAttachment(Attachment attachment, String path) async {
    // Una copia con su nombre: en la carpeta privada se llama distinto.
    final file = await _outgoing(attachment.originalName);
    await File(path).copy(file.path);
    await _share(file, attachment.mimeType, 'Comprobante — Hoymoni');
  }

  @override
  Future<void> shareSummary({
    String? text,
    List<int>? png,
    List<({Attachment attachment, String path})> attachments = const [],
  }) async {
    await clearSummaries();
    final dir = await _summaries();
    await dir.create(recursive: true);
    final files = <XFile>[];
    if (png != null) {
      final image = File(p.join(dir.path, 'resumen-hoymoni.png'));
      await image.writeAsBytes(png, flush: true);
      files.add(XFile(image.path, mimeType: 'image/png'));
    }
    for (final (:attachment, :path) in attachments) {
      // Cada uno en su carpeta: dos pueden llamarse igual.
      final own = Directory(p.join(dir.path, attachment.id));
      await own.create();
      final copy = await File(path)
          .copy(p.join(own.path, attachment.originalName));
      files.add(XFile(copy.path, mimeType: attachment.mimeType));
    }
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        files: files.isEmpty ? null : files,
        subject: 'Resumen Hoymoni',
      ),
    );
  }

  /// La imagen no se borra apenas se cierra la hoja de compartir: la app que
  /// la recibe puede leerla un momento después. Se borra al compartir otro
  /// resumen y al abrir la app (y lo que quede, con la limpieza diaria).
  @override
  Future<void> clearSummaries() async {
    final dir = await _summaries();
    if (dir.existsSync()) await dir.delete(recursive: true);
  }

  static Future<Directory> _summaries() async => Directory(
    p.join((await getTemporaryDirectory()).path, 'compartir', 'resumen'),
  );

  /// En la carpeta temporal de la app, que se limpia cada día
  /// (AttachmentCleaner); no queda una copia en un lugar público.
  static Future<File> _outgoing(String name) async {
    final dir = Directory(
      p.join((await getTemporaryDirectory()).path, 'compartir'),
    );
    await dir.create(recursive: true);
    return File(p.join(dir.path, name));
  }

  static Future<void> _share(File file, String mimeType, String subject) =>
      SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: mimeType)],
          subject: subject,
        ),
      );
}
