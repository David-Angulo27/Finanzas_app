import '../errors.dart';

/// Comprobante (foto, factura, recibo) adjunto a una operación (punto 24).
final class Attachment {
  const Attachment({
    required this.id,
    required this.transactionId,
    required this.fileName,
    required this.originalName,
    required this.mimeType,
    required this.sizeBytes,
    required this.createdAt,
  });

  final String id;
  final String transactionId;

  /// Nombre del archivo en la carpeta privada de comprobantes.
  final String fileName;
  final String originalName;
  final String mimeType;
  final int sizeBytes;
  final DateTime createdAt;

  bool get isImage => mimeType.startsWith('image/');
  bool get isPdf => mimeType == AttachmentRules.pdf;

  /// "245 KB", "1,2 MB".
  String get sizeLabel => AttachmentRules.sizeLabel(sizeBytes);
}

/// Archivo elegido o fotografiado, ya comprimido si es imagen.
final class AttachmentFile {
  const AttachmentFile({
    required this.name,
    required this.mimeType,
    required this.bytes,
  });

  final String name;
  final String mimeType;
  final List<int> bytes;
}

abstract final class AttachmentRules {
  static const jpeg = 'image/jpeg';
  static const png = 'image/png';
  static const pdf = 'application/pdf';

  /// Las fotos llegan ya comprimidas a JPEG (lado mayor 1600 px); un PNG o
  /// un PDF se guardan tal cual.
  static const allowedTypes = {jpeg, png, 'image/webp', pdf};

  /// Tamaño máximo de un comprobante ya comprimido.
  static const maxBytes = 8 * 1024 * 1024;

  /// Comprobantes por operación.
  static const maxPerTransaction = 10;

  static const maxNameLength = 200;

  /// Valida el archivo y devuelve el nombre que se mostrará.
  static String validate(AttachmentFile file, {required int existingCount}) {
    if (!allowedTypes.contains(file.mimeType)) {
      throw const DomainException(
        'Solo se pueden adjuntar fotos (JPG, PNG, WebP) o documentos PDF.',
      );
    }
    if (file.bytes.isEmpty) {
      throw const DomainException('El archivo está vacío.');
    }
    if (file.bytes.length > maxBytes) {
      throw DomainException(
        'El archivo pesa ${sizeLabel(file.bytes.length)}; el máximo es '
        '${sizeLabel(maxBytes)}.',
      );
    }
    if (existingCount >= maxPerTransaction) {
      throw const DomainException(
        'Este movimiento ya tiene $maxPerTransaction comprobantes.',
      );
    }
    final name = file.name.trim().replaceAll(RegExp(r'[\/\x00-\x1f]'), '_');
    if (name.isEmpty) return 'Comprobante${extensionFor(file.mimeType)}';
    return name.length > maxNameLength
        ? name.substring(name.length - maxNameLength)
        : name;
  }

  static String extensionFor(String mimeType) => switch (mimeType) {
    jpeg => '.jpg',
    png => '.png',
    'image/webp' => '.webp',
    pdf => '.pdf',
    _ => '',
  };

  static String sizeLabel(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
    final mb = (bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',');
    return '$mb MB';
  }
}

abstract interface class AttachmentRepository {
  /// Comprobantes de una operación, del más antiguo al más reciente.
  Stream<List<Attachment>> watch(String transactionId);

  Future<String> add(String transactionId, AttachmentFile file);

  /// Quita el comprobante y borra su archivo.
  Future<void> delete(String attachmentId);

  /// Ruta del archivo en el teléfono (para mostrarlo o compartirlo).
  Future<String> pathOf(Attachment attachment);
}
