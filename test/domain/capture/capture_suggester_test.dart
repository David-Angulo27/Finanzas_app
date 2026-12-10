import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/accounts/debit_card.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/capture_settings.dart';
import 'package:finanzas_app/domain/capture/capture_suggester.dart';
import 'package:finanzas_app/domain/capture/merchant_catalog.dart';
import 'package:finanzas_app/domain/capture/merchant_names.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:flutter_test/flutter_test.dart';

final at = DateTime(2026, 12, 9, 20, 15);

Account account(
  String id,
  AccountKind kind, {
  String? digits,
  bool archived = false,
  String currency = 'COP',
}) => Account(
  id: id,
  name: id,
  kind: kind,
  currencyCode: currency,
  openingBalance: Money.zero(currency),
  openingDate: LocalDate(2026, 1, 1),
  lastDigits: digits,
  isArchived: archived,
);

Category category(String id, String name, [CategoryKind? kind]) => Category(
  id: id,
  name: name,
  kind: kind ?? CategoryKind.expense,
  emoji: '•',
);

DetectedTransaction detected({
  DetectedType type = DetectedType.expense,
  Money? amount,
  String? merchant = 'RAPPI*REST',
  String? last4 = '1234',
}) => DetectedTransaction(
  id: 'd',
  sources: const {CaptureSource.sms},
  type: type,
  amount: amount ?? Money.major(45900, 'COP'),
  currencyCode: 'COP',
  merchant: merchant,
  merchantKey: merchant == null ? null : MerchantNames.normalize(merchant),
  last4: last4,
  occurredAt: at,
  receivedAt: at,
  confidence: CaptureConfidence.high,
  layer: ExtractionLayer.template,
  status: DetectedStatus.pending,
  fingerprint: 'x',
);

