import 'dart:io';

import '../../core/external_activity.dart';
import '../../domain/attachments/attachment.dart';
import '../backup/backup_exchange.dart';
import 'attachment_picker.dart';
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
  Future<AttachmentFile?> pickFile() => _activity.run(_inner.pickFile);

  @override
  Future<AttachmentFile?> takePhoto() => _activity.run(_inner.takePhoto);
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
