import 'dart:async';

import '../../core/clock.dart';
import '../../domain/ledger/transaction.dart';
import '../../domain/sheets/sheets_export.dart';
import '../backup/drive_client.dart';
import 'sheets_client.dart';
import 'sheets_export_repository.dart';
import 'sheets_layout.dart';

/// Exporta los movimientos a la hoja "Hoymoni" del Drive de la persona (D87).
/// Es independiente de las copias en Drive: comparten la cuenta de Google,
/// pero no el estado, el horario ni los errores.
final class SheetsExportService {
  const SheetsExportService(
    this._repo,
    this._access,
    this._sheets,
    this._ledger,
    this._clock,
  );

  final SheetsExportRepository _repo;
  final DriveAccess _access;
  final SheetsFiles _sheets;
  final LedgerRepository _ledger;
  final Clock _clock;

  /// Pide el permiso `drive.file` (puede abrir la ventana de Google) y
  /// devuelve la cuenta. Antes hay que mostrar el aviso.
  Future<String> authorize({String? email}) async {
    final String? token;
    try {
      token = await _access.token(email: email, ask: true);
    } on Object {
      throw SheetsException(SheetsProblem.cancelled);
    }
    if (token == null) throw SheetsException(SheetsProblem.cancelled);
    return _sheets.accountEmail(email);
  }

  /// Crea la carpeta y la hoja y hace la primera exportación. Si falla al
  /// crearla, no queda nada encendido; si falla al exportar, queda encendida
  /// con el problema anotado.
  Future<SheetsProblem?> enable({required String email}) async {
    final made = await _sheets.create(email);
    await _repo.save(
      SheetsExportState(
        isEnabled: true,
        email: email,
        folderId: made.folderId,
        spreadsheetId: made.spreadsheetId,
      ),
    );
    return run();
  }

  /// La hoja ya no estaba: crea otra (en la misma carpeta, si sigue) y
  /// exporta. Nunca busca la anterior.
  Future<SheetsProblem?> recreate() async {
    final state = await _repo.load();
    final made = await _sheets.create(state.email, folderId: state.folderId);
    await _repo.save(
      SheetsExportState(
        isEnabled: true,
        weekly: state.weekly,
        email: state.email,
        folderId: made.folderId,
        spreadsheetId: made.spreadsheetId,
      ),
    );
    return run();
  }

  /// Exporta ya. Devuelve el problema, o `null` si quedó bien. Con la app
  /// cerrada, [inBackground] lo apura para que quepa en el tiempo de Android.
  Future<SheetsProblem?> run({bool inBackground = false}) async {
    final state = await _repo.load();
    if (!state.isEnabled) return null;
    try {
      final work = _export();
      await (inBackground
          ? work.timeout(SheetsExportRules.backgroundTime)
          : work);
      return null;
    } on SheetsException catch (e) {
      await _failed(e.problem);
      return e.problem;
    } on TimeoutException {
      await _failed(SheetsProblem.offline);
      return SheetsProblem.offline;
    } on Object {
      // Solo se guarda el tipo de problema: nunca datos de la hoja.
      await _failed(SheetsProblem.failed);
      return SheetsProblem.failed;
    }
  }

  Future<void> _export() async {
    final state = await _repo.load();
    final id = state.spreadsheetId;
    if (id == null || !await _sheets.exists(state.email, id)) {
      throw SheetsException(SheetsProblem.sheetMissing);
    }
    final txs = await _ledger.watchTransactions().first;
    final now = _clock.now();
    final tabs = await _sheets.tabs(state.email, id);
    // Una hoja recién creada trae una pestaña vacía: sobra. Nunca se borra
    // una pestaña si ya hubo una exportación.
    final fresh =
        state.lastExportAt == null &&
        tabs.length == 1 &&
        !SheetsExportRules.ownTabs.contains(tabs.single.title);
    await _sheets.update(
      state.email,
      id,
      SheetsLayout.requests(
        tabs: tabs,
        txs: txs,
        now: now,
        replaceOthers: fresh,
      ),
    );
    await _repo.save(
      (await _repo.load()).copyWith(
        lastExportAt: now,
        lastRows: txs.length,
        failures: 0,
        lastProblem: () => null,
      ),
    );
  }

  Future<void> _failed(SheetsProblem problem) async {
    final state = await _repo.load();
    if (!state.isEnabled) return;
    await _repo.save(
      state.copyWith(failures: state.failures + 1, lastProblem: () => problem),
    );
  }

  Future<SheetsExportState> setWeekly({required bool weekly}) async {
    final next = (await _repo.load()).copyWith(weekly: weekly);
    await _repo.save(next);
    return next;
  }

  /// Deja de usar la hoja y olvida su ID; la hoja y la carpeta se quedan en
  /// el Drive. Con [revoke], además quita el acceso de Hoymoni en la cuenta de
  /// Google: no se hace si las copias en Drive lo siguen usando. Devuelve si
  /// se quitó.
  Future<bool> disconnect({required bool revoke}) async {
    final email = (await _repo.load()).email;
    await _repo.clear();
    if (!revoke || email == null) return false;
    try {
      await _access.revoke(email).timeout(const Duration(seconds: 20));
      return true;
    } on Object {
      return false;
    }
  }
}
