import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/clock.dart';
import '../core/local_date.dart';
import '../core/year_month.dart';
import '../data/backup/backup_service.dart';
import '../data/database/app_database.dart';
import '../data/io/attachment_picker.dart';
import '../data/io/file_picker.dart';
import '../data/io/file_sharer.dart';
import '../data/notifications/drift_notification_log.dart';
import '../data/notifications/local_notification_scheduler.dart';
import '../data/repositories/drift_account_repository.dart';
import '../data/repositories/drift_attachment_repository.dart';
import '../data/repositories/drift_budget_repository.dart';
import '../data/repositories/drift_card_repository.dart';
import '../data/repositories/drift_category_repository.dart';
import '../data/repositories/drift_debit_card_repository.dart';
import '../data/repositories/drift_debt_repository.dart';
import '../data/repositories/drift_import_repository.dart';
import '../data/repositories/drift_ledger_repository.dart';
import '../data/repositories/drift_profile_repository.dart';
import '../data/repositories/drift_reconciliation_repository.dart';
import '../data/repositories/drift_recurring_repository.dart';
import '../domain/accounts/account.dart';
import '../domain/accounts/debit_card.dart';
import '../domain/attachments/attachment.dart';
import '../domain/budgets/budget.dart';
import '../domain/cards/card.dart';
import '../domain/categories/category.dart';
import '../domain/debts/debt.dart';
import '../domain/import/import_batch.dart';
import '../domain/ledger/balance_calculator.dart';
import '../domain/ledger/transaction.dart';
import '../domain/profile/user_profile.dart';
import '../domain/reconciliation/reconciliation.dart';
import '../domain/recurring/recurring.dart';
import '../domain/reminders/reminder_planner.dart';

/// Proveedores de infraestructura. Las pruebas los sustituyen con
/// `ProviderScope(overrides: [...])` (por ejemplo, una base de datos en memoria).

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.open();
  ref.onDispose(db.close);
  return db;
});

final clockProvider = Provider<Clock>((ref) => const SystemClock());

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

final notificationLogProvider = Provider<NotificationLog>(
  (ref) => DriftNotificationLog(ref.watch(databaseProvider)),
);

/// Notificaciones del sistema. Las pruebas lo sustituyen por uno falso.
final notificationSchedulerProvider = Provider<NotificationScheduler>(
  (ref) => LocalNotificationScheduler(),
);

/// Selector de archivos del sistema. Las pruebas lo sustituyen.
final filePickerProvider = Provider<FilePicker>(
  (ref) => const SystemFilePicker(),
);

/// Cámara y selector de comprobantes. Las pruebas lo sustituyen.
final attachmentPickerProvider = Provider<AttachmentPicker>(
  (ref) => const SystemAttachmentPicker(),
);

/// Carpeta de los archivos de comprobantes. Las pruebas usan una temporal.
final attachmentDirectoryProvider = Provider<AttachmentDirectory>(
  (ref) => defaultAttachmentDirectory,
);

final attachmentRepositoryProvider = Provider<AttachmentRepository>(
  (ref) => DriftAttachmentRepository(
    ref.watch(databaseProvider),
    ref.watch(attachmentDirectoryProvider),
  ),
);

/// Comprobantes de una operación.
final attachmentsProvider = StreamProvider.family<List<Attachment>, String>(
  (ref, transactionId) =>
      ref.watch(attachmentRepositoryProvider).watch(transactionId),
);

/// Entrega de archivos exportados. Las pruebas lo sustituyen.
final fileSharerProvider = Provider<FileSharer>(
  (ref) => const SystemFileSharer(),
);

final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(ref.watch(databaseProvider), ref.watch(clockProvider)),
);

// ------------------------------------------------------- Datos observados en vivo
// Todas las pantallas (modo aplicación y modo tabla) leen de estos streams:
// cualquier escritura en la base de datos se refleja en todas a la vez.

final profileProvider = StreamProvider<UserProfile>(
  (ref) => ref.watch(profileRepositoryProvider).watch(),
);

final accountBalancesProvider = StreamProvider<List<AccountBalance>>(
  (ref) => ref.watch(accountRepositoryProvider).watchBalances(),
);

/// Tarjetas débito (activas y archivadas).
final debitCardsProvider = StreamProvider<List<DebitCard>>(
  (ref) => ref.watch(debitCardRepositoryProvider).watchAll(),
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

/// Compras a cuotas de una tarjeta.
final installmentPlansProvider =
    StreamProvider.family<List<InstallmentPlanView>, String>(
      (ref, cardId) => ref.watch(cardRepositoryProvider).watchPlans(cardId),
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

/// Disponible / deuda / por cobrar, por moneda.
final totalsProvider = Provider<AsyncValue<List<CurrencyTotals>>>(
  (ref) =>
      ref.watch(accountBalancesProvider).whenData(BalanceCalculator.summarize),
);
