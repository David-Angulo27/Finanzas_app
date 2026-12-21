import 'dart:io';
import 'dart:typed_data';

import '../../core/external_activity.dart';
import '../../domain/attachments/attachment.dart';
import '../backup/backup_exchange.dart';
import 'attachment_picker.dart';
import 'attachment_tools.dart';
import 'file_picker.dart';
import 'file_sharer.dart';
import 'table_file.dart';

// Envolturas que marcan las pantallas del sistema (selector, cámara,
// "Compartir") como actividad externa: al volver de ellas no se pide el PIN.

final class GuardedFilePicker implements FilePicker {
  const GuardedFilePicker(this._inner, this._activity);

  final FilePicker _inner;
  final ExternalActivity _activity;

  @override
  Future<PickedFile?> pickSpreadsheet() =>
      _activity.run(_inner.pickSpreadsheet);
}

final class GuardedAttachmentPicker implements AttachmentPicker {
  const GuardedAttachmentPicker(this._inner, this._activity);

  final AttachmentPicker _inner;
  final ExternalActivity _activity;

  @override
  Future<PickedAttachments> takePhoto({String? transactionId}) =>
      _activity.run(() => _inner.takePhoto(transactionId: transactionId));

  @override
  Future<PickedAttachments> pickPhotos({String? transactionId}) =>
      _activity.run(() => _inner.pickPhotos(transactionId: transactionId));

  @override
  Future<PickedAttachments> pickFiles({String? transactionId}) =>
      _activity.run(() => _inner.pickFiles(transactionId: transactionId));

  @override
  Future<LostAttachments?> takeLost() => _inner.takeLost();
}

final class GuardedAttachmentTools implements AttachmentTools {
  const GuardedAttachmentTools(this._inner, this._activity);

  final AttachmentTools _inner;
  final ExternalActivity _activity;

  @override
  Future<void> open(
    String path, {
    required String name,
    required String mime,
  }) => _activity.run(() => _inner.open(path, name: name, mime: mime));

  @override
  Future<bool> thumbnail(String path, String target, {required bool isPdf}) =>
      _inner.thumbnail(path, target, isPdf: isPdf);

  @override
  Future<int> pdfPageCount(String path) => _inner.pdfPageCount(path);

  @override
  Future<Uint8List> pdfPage(String path, int index, int width) =>
      _inner.pdfPage(path, index, width);
}

final class GuardedFileSharer implements FileSharer {
  const GuardedFileSharer(this._inner, this._activity);

  final FileSharer _inner;
  final ExternalActivity _activity;

  @override
  Future<void> share(
    String fileName,
    List<int> bytes, {
    required String mimeType,
  }) => _activity.run(() => _inner.share(fileName, bytes, mimeType: mimeType));

  @override
  Future<void> shareAttachment(Attachment attachment, String path) =>
      _activity.run(() => _inner.shareAttachment(attachment, path));

  @override
  Future<void> shareSummary({
    String? text,
    List<int>? png,
    List<({Attachment attachment, String path})> attachments = const [],
  }) => _activity.run(
    () => _inner.shareSummary(text: text, png: png, attachments: attachments),
  );

  @override
  Future<void> clearSummaries() => _inner.clearSummaries();
}

final class GuardedBackupExchange implements BackupExchange {
  const GuardedBackupExchange(this._inner, this._activity);

  final BackupExchange _inner;
  final ExternalActivity _activity;

  @override
  Future<File?> pick() => _activity.run(_inner.pick);

  @override
  Future<void> saveToDrive(File file) =>
      _activity.run(() => _inner.saveToDrive(file));

  @override
  Future<bool> saveElsewhere(File file) =>
      _activity.run(() => _inner.saveElsewhere(file));
}
