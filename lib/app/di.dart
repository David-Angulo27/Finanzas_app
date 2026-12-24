import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../core/clock.dart';
import '../core/external_activity.dart';
import '../core/local_date.dart';
import '../core/year_month.dart';
import '../data/backup/app_paths.dart';
import '../data/backup/backup_cipher.dart';
import '../data/backup/backup_exchange.dart';
import '../data/backup/backup_restorer.dart';
import '../data/backup/backup_service.dart';
import '../data/database/app_database.dart';
import '../data/io/app_info.dart';
import '../data/io/app_shortcuts.dart';
import '../data/io/attachment_picker.dart';
import '../data/io/attachment_tools.dart';
import '../data/io/calendar_bridge.dart';
import '../data/io/capture_bridge.dart';
import '../data/io/device_ai.dart';
import '../data/io/external_links.dart';
import '../data/io/file_picker.dart';
import '../data/io/file_sharer.dart';
import '../data/io/guarded_io.dart';
import '../data/io/phone_permissions.dart';
import '../data/io/qr_reader.dart';
import '../data/io/shared_text.dart';
import '../data/io/template_download.dart';
import '../data/io/text_reader.dart';
import '../data/io/thumbnail_store.dart';
import '../data/io/widget_bridge.dart';
import '../data/notifications/drift_notification_log.dart';
import '../data/notifications/drift_notification_preferences.dart';
import '../data/notifications/local_notification_scheduler.dart';
import '../data/repositories/attachment_cleaner.dart';
import '../data/repositories/deleted_purge.dart';
import '../data/repositories/drift_account_repository.dart';
import '../data/repositories/drift_attachment_repository.dart';
import '../data/repositories/drift_budget_repository.dart';
import '../data/repositories/drift_capture_settings_repository.dart';
import '../data/repositories/drift_card_repository.dart';
import '../data/repositories/drift_category_repository.dart';
import '../data/repositories/drift_debit_card_repository.dart';
import '../data/repositories/drift_debt_repository.dart';
import '../data/repositories/drift_detected_repository.dart';
import '../data/repositories/drift_import_repository.dart';
import '../data/repositories/drift_invoice_repository.dart';
import '../data/repositories/drift_ledger_repository.dart';
import '../data/repositories/drift_loan_repository.dart';
import '../data/repositories/drift_profile_repository.dart';
import '../data/repositories/drift_rates_repository.dart';
import '../data/repositories/drift_reconciliation_repository.dart';
import '../data/repositories/drift_recurring_repository.dart';
import '../data/security/device_security.dart';
import '../data/security/secure_store.dart';
import '../data/security/security_repository.dart';
import '../domain/accounts/account.dart';
import '../domain/accounts/card_pocket.dart';
import '../domain/accounts/debit_card.dart';
import '../domain/attachments/attachment.dart';
import '../domain/attachments/attachment_storage.dart';
import '../domain/budgets/budget.dart';
import '../domain/capture/capture.dart';
import '../domain/capture/capture_settings.dart';
import '../domain/capture/device_ai.dart';
import '../domain/cards/card.dart';
import '../domain/categories/category.dart';
import '../domain/debts/debt.dart';
import '../domain/import/import_batch.dart';
import '../domain/institutions/country.dart';
import '../domain/invoices/invoice_repository.dart';
import '../domain/ledger/balance_calculator.dart';
import '../domain/ledger/transaction.dart';
import '../domain/loans/loan.dart';
import '../domain/profile/user_profile.dart';
import '../domain/rates/saved_rates.dart';
import '../domain/reconciliation/reconciliation.dart';
import '../domain/recurring/recurring.dart';
import '../domain/reminders/notification_preferences.dart';
import '../domain/reminders/reminder_planner.dart';
import 'drive_backup.dart';

/// Proveedores de infraestructura. Las pruebas los sustituyen con
/// `ProviderScope(overrides: [...])` (por ejemplo, una base de datos en memoria).

/// Rutas de la base de datos, los comprobantes y las copias. Las pruebas usan
/// carpetas temporales.
final appPathsProvider = Provider<AppPaths>((ref) => AppPaths.device);

