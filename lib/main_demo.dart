// Modo demo para las capturas de la tienda (D63):
//   flutter run -t lib/main_demo.dart
//
// Entidades ficticias, todo en memoria: no abre los datos reales del teléfono
// ni la cuenta de Google. La app publicada se compila desde `main.dart`, que
// no importa nada de esto, y además aquí no arranca en versión release.
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'app/account.dart';
import 'app/app.dart';
import 'app/di.dart';
import 'core/local_date.dart';
import 'data/account/auth_service.dart';
import 'data/backup/app_paths.dart';
import 'data/database/app_database.dart';
import 'data/security/secure_store.dart';
import 'dev/demo_data.dart';
import 'domain/account/account.dart';
import 'domain/reminders/reminder_planner.dart';

Future<void> main() async {
  if (kReleaseMode) throw StateError('El modo demo es solo para desarrollo.');
  WidgetsFlutterBinding.ensureInitialized();

  final db = AppDatabase(NativeDatabase.memory());
  await seedDemoData(db, today: LocalDate.fromDateTime(DateTime.now()));

  // Aun así "Borrar todos mis datos" o una copia tocarían archivos: aquí son
  // de una carpeta temporal.
  final temp = Directory.systemTemp.createTempSync('hoymoni_demo');
  Future<Directory> folder(String name) async =>
      Directory('${temp.path}/$name').create();

  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(
          AppPaths(
            databaseFile: () async => File('${temp.path}/demo.sqlite'),
            attachmentsDirectory: () => folder('comprobantes'),
            workDirectory: () => folder('copias'),
            exportDirectory: () => folder('salida'),
          ),
        ),
        secureStoreProvider.overrideWithValue(
          MemorySecureStore({AccountRepository.key: AccountMode.local.name}),
        ),
        authServiceProvider.overrideWithValue(const _NoAccount()),
        notificationSchedulerProvider.overrideWithValue(
          const _NoNotifications(),
        ),
      ],
      child: const FinanzasApp(),
    ),
  );
}

final class _NoAccount implements AuthService {
  const _NoAccount();

  @override
  Stream<AccountUser?> sessionChanges() => Stream.value(null);

  @override
  Future<AccountUser> signInWithGoogle() =>
      throw const AuthException(AuthErrorKind.cancelled);

  @override
  Future<void> signOut() async {}

  @override
  Future<void> deleteAccount() async {}
}

final class _NoNotifications implements NotificationScheduler {
  const _NoNotifications();

  @override
  Future<bool> requestPermission() async => false;

  @override
  Future<bool> isAllowed() async => true;

  @override
  Future<void> openSettings() async {}

  @override
  Stream<ReminderTarget> get taps => const Stream.empty();

  @override
  Future<void> replaceScheduled(List<Reminder> reminders) async {}

  @override
  Future<void> showNow(OneTimeAlert alert) async {}

  @override
  Future<void> cancelScheduled() async {}
}
