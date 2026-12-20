import 'dart:async';

import '../errors.dart';
import 'attachment_storage.dart';

/// Los tipos de archivo que se pueden adjuntar (D84).
enum AttachmentKind {
  image('Foto'),
  pdf('PDF'),
  word('Word'),
  excel('Excel'),
  text('Texto'),
  xml('XML'),
  zip('ZIP');

  const AttachmentKind(this.label);

  final String label;
}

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

  AttachmentKind get kind => AttachmentRules.kindOf(mimeType);
  bool get isImage => kind == AttachmentKind.image;

  /// "245 KB", "1,2 MB".
  String get sizeLabel => AttachmentRules.sizeLabel(sizeBytes);
}

/// Archivo elegido o fotografiado, todavía sin adjuntar: está en [path], una
/// carpeta temporal de la app. Las fotos ya vienen comprimidas.
final class AttachmentFile {
  const AttachmentFile({
    required this.name,
    required this.mimeType,
    required this.path,
    required this.sizeBytes,
  });

  final String name;
  final String mimeType;
  final String path;
  final int sizeBytes;

  AttachmentKind get kind => AttachmentRules.kindOf(mimeType);
  String get sizeLabel => AttachmentRules.sizeLabel(sizeBytes);
}

abstract final class AttachmentRules {
  static const jpeg = 'image/jpeg';
  static const png = 'image/png';
  static const pdf = 'application/pdf';
  static const zip = 'application/zip';

  static const _docx =
      'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
  static const _xlsx =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';

  /// Las fotos llegan ya comprimidas a JPEG; lo demás se guarda tal cual. Un
  /// ZIP (así llega la factura electrónica) nunca se descomprime aquí.
  static const _types = {
    jpeg: (AttachmentKind.image, '.jpg'),
    png: (AttachmentKind.image, '.png'),
    'image/webp': (AttachmentKind.image, '.webp'),
    pdf: (AttachmentKind.pdf, '.pdf'),
    'application/msword': (AttachmentKind.word, '.doc'),
    _docx: (AttachmentKind.word, '.docx'),
    'application/vnd.ms-excel': (AttachmentKind.excel, '.xls'),
    _xlsx: (AttachmentKind.excel, '.xlsx'),
    'text/plain': (AttachmentKind.text, '.txt'),
    'application/xml': (AttachmentKind.xml, '.xml'),
    zip: (AttachmentKind.zip, '.zip'),
  };

  /// Otros nombres con los que el teléfono entrega los mismos tipos.
  static const _aliases = {
    'text/xml': 'application/xml',
    'application/x-zip-compressed': zip,
    'application/x-zip': zip,
  };

  /// Lo que se puede elegir en el selector de archivos. Incluye el tipo
  /// genérico: muchas apps entregan así un XML o un ZIP, y entonces decide la
  /// terminación del nombre ([typeFor]).
  static final pickable = [
    'image/*',
    for (final t in _types.keys)
      if (!t.startsWith('image/')) t,
    ..._aliases.keys,
    'application/octet-stream',
  ];

  /// Tamaño máximo de un comprobante ya comprimido.
  static const maxBytes = 10 * 1024 * 1024;

  /// Comprobantes por operación.
  static const maxPerTransaction = 10;

  static const maxNameLength = 200;

  static const notAllowed = DomainException(
    'Solo se pueden adjuntar fotos, PDF, Word, Excel, TXT, XML o ZIP.',
  );
  static const tooMany = DomainException(
    'Este movimiento ya tiene $maxPerTransaction comprobantes, el máximo.',
  );

  static DomainException tooBig(String name, int bytes) => DomainException(
    '"$name" pesa ${sizeLabel(bytes)}; el máximo por archivo es '
    '${sizeLabel(maxBytes)}.',
  );

  static DomainException repeated(String name) =>
      DomainException('"$name" ya está en este movimiento.');

  /// El tipo con el que se guarda un archivo, o `null` si no se admite.
  /// Primero la terminación del nombre, que es lo que ve la persona; el tipo
  /// que dice el teléfono solo si el nombre no lo aclara (y nunca para un ZIP:
  /// una app o un .jar también lo son).
  static String? typeFor(String name, String mimeType) {
    final dot = name.lastIndexOf('.');
    final extension = dot < 0 ? '' : name.substring(dot).toLowerCase();
    for (final MapEntry(:key, :value) in _types.entries) {
      if (value.$2 == extension) return key;
    }
    if (extension == '.jpeg') return jpeg;
    final type = _aliases[mimeType] ?? mimeType;
    return _types.containsKey(type) && type != zip ? type : null;
  }

  static AttachmentKind kindOf(String mimeType) =>
      _types[mimeType]?.$1 ??
      (mimeType.startsWith('image/')
          ? AttachmentKind.image
          : AttachmentKind.text);

  /// Revisa [file] y lo devuelve con el nombre y el tipo con los que se
  /// guarda.
  static AttachmentFile checked(AttachmentFile file) {
    final type = typeFor(file.name, file.mimeType);
    if (type == null) throw notAllowed;
    if (file.sizeBytes <= 0) {
      throw DomainException('"${file.name}" está vacío.');
    }
    if (file.sizeBytes > maxBytes) throw tooBig(file.name, file.sizeBytes);
    var name = file.name.trim().replaceAll(
      RegExp(r'[\\/:*?"<>|\x00-\x1f]'),
      '_',
    );
    if (name.isEmpty || name.startsWith('.')) {
      name = 'Comprobante${extensionFor(type)}';
    }
    // El selector de fotos de Android y la cámara entregan un número, no un
    // nombre que diga algo.
    if (kindOf(type) == AttachmentKind.image &&
        RegExp(r'^(foto-)?\d+\.\w+$').hasMatch(name)) {
      name = 'Foto${extensionFor(type)}';
    }
    if (name.length > maxNameLength) {
      name = name.substring(name.length - maxNameLength);
    }
    return AttachmentFile(
      name: name,
      mimeType: type,
      path: file.path,
      sizeBytes: file.sizeBytes,
    );
  }

  static String extensionFor(String mimeType) => _types[mimeType]?.$2 ?? '';

  static String sizeLabel(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
    final mb = (bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',');
    return '$mb MB';
  }

  /// "1 comprobante", "3 comprobantes".
  static String countLabel(int count) =>
      count == 1 ? '1 comprobante' : '$count comprobantes';
}

abstract interface class AttachmentRepository {
  /// Comprobantes de una operación, del más antiguo al más reciente.
  Stream<List<Attachment>> watch(String transactionId);

  /// Todos los del teléfono, también los de movimientos eliminados.
  Stream<List<StoredAttachment>> watchAll();

  /// Adjunta [file] (y quita el temporal). Lanza [AttachmentRules.repeated] si
  /// ese movimiento ya lo tiene; en otro movimiento sí se puede repetir.
  Future<String> add(String transactionId, AttachmentFile file);

  /// Hace [record] y adjunta [files] al movimiento que resulte
  /// ([movementOf]): todo o nada.
  Future<T> recordWith<T>(
    List<AttachmentFile> files,
    Future<T> Function() record, {
    required FutureOr<String?> Function(T result) movementOf,
  });

  /// El movimiento del dinero con el que nació una deuda o un préstamo.
  Future<String?> firstMovementOf(String accountId);

  /// Quita los comprobantes y borra sus archivos y miniaturas.
  Future<void> delete(Iterable<String> attachmentIds);

  /// Ruta del archivo en el teléfono (para mostrarlo o compartirlo).
  Future<String> pathOf(Attachment attachment);
}
