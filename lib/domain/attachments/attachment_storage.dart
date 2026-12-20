/// "Comprobantes y almacenamiento" (D84): todos los comprobantes del teléfono,
/// por mes del movimiento. Dart puro.
library;

import '../../core/local_date.dart';
import '../../core/year_month.dart';
import 'attachment.dart';

/// Un comprobante con lo que hace falta para reconocer su movimiento.
final class StoredAttachment {
  const StoredAttachment({
    required this.attachment,
    required this.date,
    required this.title,
    this.emoji,
    this.deletedAt,
  });

  final Attachment attachment;

  /// Fecha del movimiento.
  final LocalDate date;

  /// Descripción, categoría o tipo del movimiento.
  final String title;
  final String? emoji;

  /// Cuándo se eliminó el movimiento; `null` si sigue en la app.
  final DateTime? deletedAt;

  bool get isDeleted => deletedAt != null;
}

/// Los comprobantes de un mes, o los de movimientos eliminados ([month] nulo).
final class AttachmentGroup {
  const AttachmentGroup(this.month, this.items);

  final YearMonth? month;
  final List<StoredAttachment> items;

  int get bytes => AttachmentStorage.bytesOf(items);
}

abstract final class AttachmentStorage {
  static int bytesOf(Iterable<StoredAttachment> items) =>
      items.fold(0, (sum, s) => sum + s.attachment.sizeBytes);

  /// Del mes más reciente al más antiguo; al final, en un grupo aparte, los
  /// de movimientos eliminados (que siguen ocupando espacio hasta que se
  /// borran del todo).
  static List<AttachmentGroup> group(Iterable<StoredAttachment> all) {
    final months = <YearMonth, List<StoredAttachment>>{};
    final deleted = <StoredAttachment>[];
    for (final s in all) {
      (s.isDeleted
              ? deleted
              : months.putIfAbsent(YearMonth.of(s.date), () => []))
          .add(s);
    }
    int newestFirst(StoredAttachment a, StoredAttachment b) {
      final byDate = b.date.compareTo(a.date);
      return byDate != 0
          ? byDate
          : b.attachment.createdAt.compareTo(a.attachment.createdAt);
    }

    final keys = months.keys.toList()..sort((a, b) => b.compareTo(a));
    return [
      for (final m in keys) AttachmentGroup(m, months[m]!..sort(newestFirst)),
      if (deleted.isNotEmpty) AttachmentGroup(null, deleted..sort(newestFirst)),
    ];
  }
}
