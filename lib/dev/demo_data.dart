import '../core/local_date.dart';
import '../core/money/money.dart';
import '../data/database/app_database.dart';
import '../data/repositories/drift_account_repository.dart';
import '../data/repositories/drift_budget_repository.dart';
import '../data/repositories/drift_card_repository.dart';
import '../data/repositories/drift_category_repository.dart';
import '../data/repositories/drift_ledger_repository.dart';
import '../data/repositories/drift_profile_repository.dart';
import '../domain/accounts/account.dart';
import '../domain/budgets/budget.dart';
import '../domain/cards/card.dart';
import '../domain/institutions/account_look.dart';
import '../domain/institutions/institution.dart';
import '../domain/institutions/institution_detector.dart';
import '../domain/ledger/transaction.dart';

/// Datos inventados con entidades FICTICIAS, para las capturas de la tienda
/// (D63). Solo lo importa `main_demo.dart`: no llega a la app publicada.
Future<void> seedDemoData(AppDatabase db, {required LocalDate today}) async {
  final accounts = DriftAccountRepository(db);
  final ledger = DriftLedgerRepository(db);
  final cards = DriftCardRepository(db, ledger);
  final start = today.addDays(-100);

  Money cop(int amount) => Money.major(amount, 'COP');

  AccountLook look(String name, LookColor color, {CardNetwork? network}) =>
      AccountLook(
        initials: initialsOf(name),
        color: color,
        network: network,
        institutionManual: true,
        colorManual: true,
      );

  Future<String> account(
    String name,
    AccountKind kind,
    LookColor color,
    int opening,
  ) => accounts.create(
    AccountInput(
      name: name,
      kind: kind,
      currencyCode: 'COP',
      openingBalance: cop(opening),
      openingDate: start,
      look: look(name, color),
    ),
  );

  Future<String> card(
    String name,
    LookColor color, {
    required int limit,
    required int debt,
  }) => cards.create(
    CardInput(
      name: name,
      currencyCode: 'COP',
      creditLimit: cop(limit),
      currentDebt: cop(debt),
      openingDate: start,
      statementDay: 30,
      dueDay: 15,
      look: look(name, color, network: CardNetwork.other),
    ),
  );

  final bank = await account(
    'Banco Aurora',
    AccountKind.savings,
    LookColor.marino,
    2400000,
  );
  final wallet = await account(
    'Billetera Kora',
    AccountKind.wallet,
    LookColor.turquesa,
    1380000,
  );
  final credit = await card(
    'Banco Ríos',
    LookColor.violeta,
    limit: 5000000,
    debt: 420000,
  );
  await card('Banco Nimbo', LookColor.noche, limit: 3000000, debt: 0);

  final categories = {
    for (final c in await DriftCategoryRepository(db).watchAll().first)
      c.name: c.id,
  };
  Future<void> income(int daysAgo, int amount, String description) =>
      ledger.record(
        IncomeDraft(
          date: today.addDays(-daysAgo),
          amount: cop(amount),
          accountId: bank,
          categoryId: categories['Trabajo']!,
          description: description,
        ),
      );
  Future<void> expense(
    int daysAgo,
    int amount,
    String category,
    String description,
    String account, [
    int installments = 1,
  ]) => ledger.record(
    ExpenseDraft(
      date: today.addDays(-daysAgo),
      amount: cop(amount),
      accountId: account,
      categoryId: categories[category]!,
      description: description,
      installments: installments,
    ),
  );

  await income(64, 2900000, 'Salario');
  await income(34, 2900000, 'Salario');
  await income(4, 3100000, 'Salario');
  await expense(60, 540000, 'Alimentación', 'Mercado', bank);
  await expense(52, 180000, 'Entretenimiento', 'Concierto', wallet);
  await expense(33, 610000, 'Alimentación', 'Mercado', bank);
  await expense(29, 240000, 'Compras', 'Zapatos', wallet);
  await expense(5, 320000, 'Alimentación', 'Mercado', bank);
  await expense(4, 64000, 'Transporte', 'Tarjeta del bus', wallet);
  await expense(3, 480000, 'Compras', 'Audífonos', credit, 6);
  await expense(2, 45000, 'Entretenimiento', 'Cine', wallet);
  await expense(1, 78000, 'Salud', 'Farmacia', wallet);
  await expense(0, 23500, 'Alimentación', 'Almuerzo', wallet);

  await DriftBudgetRepository(db).create(
    BudgetInput(categoryId: categories['Alimentación']!, limit: cop(800000)),
  );
  await DriftProfileRepository(db).completeOnboarding(displayName: 'Ana');
}
