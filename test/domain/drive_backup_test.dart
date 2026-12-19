import 'package:finanzas_app/domain/backup/drive_backup.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime(2026, 12, 19, 10);
  DriveCopy copy(int day) => DriveCopy(
    id: '$day',
    name: 'copia',
    size: 1,
    createdAt: DateTime(2026, 12, day),
  );

  test('el único permiso es el de la carpeta de la app', () {
    expect(
      DriveBackupRules.scope,
      'https://www.googleapis.com/auth/drive.appdata',
    );
  });

  test('se guardan las últimas 5', () {
    expect(
      DriveBackupRules.toDelete([for (var d = 1; d <= 5; d++) copy(d)]),
      isEmpty,
    );
    // Sin importar en qué orden lleguen.
    expect(
      [
        for (final c in DriveBackupRules.toDelete([
          for (final d in [4, 7, 1, 6, 2, 5, 3]) copy(d),
        ]))
          c.id,
      ],
      ['1', '2'],
    );
  });

  test('de fábrica: apagada, semanal y solo con Wi-Fi', () {
    const state = DriveBackupState();
    expect(state.isEnabled, isFalse);
    expect((state.frequency, state.wifiOnly), (DriveFrequency.weekly, true));
    expect(DriveBackupRules.isOverdue(state, now), isFalse);
  });

  test('está atrasada si pasó un día más de lo previsto', () {
    DriveBackupState last(DriveFrequency f, int days) => DriveBackupState(
      isEnabled: true,
      frequency: f,
      lastSuccessAt: now.subtract(Duration(days: days)),
    );
    for (final (frequency, days, late) in [
      (DriveFrequency.weekly, 8, false),
      (DriveFrequency.weekly, 9, true),
      (DriveFrequency.daily, 2, false),
      (DriveFrequency.daily, 3, true),
    ]) {
      final state = last(frequency, days);
      expect(DriveBackupRules.isOverdue(state, now), late);
      expect(DriveBackupRules.isCovered(state, now), !late);
    }
    expect(
      DriveBackupRules.isOverdue(const DriveBackupState(isEnabled: true), now),
      isTrue,
    );
  });

  test('avisa a la tercera falla, o enseguida si necesita a la persona', () {
    bool warns(int failures, DriveProblem problem, {bool on = true}) =>
        DriveBackupState(
          isEnabled: on,
          failures: failures,
          lastProblem: problem,
        ).needsAttention;
    expect(warns(2, DriveProblem.offline), isFalse);
    expect(warns(3, DriveProblem.offline), isTrue);
    expect(warns(3, DriveProblem.offline, on: false), isFalse);
    expect(warns(1, DriveProblem.notAllowed), isTrue);
    expect(warns(1, DriveProblem.storageFull), isTrue);
  });
}
