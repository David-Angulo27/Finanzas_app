import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../domain/attachments/attachment.dart';
import '../../domain/errors.dart';
import 'native_channel.dart';

/// Lo elegido: los archivos que sirven y por qué no sirvieron los demás.
final class PickedAttachments {
  const PickedAttachments(this.files, [this.problem]);

  final List<AttachmentFile> files;
  final String? problem;
}

/// Lo que se eligió o fotografió mientras Android cerraba la app (D84).
/// [transactionId] es nulo si era para un movimiento nuevo.
final class LostAttachments {
  const LostAttachments(this.files, {this.transactionId});

  final List<AttachmentFile> files;
  final String? transactionId;
}

/// Obtiene comprobantes. Las pruebas lo sustituyen por uno falso.
///
/// [transactionId] es el movimiento al que van, si ya existe: sirve para
/// devolverlos a su lugar si Android cierra la app mientras tanto.
abstract interface class AttachmentPicker {
  Future<PickedAttachments> takePhoto({String? transactionId});

  /// Fotos de la galería.
  Future<PickedAttachments> pickPhotos({String? transactionId});

  /// PDF y demás archivos del teléfono.
  Future<PickedAttachments> pickFiles({String? transactionId});

  /// Lo que quedó pendiente de la última vez, o `null`. Se entrega una vez.
  Future<LostAttachments?> takeLost();
}

/// Usa el canal propio `finanzas/attachments`: el lado nativo abre la cámara
/// o el selector del sistema, copia lo elegido a una carpeta temporal y
/// comprime las fotos. No pide permisos de almacenamiento ni, en Android, de
/// cámara.
final class SystemAttachmentPicker implements AttachmentPicker {
  const SystemAttachmentPicker();

  static const _channel = MethodChannel('finanzas/attachments');

  @override
  Future<PickedAttachments> takePhoto({String? transactionId}) =>
      _pick('takePhoto', transactionId);

  @override
  Future<PickedAttachments> pickPhotos({String? transactionId}) =>
      _pick('pickPhotos', transactionId);

  @override
  Future<PickedAttachments> pickFiles({String? transactionId}) => _pick(
    'pickFiles',
    transactionId,
    {'mimeTypes': AttachmentRules.pickable},
  );

  @override
  Future<LostAttachments?> takeLost() async {
    final Map<String, Object?>? result;
    try {
      result = await callNativeMap(_channel, 'takeLost');
    } on DomainException {
      return null;
    }
    if (result == null) return null;
    return LostAttachments([
      for (final f in result['files']! as List) _file(f as Map),
    ], transactionId: result['target'] as String?);
  }

  Future<PickedAttachments> _pick(
    String method,
    String? transactionId, [
    Map<String, Object?> arguments = const {},
  ]) async {
    final Map<String, Object?>? result;
    try {
      result = await callNativeMap(_channel, method, {
        'target': transactionId,
        ...arguments,
      });
    } on PlatformException catch (e) {
      throw DomainException(e.message ?? 'No se pudo adjuntar el archivo.');
    }
    if (result == null) return const PickedAttachments([]);
    return sorted(
      [for (final f in result['files']! as List) _file(f as Map)],
      [
        for (final s
            in (result['skipped'] as List? ?? const [])
                .cast<Map<Object?, Object?>>())
          if (s['size'] case final int size)
            AttachmentRules.tooBig('${s['name']}', size).message
          else
            'No se pudo leer "${s['name']}".',
      ],
    );
  }

  static AttachmentFile _file(Map<Object?, Object?> f) => AttachmentFile(
    name: f['name']! as String,
    mimeType: f['mimeType']! as String,
    path: f['path']! as String,
    sizeBytes: f['size']! as int,
  );

  /// Separa los que sirven. Los demás se borran de la carpeta temporal.
  static PickedAttachments sorted(
    List<AttachmentFile> files,
    List<String> problems,
  ) {
    final good = <AttachmentFile>[];
    final reasons = [...problems];
    for (final f in files) {
      try {
        good.add(AttachmentRules.checked(f));
      } on DomainException catch (e) {
        reasons.add(e.message);
        discardFile(f);
      }
    }
    return PickedAttachments(
      good,
      reasons.isEmpty ? null : reasons.toSet().join('\n'),
    );
  }
}

/// Borra un archivo elegido que no se va a adjuntar.
void discardFile(AttachmentFile file) {
  try {
    File(file.path).deleteSync();
  } on FileSystemException {
    // Ya no está, o lo hará la limpieza diaria.
  }
}

/// Carpeta privada de los comprobantes (no la ven otras apps ni la galería).
Future<Directory> defaultAttachmentDirectory() async => Directory(
  p.join((await getApplicationSupportDirectory()).path, 'comprobantes'),
);