/// `true` mientras se reemplazan o borran los datos (restaurar una copia,
/// borrar todo): la base de datos no está disponible y la app muestra solo
/// [DatabaseSuspension.message].
final databaseSuspendedProvider = NotifierProvider<DatabaseSuspension, bool>(
  DatabaseSuspension.new,
);

final class DatabaseSuspension extends Notifier<bool> {
  @override
  bool build() => false;

  /// Qué se está haciendo, para la pantalla de espera.
  String message = 'Restaurando tus datos…';

  void set({required bool suspended, String? message}) {
    if (message != null) this.message = message;
    state = suspended;
  }
}

/// La base de datos no se puede usar mientras se restaura una copia.
final class DatabaseSuspendedException implements Exception {
  const DatabaseSuspendedException();
}

/// Base de datos abierta. Al restaurar una copia, suspenderla descarta este
/// provider y todo lo que depende de él (se cancelan las consultas en vivo y
/// se cierra la base de datos) y evita que se vuelva a abrir el archivo
/// mientras se reemplaza; al reanudar, todo se reconstruye con los datos
/// nuevos.
final databaseProvider = Provider<AppDatabase>((ref) {
  if (ref.watch(databaseSuspendedProvider)) {
    throw const DatabaseSuspendedException();
  }
  final db = AppDatabase.open(ref.watch(appPathsProvider).databaseFile);
  ref.onDispose(() => unawaited(closeQuietly(db)));
  return db;
});

final clockProvider = Provider<Clock>((ref) => const SystemClock());

/// Pantallas del sistema abiertas por la app (no cuentan como salir de ella
/// para el bloqueo).
final externalActivityProvider = Provider<ExternalActivity>(
  (ref) => ExternalActivity(ref.watch(clockProvider)),
);

/// "Hoy" como fecha de calendario. Se calcula en cada uso (no se guarda en un
/// provider) para que sea correcto aunque la app siga abierta tras medianoche.
LocalDate todayOf(Ref ref) =>
    LocalDate.fromDateTime(ref.read(clockProvider).now());

extension TodayWidgetRef on WidgetRef {
  LocalDate get today => LocalDate.fromDateTime(read(clockProvider).now());
}

// ---------------------------------------------------------------- Repositorios

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => DriftProfileRepository(ref.watch(databaseProvider)),
);

final accountRepositoryProvider = Provider<AccountRepository>(
  (ref) => DriftAccountRepository(ref.watch(databaseProvider)),
);

final debitCardRepositoryProvider = Provider<DebitCardRepository>(
  (ref) => DriftDebitCardRepository(ref.watch(databaseProvider)),
);

final categoryRepositoryProvider = Provider<CategoryRepository>(
  (ref) => DriftCategoryRepository(ref.watch(databaseProvider)),
);

final ledgerRepositoryProvider = Provider<LedgerRepository>(
  (ref) => DriftLedgerRepository(ref.watch(databaseProvider)),
);

/// Facturas electrónicas de los movimientos (D102).
final invoiceRepositoryProvider = Provider<InvoiceRepository>(
  (ref) => DriftInvoiceRepository(ref.watch(databaseProvider)),
);

/// Lee el QR de una imagen o de una página de un PDF. Las pruebas lo
/// sustituyen.
final qrReaderProvider = Provider<QrReader>((ref) => const MlKitQrReader());

/// Lee el texto de un recibo o un pantallazo (D103). Las pruebas lo sustituyen.
final textReaderProvider = Provider<TextReader>(
  (ref) => const MlKitTextReader(),
);

final importRepositoryProvider = Provider<ImportRepository>(
  (ref) => DriftImportRepository(
    ref.watch(databaseProvider),
    DriftLedgerRepository(ref.watch(databaseProvider)),
  ),
);

final cardRepositoryProvider = Provider<CardRepository>(
  (ref) => DriftCardRepository(
    ref.watch(databaseProvider),
    ref.watch(ledgerRepositoryProvider),
  ),
);

final loanRepositoryProvider = Provider<LoanRepository>(
  (ref) => DriftLoanRepository(
    ref.watch(databaseProvider),
    ref.watch(ledgerRepositoryProvider),
  ),
);

