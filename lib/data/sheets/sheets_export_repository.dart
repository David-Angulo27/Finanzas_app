import 'dart:convert';

import '../../domain/sheets/sheets_export.dart';
import '../security/secure_store.dart';

/// Ajustes de la exportación a Google Sheets y el ID de la hoja, en el
/// almacén seguro del teléfono, como los de las copias en Drive (D87). No van
/// en la base de datos ni viajan en las copias.
final class SheetsExportRepository {
  const SheetsExportRepository(this._store);

  final SecureStore _store;

  static const _state = 'sheets_export';

  Future<SheetsExportState> load() async {
    final text = await _store.read(_state);
    if (text == null) return const SheetsExportState();
    try {
      final json = jsonDecode(text) as Map<String, Object?>;
      return SheetsExportState(
        isEnabled: json['enabled'] == true,
        weekly: json['weekly'] != false,
        email: json['email'] as String?,
        folderId: json['folder'] as String?,
        spreadsheetId: json['sheet'] as String?,
        lastExportAt: DateTime.tryParse(json['last'] as String? ?? '')
            ?.toLocal(),
        lastRows: json['rows'] as int?,
        failures: json['failures'] as int? ?? 0,
        lastProblem: SheetsProblem.byName(json['problem'] as String?),
      );
    } on Object {
      return const SheetsExportState();
    }
  }

  Future<void> save(SheetsExportState state) => _store.write(
    _state,
    jsonEncode({
      'enabled': state.isEnabled,
      'weekly': state.weekly,
      'email': state.email,
      'folder': state.folderId,
      'sheet': state.spreadsheetId,
      'last': state.lastExportAt?.toUtc().toIso8601String(),
      'rows': state.lastRows,
      'failures': state.failures,
      'problem': state.lastProblem?.name,
    }),
  );

  /// Olvida la hoja. La hoja sigue en el Drive de la persona.
  Future<void> clear() => _store.delete(_state);
}
