import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:finanzas_app/data/io/attachment_picker.dart';
import 'package:finanzas_app/data/io/attachment_tools.dart';
import 'package:finanzas_app/data/io/file_sharer.dart';
import 'package:finanzas_app/domain/attachments/attachment.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:path/path.dart' as p;

/// Una imagen de un píxel, de verdad, para que se pueda dibujar.
final onePixelPng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWj'
  'R9awAAAABJRU5ErkJggg==',
);

int _next = 0;

/// Un archivo recién elegido, en una carpeta temporal.
AttachmentFile pickedFile(
  Directory dir, {
  String name = 'factura.jpg',
  String mimeType = AttachmentRules.jpeg,
  List<int>? bytes,
  int size = 2048,
}) {
  final content = bytes ?? List.filled(size, 7);
  dir.createSync(recursive: true);
  final file = File(p.join(dir.path, 'elegido-${_next++}'))
    ..writeAsBytesSync(content);
  return AttachmentFile(
    name: name,
    mimeType: mimeType,
    path: file.path,
    sizeBytes: content.length,
  );
}

/// Cámara, galería y selector simulados.
final class FakeAttachmentPicker implements AttachmentPicker {
  PickedAttachments next = const PickedAttachments([]);
  LostAttachments? lost;

  /// Para qué movimiento se pidió cada vez, y con qué botón.
  final asked = <(String, String?)>[];

  @override
  Future<PickedAttachments> takePhoto({String? transactionId}) async {
    asked.add(('foto', transactionId));
    return next;
  }

  @override
  Future<PickedAttachments> pickPhotos({String? transactionId}) async {
    asked.add(('galería', transactionId));
    return next;
  }

  @override
  Future<PickedAttachments> pickFiles({String? transactionId}) async {
    asked.add(('archivo', transactionId));
    return next;
  }

  @override
  Future<LostAttachments?> takeLost() async {
    final result = lost;
    lost = null;
    return result;
  }
}

final class FakeAttachmentTools implements AttachmentTools {
  final thumbnails = <String>[];
  final opened = <(String, String)>[];
  int pages = 3;
  bool isLocked = false;

  @override
  Future<bool> thumbnail(
    String path,
    String target, {
    required bool isPdf,
  }) async {
    thumbnails.add(p.basename(path));
    File(target)
      ..createSync(recursive: true)
      ..writeAsBytesSync(onePixelPng);
    return true;
  }

  @override
  Future<int> pdfPageCount(String path) async {
    if (isLocked) throw const DomainException('Tiene contraseña.');
    return pages;
  }

  @override
  Future<Uint8List> pdfPage(String path, int index, int width) async =>
      onePixelPng;

  @override
  Future<void> open(
    String path, {
    required String name,
    required String mime,
  }) async => opened.add((name, mime));
}

final class FakeSharer implements FileSharer {
  final shared = <(String, List<int>)>[];
  final attachments = <(String, String)>[];

  @override
  Future<void> share(
    String fileName,
    List<int> bytes, {
    required String mimeType,
  }) async => shared.add((fileName, bytes));

  @override
  Future<void> shareAttachment(Attachment attachment, String path) async =>
      attachments.add((attachment.originalName, path));

  /// Resúmenes compartidos (D88): texto, si iba imagen y qué comprobantes.
  final summaries = <({String? text, bool image, List<String> files})>[];
  var cleared = 0;

  @override
  Future<void> shareSummary({
    String? text,
    List<int>? png,
    List<({Attachment attachment, String path})> attachments = const [],
  }) async => summaries.add((
    text: text,
    image: png != null && png.isNotEmpty,
    files: [for (final a in attachments) a.attachment.originalName],
  ));

  @override
  Future<void> clearSummaries() async => cleared++;
}
