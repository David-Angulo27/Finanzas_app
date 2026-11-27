import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

/// Entrega un archivo generado por la app (exportación) al usuario: en el
/// teléfono, la hoja "Compartir" del sistema (guardar en Drive, enviar por
/// correo…). Las pruebas lo sustituyen.
abstract interface class FileSharer {
  Future<void> share(
    String fileName,
    List<int> bytes, {
    required String mimeType,
  });
}

final class SystemFileSharer implements FileSharer {
  const SystemFileSharer();

  @override
  Future<void> share(
    String fileName,
    List<int> bytes, {
    required String mimeType,
  }) async {
    // Carpeta temporal de la app: el sistema la limpia; no queda una copia
    // de los datos en un lugar público.
    final dir = await getTemporaryDirectory();
    final file = File(p.join(dir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [XFile(file.path, mimeType: mimeType)],
        subject: 'Movimientos — Finanzas',
      ),
    );
  }
}