/// Historial de tasas de cambio y de interés (D67).
final ratesRepositoryProvider = Provider<RatesRepository>(
  (ref) => DriftRatesRepository(ref.watch(databaseProvider)),
);

final exchangeRatesProvider = StreamProvider<List<SavedExchangeRate>>(
  (ref) => ref.watch(ratesRepositoryProvider).watchExchangeRates(),
);

final interestRatesProvider = StreamProvider<List<SavedInterestRate>>(
  (ref) => ref.watch(ratesRepositoryProvider).watchInterestRates(),
);

final reconciliationRepositoryProvider = Provider<ReconciliationRepository>(
  (ref) => DriftReconciliationRepository(
    ref.watch(databaseProvider),
    ref.watch(ledgerRepositoryProvider),
  ),
);

final debtRepositoryProvider = Provider<DebtRepository>(
  (ref) => DriftDebtRepository(
    ref.watch(databaseProvider),
    ref.watch(ledgerRepositoryProvider),
  ),
);

final budgetRepositoryProvider = Provider<BudgetRepository>(
  (ref) => DriftBudgetRepository(ref.watch(databaseProvider)),
);

final recurringRepositoryProvider = Provider<RecurringRepository>(
  (ref) => DriftRecurringRepository(
    ref.watch(databaseProvider),
    ref.watch(ledgerRepositoryProvider),
  ),
);

/// Movimientos detectados en SMS y notificaciones (D66).
final detectedRepositoryProvider = Provider<DetectedRepository>(
  (ref) => DriftDetectedRepository(
    ref.watch(databaseProvider),
    ref.watch(ledgerRepositoryProvider),
  ),
);

final captureSettingsRepositoryProvider = Provider<CaptureSettingsRepository>(
  (ref) => DriftCaptureSettingsRepository(ref.watch(databaseProvider)),
);

final notificationLogProvider = Provider<NotificationLog>(
  (ref) => DriftNotificationLog(ref.watch(databaseProvider)),
);

/// Qué notificaciones quiere el usuario.
final notificationPreferencesRepositoryProvider =
    Provider<NotificationPreferencesRepository>(
      (ref) => DriftNotificationPreferences(ref.watch(databaseProvider)),
    );

/// Notificaciones del sistema. Las pruebas lo sustituyen por uno falso.
final notificationSchedulerProvider = Provider<NotificationScheduler>(
  (ref) => LocalNotificationScheduler(),
);

/// ¿El teléfono deja a la app mostrar notificaciones? Se vuelve a mirar al
/// volver a la app.
final notificationsAllowedProvider = FutureProvider<bool>(
  (ref) => ref.watch(notificationSchedulerProvider).isAllowed(),
);

/// Los ajustes del teléfono para esta app (D72).
final phonePermissionsProvider = Provider<PhonePermissions>(
  (ref) => const SystemPhonePermissions(),
);

final externalLinksProvider = Provider<ExternalLinks>(
  (ref) => const SystemExternalLinks(),
);

/// Datos de la app instalada. Las pruebas lo sustituyen.
final appInfoProvider = Provider<AppInfo>((ref) => const SystemAppInfo());

/// La versión que se muestra al final de Ajustes. Hasta publicar en Google
/// Play es siempre 1.0.0.
final appVersionProvider = FutureProvider<String?>(
  (ref) => ref.watch(appInfoProvider).version(),
);

/// Atajos del ícono y mosaico de los ajustes rápidos (D89). Las pruebas lo
/// sustituyen.
final appShortcutsProvider = Provider<AppShortcuts>(
  (ref) => SystemAppShortcuts(ref.watch(externalActivityProvider)),
);

/// La app de calendario del teléfono, sin permisos (D86). Las pruebas lo
/// sustituyen.
final calendarBridgeProvider = Provider<CalendarBridge>(
  (ref) => SystemCalendarBridge(ref.watch(externalActivityProvider)),
);

/// En iPhone, solo desde iOS 17 (D86).
final calendarAvailableProvider = FutureProvider<bool>(
  (ref) => ref.watch(calendarBridgeProvider).isAvailable(),
);