void main() {
  final cash = account('cash', AccountKind.cash);
  final bank = account('bank', AccountKind.savings, digits: '5678');
  final card = account('card', AccountKind.creditCard, digits: '1234');
  const debit = DebitCard(
    id: 'debit',
    accountId: 'bank',
    name: 'Débito',
    lastDigits: '9999',
  );
  final food = category('food', 'Alimentación');
  final fun = category('fun', 'Entretenimiento');
  final work = category('work', 'Trabajo', CategoryKind.income);

  CaptureSuggestion suggest(
    DetectedTransaction t, {
    List<Account>? accounts,
    List<MerchantRule> rules = const [],
    Map<String, String> ai = const {},
  }) => CaptureSuggester.suggest(
    t,
    accounts: accounts ?? [cash, bank, card],
    debitCards: const [debit],
    categories: [food, fun, work],
    rules: rules,
    aiCategories: ai,
  );

  test('la cuenta sale de los últimos 4 dígitos', () {
    expect(suggest(detected()).account?.id, 'card');
    expect(suggest(detected(last4: '5678')).account?.id, 'bank');
    final byCard = suggest(detected(last4: '9999'));
    expect((byCard.account?.id, byCard.debitCard?.id), ('bank', 'debit'));
    for (final last4 in ['0000', null]) {
      final s = suggest(detected(last4: last4));
      expect(s.account, null, reason: '$last4');
      expect(s.draft, null, reason: 'sin cuenta no se puede confirmar');
    }
    // Dos con los mismos dígitos: no se adivina. Archivada: no cuenta.
    final twin = account('twin', AccountKind.bank, digits: '1234');
    expect(suggest(detected(), accounts: [card, twin]).account, null);
    final old = account(
      'old',
      AccountKind.bank,
      digits: '1234',
      archived: true,
    );
    expect(suggest(detected(), accounts: [card, old]).account?.id, 'card');
  });

  test('la categoría: primero lo aprendido, luego el comercio conocido', () {
    expect(suggest(detected()).category?.id, 'food');
    expect(suggest(detected(merchant: 'NETFLIX.COM')).category?.id, 'fun');
    expect(suggest(detected(merchant: 'FERRETERIA X')).category, null);
    expect(suggest(detected(merchant: null)).category, null);

    const rule = MerchantRule(
      merchantKey: 'rappi',
      name: 'Rappi',
      categoryId: 'fun',
      accountId: 'bank',
    );
    expect(suggest(detected(), rules: const [rule]).category?.id, 'fun');
    // La cuenta aprendida solo vale si los dígitos no dicen otra.
    expect(suggest(detected(), rules: const [rule]).account?.id, 'card');
    expect(
      suggest(detected(last4: null), rules: const [rule]).account?.id,
      'bank',
    );

    // La IA del teléfono, solo si nadie más la sabe.
    const ai = {'rappi': 'fun', 'ferreteria x': 'fun', 'cine x': 'work'};
    expect(suggest(detected(), ai: ai).category?.id, 'food');
    expect(
      suggest(detected(merchant: 'FERRETERIA X'), ai: ai).category?.id,
      'fun',
    );
    expect(suggest(detected(merchant: 'CINE X'), ai: ai).category, null);
  });

  test('comercios comunes', () {
    for (final (raw, category) in [
      ('UBER *TRIP', 'Transporte'),
      ('UBER EATS', 'Alimentación'),
      ('TIENDA D1 SUBA', 'Alimentación'),
      ('SPOTIFYCO', 'Entretenimiento'),
      ('MERCADOLIBRE COLOMBIA', 'Compras'),
      ('CLARO MOVIL', 'Servicios'),
      ('FARMATODO 12', 'Salud'),
      ('JUAN PEREZ', null),
    ]) {
      expect(
        MerchantCatalog.categoryOf(MerchantNames.normalize(raw)),
        category,
        reason: raw,
      );
    }
    // Sugiere solo categorías que la app trae.
    final names = {for (final (name, _) in DefaultCategories.expense) name};
    for (final merchant in [
      'uber',
      'd1',
      'claro',
      'netflix',
      'zara',
      'udemy',
    ]) {
      expect(names, contains(MerchantCatalog.categoryOf(merchant)));
    }
  });

  test('el gasto listo lleva cuenta, categoría, fecha y comercio', () {
    final draft = suggest(detected()).draft! as ExpenseDraft;
    expect(draft.amount, Money.major(45900, 'COP'));
    expect(draft.accountId, 'card');
    expect(draft.categoryId, 'food');
    expect(draft.date, LocalDate(2026, 12, 9));
    expect(draft.description, 'RAPPI*REST');
    expect(draft.installments, 1);
  });

  test('un retiro pasa a efectivo: no es un gasto', () {
    final draft =
        suggest(detected(type: DetectedType.withdrawal, last4: '5678')).draft!
            as TransferDraft;
    expect((draft.fromAccountId, draft.toAccountId), ('bank', 'cash'));
    // Con dos cuentas de efectivo, o un avance de tarjeta, hay que elegir.
    expect(
      suggest(
        detected(type: DetectedType.withdrawal, last4: '5678'),
        accounts: [cash, account('cash2', AccountKind.cash), bank],
      ).draft,
      null,
    );
    expect(suggest(detected(type: DetectedType.withdrawal)).draft, null);
  });

  test('no se puede confirmar directo si falta algo', () {
    expect(suggest(detected(type: DetectedType.cardPayment)).draft, null);
    expect(suggest(detected(type: DetectedType.income)).draft, null);
    expect(suggest(detected(merchant: 'FERRETERIA X')).draft, null);
    expect(
      suggest(detected(amount: Money.major(10, 'USD'))).draft,
      null,
      reason: 'otra moneda: hay que convertirla a mano',
    );
  });

  test('4 dígitos, nunca el número completo', () {
    expect(cleanLastDigits(' 1234 '), '1234');
    expect(cleanLastDigits(''), null);
    expect(cleanLastDigits(null), null);
    for (final bad in ['123', '12345', '4111111111111111', '12a4']) {
      expect(() => cleanLastDigits(bad), throwsA(isA<DomainException>()));
    }
  });

  test('"Nuevo" dura 7 días o hasta abrir la bandeja', () {
    const fresh = CapturePreferences();
    expect(fresh.showsNewLabel(at), isTrue);
    final seen = CapturePreferences(inboxFirstSeenAt: at);
    expect(seen.showsNewLabel(at.add(const Duration(days: 6))), isTrue);
    expect(seen.showsNewLabel(at.add(const Duration(days: 8))), isFalse);
    final opened = CapturePreferences(inboxFirstSeenAt: at, inboxOpenedAt: at);
    expect(opened.showsNewLabel(at), isFalse);
  });
}
