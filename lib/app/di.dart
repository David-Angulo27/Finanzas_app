import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/clock.dart';
import '../core/local_date.dart';
import '../data/backup/backup_service.dart';
import '../data/database/app_database.dart';
import '../data/repositories/drift_account_repository.dart';
import '../data/repositories/drift_card_repository.dart';
import '../data/repositories/drift_category_repository.dart';
import '../data/repositories/drift_ledger_repository.dart';
import '../data/repositories/drift_profile_repository.dart';
import '../domain/accounts/account.dart';
import '../domain/cards/card.dart';
import '../domain/categories/category.dart';
import '../domain/ledger/balance_calculator.dart';
import '../domain/ledger/transaction.dart';
import '../domain/profile/user_profile.dart';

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

final categoryRepositoryProvider = Provider<CategoryRepository>(
  (ref) => DriftCategoryRepository(ref.watch(databaseProvider)),
);

final ledgerRepositoryProvider = Provider<LedgerRepository>(
  (ref) => DriftLedgerRepository(ref.watch(databaseProvider)),
);

final cardRepositoryProvider = Provider<CardRepository>(
  (ref) => DriftCardRepository(
    ref.watch(databaseProvider),
    ref.watch(ledgerRepositoryProvider),
  ),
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

/// Disponible / deuda / por cobrar, por moneda.
final totalsProvider = Provider<AsyncValue<List<CurrencyTotals>>>(
  (ref) =>
      ref.watch(accountBalancesProvider).whenData(BalanceCalculator.summarize),
);
