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
