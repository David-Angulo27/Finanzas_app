import 'package:finanzas_app/app/drive_backup.dart';
import 'package:finanzas_app/app/router.dart';
import 'package:finanzas_app/app/sheets_export.dart';
import 'package:finanzas_app/domain/backup/drive_backup.dart';
import 'package:finanzas_app/domain/reminders/reminder_planner.dart';
import 'package:finanzas_app/domain/sheets/sheets_export.dart';
import 'package:flutter_test/flutter_test.dart';

/// Regla del usuario: cada aviso, al tocarlo, abre el lugar donde está lo que
/// hay que revisar o cambiar; si no se puede, la pestaña más cercana.
void main() {
  String open(String? payload) => reminderRoute(ReminderTarget.decode(payload));

  test('cada destino abre su pantalla', () {
    expect(open('recurring'), Routes.recurring);
    expect(open('card:visa-1'), Routes.card('visa-1'));
    expect(open('loan:auto_2'), Routes.loan('auto_2'));
    expect(open('budgets'), Routes.budgets);
    expect(open('backups'), Routes.backups);
    expect(open('sheets'), Routes.sheets);
    expect(open('home'), Routes.home);
  });

  test('lo que viaja en el aviso se lee igual', () {
    for (final target in [
      const ReminderTarget(ReminderPlace.recurring),
      const ReminderTarget(ReminderPlace.card, 'a1b2-c3'),
      const ReminderTarget(ReminderPlace.loan, 'prestamo_9'),
      const ReminderTarget(ReminderPlace.sheets),
    ]) {
      expect(ReminderTarget.decode(target.encode()), target);
    }
  });

  test('la hoja de Google Sheets que falla abre Google Sheets', () {
    final alert = sheetsExportAlert(
      const SheetsExportState(lastProblem: SheetsProblem.sheetMissing),
    );
    expect(reminderRoute(alert.target), Routes.sheets);
    expect(alert.kind, ReminderKind.sheets, reason: 'no va como presupuesto');
  });

  test('las copias en Drive que fallan abren Copias de seguridad', () {
    final alert = driveBackupAlert(const DriveBackupState());
    expect(reminderRoute(alert.target), Routes.backups);
    expect(alert.kind, ReminderKind.backup);
  });

  test(
    'los avisos ya programados por la versión anterior siguen sirviendo',
    () {
      expect(open('recurring'), Routes.recurring);
      expect(open('backup'), Routes.backups);
      expect(open('budget'), Routes.budgets);
      // Sin saber qué tarjeta era: la lista de cuentas.
      expect(open('card'), Routes.accounts);
    },
  );

  test('lo que no se entiende abre Inicio y nunca cambia la ruta', () {
    expect(open(null), Routes.home);
    expect(open(''), Routes.home);
    expect(open('otra-cosa'), Routes.home);
    expect(open('card:../ajustes'), Routes.accounts);
    expect(open('loan:a?b=c'), Routes.accounts);
    expect(open('loan:'), Routes.accounts);
  });
}