/// Selector de archivos del sistema. Las pruebas lo sustituyen.
final filePickerProvider = Provider<FilePicker>(
  (ref) => GuardedFilePicker(
    const SystemFilePicker(),
    ref.watch(externalActivityProvider),
  ),
);

/// El widget de la pantalla de inicio (D71).
final widgetBridgeProvider = Provider<WidgetBridge>(
  (ref) => const NativeWidgetBridge(),
);

/// Notificaciones de otras apps (D66).
final captureBridgeProvider = Provider<CaptureBridge>(
  (ref) => SystemCaptureBridge(),
);

/// La IA del propio teléfono, si la trae (D66).
final deviceAiProvider = Provider<DeviceAi>((ref) => const SystemDeviceAi());

/// Formatos de mensajes nuevos (D66). Las pruebas lo sustituyen.
final templateDownloadProvider = Provider<TemplateDownload>(
  (ref) => const HttpTemplateDownload(),
);

/// Texto compartido desde otra app.
final sharedTextProvider = Provider<SharedTextInbox>(
  (ref) => const SystemSharedTextInbox(),
);

/// Cámara y selector de comprobantes. Las pruebas lo sustituyen.
final attachmentPickerProvider = Provider<AttachmentPicker>(
  (ref) => GuardedAttachmentPicker(
    const SystemAttachmentPicker(),
    ref.watch(externalActivityProvider),
  ),
);

/// Miniaturas, PDF y abrir con otra app. Las pruebas lo sustituyen.
final attachmentToolsProvider = Provider<AttachmentTools>(
  (ref) => GuardedAttachmentTools(
    const SystemAttachmentTools(),
    ref.watch(externalActivityProvider),
  ),
);

/// Carpeta de lo temporal. Las pruebas usan una propia.
final cacheDirectoryProvider = Provider<Future<Directory> Function()>(
  (ref) =>
      ref.watch(appPathsProvider).cacheDirectory ??
      () async => Directory(p.join(Directory.systemTemp.path, 'hoymoni')),
);

final thumbnailStoreProvider = Provider<ThumbnailStore>(
  (ref) => ThumbnailStore(
    ref.watch(attachmentToolsProvider),
    ref.watch(cacheDirectoryProvider),
    ref.watch(attachmentDirectoryProvider),
  ),
);

/// Carpeta de los archivos de comprobantes. Las pruebas usan una temporal.
final attachmentDirectoryProvider = Provider<AttachmentDirectory>(
  (ref) => ref.watch(appPathsProvider).attachmentsDirectory,
);

final attachmentRepositoryProvider = Provider<AttachmentRepository>(
  (ref) => DriftAttachmentRepository(
    ref.watch(databaseProvider),
    ref.watch(attachmentDirectoryProvider),
    thumbnails: ref.watch(thumbnailStoreProvider),
  ),
);

final attachmentCleanerProvider = Provider<AttachmentCleaner>(
  (ref) => AttachmentCleaner(
    ref.watch(databaseProvider),
    ref.watch(attachmentDirectoryProvider),
    ref.watch(cacheDirectoryProvider),
    ref.watch(thumbnailStoreProvider),
  ),
);

final deletedPurgeProvider = Provider<DeletedPurge>(
  (ref) => DeletedPurge(
    ref.watch(databaseProvider),
    ref.watch(attachmentDirectoryProvider),
  ),
);

/// Comprobantes de una operación.
final attachmentsProvider = StreamProvider.family<List<Attachment>, String>(
  (ref, transactionId) =>
      ref.watch(attachmentRepositoryProvider).watch(transactionId),
);

/// Todos los comprobantes del teléfono (Ajustes › Comprobantes).
final storedAttachmentsProvider = StreamProvider<List<StoredAttachment>>(
  (ref) => ref.watch(attachmentRepositoryProvider).watchAll(),
);

/// Entrega de archivos exportados. Las pruebas lo sustituyen.
final fileSharerProvider = Provider<FileSharer>(
  (ref) => GuardedFileSharer(
    const SystemFileSharer(),
    ref.watch(externalActivityProvider),
  ),
);

// ------------------------------------------------------ Copias y seguridad

