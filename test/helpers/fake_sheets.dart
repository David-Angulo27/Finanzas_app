import 'package:finanzas_app/data/io/sheets_schedule.dart';
import 'package:finanzas_app/data/sheets/sheets_client.dart';
import 'package:finanzas_app/domain/sheets/sheets_export.dart';

import 'fake_drive.dart';

/// La carpeta y la hoja "Hoymoni" en memoria (D87). Aplica solo lo que
/// cambia las pestañas (agregar y borrar) y guarda las demás peticiones para
/// revisarlas.
final class FakeSheetsFiles implements SheetsFiles {
  /// Hojas que existen, con sus pestañas.
  final sheets = <String, List<SheetTab>>{};
  final folders = <String>{};

  /// Lo último que se le pidió a cada hoja.
  final updates = <String, List<Map<String, Object?>>>{};
  int created = 0;
  int writes = 0;
  SheetsProblem? problem;
  int _next = 0;

  void _check() {
    if (problem case final p?) throw SheetsException(p);
  }

  /// La persona borró la hoja de su Drive.
  void deleteSheet(String id) => sheets.remove(id);

  /// La persona agregó una pestaña suya.
  void addOwnTab(String id, String title) {
    final tabs = sheets[id]!;
    tabs.add(
      SheetTab(
        id: tabs.fold(0, (m, t) => t.id > m ? t.id : m) + 1,
        title: title,
      ),
    );
  }

  @override
  Future<String> accountEmail(String? email) async {
    _check();
    return email ?? driveEmail;
  }

  @override
  Future<({String folderId, String spreadsheetId})> create(
    String? email, {
    String? folderId,
  }) async {
    _check();
    var folder = folderId;
    if (folder == null || !folders.contains(folder)) {
      folder = 'carpeta-${_next++}';
      folders.add(folder);
    }
    final id = 'hoja-${_next++}';
    created++;
    // Como Google: una hoja nueva trae una pestaña vacía.
    sheets[id] = [const SheetTab(id: 0, title: 'Hoja 1')];
    return (folderId: folder, spreadsheetId: id);
  }

  @override
  Future<bool> exists(String? email, String fileId) async {
    _check();
    return sheets.containsKey(fileId);
  }

  @override
  Future<List<SheetTab>> tabs(String? email, String spreadsheetId) async {
    _check();
    final tabs = sheets[spreadsheetId];
    if (tabs == null) throw SheetsException(SheetsProblem.sheetMissing);
    return [...tabs];
  }

  @override
  Future<void> update(
    String? email,
    String spreadsheetId,
    List<Map<String, Object?>> requests,
  ) async {
    _check();
    final tabs = sheets[spreadsheetId];
    if (tabs == null) throw SheetsException(SheetsProblem.sheetMissing);
    writes++;
    updates[spreadsheetId] = requests;
    for (final r in requests) {
      if (r['addSheet'] case {'properties': final Map<String, Object?> p}) {
        tabs.add(
          SheetTab(id: p['sheetId']! as int, title: p['title']! as String),
        );
      }
      if (r['deleteSheet'] case {'sheetId': final int id}) {
        tabs.removeWhere((t) => t.id == id);
      }
    }
  }
}

final class FakeSheetsSchedule implements SheetsSchedule {
  /// Lo programado: dentro de cuánto la primera y si es solo con Wi-Fi.
  (Duration, bool)? current;
  int replaced = 0;
  int catchUps = 0;
  int cancels = 0;

  @override
  Future<void> schedule({
    required Duration firstDelay,
    required bool wifiOnly,
    bool replace = false,
  }) async {
    if (replace) replaced++;
    if (replace || current == null) current = (firstDelay, wifiOnly);
  }

  @override
  Future<void> catchUp({required bool wifiOnly}) async => catchUps++;

  @override
  Future<void> cancel() async {
    cancels++;
    current = null;
  }

  @override
  Future<void> finished({required bool retry}) async {}
}