/// Cifrado de las copias (D45, D56). Las pruebas usan pocas iteraciones.
final backupCipherProvider = Provider<BackupCipher>(
  (ref) => const BackupCipher(),
);

final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(
    ref.watch(databaseProvider),
    ref.watch(appPathsProvider),
    ref.watch(clockProvider),
    cipher: ref.watch(backupCipherProvider),
  ),
);

/// Lo que pesaría una copia ahora, con y sin comprobantes (D84).
final backupSizesProvider =
    FutureProvider.autoDispose<({int data, int attachments})>(
      (ref) => ref.watch(backupServiceProvider).sizes(),
    );

final backupRestorerProvider = Provider<BackupRestorer>(
  (ref) => BackupRestorer(
    ref.watch(appPathsProvider),
    currentSchemaVersion: AppDatabase.currentSchemaVersion,
    cipher: ref.watch(backupCipherProvider),
  ),
);

/// Compartir una copia o elegir una para restaurar. Las pruebas lo
/// sustituyen.
final backupExchangeProvider = Provider<BackupExchange>(
  (ref) => GuardedBackupExchange(
    const SystemBackupExchange(),
    ref.watch(externalActivityProvider),
  ),
);

/// Almacenamiento cifrado del teléfono. Las pruebas usan uno en memoria.
final secureStoreProvider = Provider<SecureStore>(
  (ref) => const FlutterSecureStore(),
);

final securityRepositoryProvider = Provider<SecurityRepository>(
  (ref) => SecurityRepository(ref.watch(secureStoreProvider)),
);

/// Fecha de la última copia creada y hasta cuándo se pospuso el
/// recordatorio. Se invalida al crear una copia o al tocar "Más tarde".
final backupReminderDatesProvider =
    FutureProvider<({DateTime? lastBackup, DateTime? snoozedUntil})>((
      ref,
    ) async {
      final security = ref.watch(securityRepositoryProvider);
      final byHand = await security.lastBackupAt();
      final drive =
          (await ref.watch(driveBackupRepositoryProvider).load()).lastSuccessAt;
      return (
        lastBackup: byHand == null || (drive?.isAfter(byHand) ?? false)
            ? drive
            : byHand,
        snoozedUntil: await security.backupReminderSnoozedUntil(),
      );
    });

/// Huella o rostro. Las pruebas lo sustituyen.
final biometricAuthProvider = Provider<BiometricAuth>(
  (ref) => LocalBiometricAuth(),
);

/// Ocultar en "recientes" y bloquear capturas. Las pruebas lo sustituyen.
final windowPrivacyProvider = Provider<WindowPrivacy>(
  (ref) => const SystemWindowPrivacy(),
);

// ------------------------------------------------------- Datos observados en vivo
// Todas las pantallas (modo aplicación y modo tabla) leen de estos streams:
// cualquier escritura en la base de datos se refleja en todas a la vez.

///
/// Sin reintentos: de él depende que la app arranque, y un error de la base
/// local no se arregla esperando. Con los reintentos de Riverpod (cada vez más
/// espaciados) la pantalla de error tardaba ~40 s y la app parecía cargar para
/// siempre.
final profileProvider = StreamProvider<UserProfile>(
  (ref) => ref.watch(profileRepositoryProvider).watch(),
  retry: noRetry,
);

/// País cuyos bancos y billeteras se proponen (D96): el de la moneda
/// principal. El selector deja elegir otro.
final homeCountryProvider = Provider<String>(
  (ref) => Countries.forCurrency(
    ref.watch(profileProvider.select((p) => p.value?.mainCurrencyCode)) ??
        'COP',
  ).code,
);

/// Para providers cuyo error debe verse de inmediato.
Duration? noRetry(int retryCount, Object error) => null;

final accountBalancesProvider = StreamProvider<List<AccountBalance>>(
  (ref) => ref.watch(accountRepositoryProvider).watchBalances(),
);

/// Tarjetas débito (activas y archivadas).
final debitCardsProvider = StreamProvider<List<DebitCard>>(
  (ref) => ref.watch(debitCardRepositoryProvider).watchAll(),
);

/// Lo disponible y el bolsillo de cada tarjeta manejada aparte de una
/// cuenta (D104).
final pocketSplitProvider = StreamProvider.family<PocketSplit, String>(
  (ref, accountId) =>
      ref.watch(debitCardRepositoryProvider).watchSplit(accountId),
);

final importBatchesProvider = StreamProvider<List<ImportBatch>>(
  (ref) => ref.watch(importRepositoryProvider).watchBatches(),
);

final categoriesProvider = StreamProvider<List<Category>>(
  (ref) => ref.watch(categoryRepositoryProvider).watchAll(),
);

final transactionsProvider = StreamProvider<List<TransactionView>>(
  (ref) => ref.watch(ledgerRepositoryProvider).watchTransactions(),
);

final cardsProvider = StreamProvider<List<CardSummary>>(
  (ref) => ref.watch(cardRepositoryProvider).watchCards(),
);

/// Préstamos del banco, los archivados al final.
final loansProvider = StreamProvider<List<Loan>>(
  (ref) => ref.watch(loanRepositoryProvider).watchLoans(),
);

/// Compras a cuotas de una tarjeta.
final installmentPlansProvider =
    StreamProvider.family<List<InstallmentPlanView>, String>(
      (ref, cardId) => ref.watch(cardRepositoryProvider).watchPlans(cardId),
    );

/// Compras a cuotas de todas las tarjetas.
final allInstallmentPlansProvider = StreamProvider<List<InstallmentPlanView>>(
  (ref) => ref.watch(cardRepositoryProvider).watchPlans(),
);

/// Personas (activas primero).
final peopleProvider = StreamProvider<List<Person>>(
  (ref) => ref.watch(debtRepositoryProvider).watchPeople(),
);

/// Deudas con personas que tienen algo registrado (pendientes y saldadas).
final debtsProvider = StreamProvider<List<Debt>>(
  (ref) => ref
      .watch(debtRepositoryProvider)
      .watchDebts()
      .map(
        (all) => [
          for (final d in all)
            if (!d.isEmpty) d,
        ],
      ),
);

/// Conciliaciones, de la más reciente a la más antigua.
final reconciliationsProvider = StreamProvider<List<Reconciliation>>(
  (ref) => ref.watch(reconciliationRepositoryProvider).watchAll(),
);

final notificationPreferencesProvider = StreamProvider<NotificationPreferences>(
  (ref) => ref.watch(notificationPreferencesRepositoryProvider).watch(),
);

final budgetsProvider = StreamProvider<List<Budget>>(
  (ref) => ref.watch(budgetRepositoryProvider).watchAll(),
);

final recurringRulesProvider = StreamProvider<List<RecurringRule>>(
  (ref) => ref.watch(recurringRepositoryProvider).watchRules(),
);

/// Estado de los presupuestos en un mes (lo gastado se deriva de los
/// movimientos en vivo).
final budgetStatusesProvider = Provider.family<List<BudgetStatus>, YearMonth>(
  (ref, month) => BudgetRules.statuses(
    budgets: ref.watch(budgetsProvider).value ?? const [],
    categories: {
      for (final c in ref.watch(categoriesProvider).value ?? const <Category>[])
        c.id: c,
    },
    transactions: ref.watch(transactionsProvider).value ?? const [],
    month: month,
  ),
);

/// Ocurrencias recurrentes vencidas que esperan confirmación.
final pendingOccurrencesProvider = Provider<List<PendingOccurrence>>(
  (ref) => RecurrenceRules.pending(
    ref.watch(recurringRulesProvider).value ?? const [],
    todayOf(ref),
  ),
);

/// Préstamos con una cuota vencida o que vence hoy.
final dueLoansProvider = Provider<List<Loan>>((ref) {
  final today = todayOf(ref);
  return [
    for (final l in LoanRules.active(
      ref.watch(loansProvider).value ?? const [],
    ))
      if (l.isDue(today)) l,
  ];
});

/// Disponible / deuda / por cobrar, por moneda.
final totalsProvider = Provider<AsyncValue<List<CurrencyTotals>>>(
  (ref) =>
      ref.watch(accountBalancesProvider).whenData(BalanceCalculator.summarize),
);
