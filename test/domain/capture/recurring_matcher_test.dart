import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/merchant_names.dart';
import 'package:finanzas_app/domain/capture/recurring_matcher.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');
LocalDate dec(int day) => LocalDate(2026, 12, day);

RecurringRule rule({
  String id = 'netflix',
  String description = 'Netflix',
  int amount = 44900,
  String currency = 'COP',
  LocalDate? next,
  LocalDate? end,
  TransactionType type = TransactionType.expense,
  RecurrenceFrequency frequency = RecurrenceFrequency.monthly,
  bool paused = false,
  bool automatic = false,
}) => RecurringRule(
  id: id,
  type: type,
  amount: Money.major(amount, currency),
  accountId: 'card',
  categoryId: 'fun',
  description: description,
  frequency: frequency,
  startDate: LocalDate(2026, 1, next?.day ?? 12),
  nextDate: next ?? dec(12),
  endDate: end,
  isPaused: paused,
  isAutomatic: automatic,
);

DetectedTransaction detected({
  int? amount = 44900,
  String? merchant = 'NETFLIX.COM',
  int day = 12,
  DetectedType type = DetectedType.expense,
  Set<String> dismissed = const {},
}) => DetectedTransaction(
  id: 'd',
  sources: const {CaptureSource.sms},
  type: type,
  amount: amount == null ? null : cop(amount),
  currencyCode: 'COP',
  merchant: merchant,
  merchantKey: merchant == null ? null : MerchantNames.normalize(merchant),
  occurredAt: DateTime(2026, 12, day, 23, 50),
  receivedAt: DateTime(2026, 12, day, 23, 50),
  confidence: CaptureConfidence.high,
  layer: ExtractionLayer.template,
  status: DetectedStatus.pending,
  fingerprint: 'x',
  dismissedRuleIds: dismissed,
);

TransactionView paid({
  int amount = 44900,
  LocalDate? date,
  String ruleId = 'netflix',
}) => TransactionView(
  id: 'tx',
  type: TransactionType.expense,
  date: date ?? dec(12),
  description: 'Netflix',
  recurringRuleId: ruleId,
  lines: [
    TransactionLine(
      accountId: 'card',
      accountName: 'card',
      amount: cop(-amount),
    ),
  ],
);

void main() {
  List<RecurringMatch> find(
    DetectedTransaction t, {
    List<RecurringRule>? rules,
    Map<String, Set<String>> aliases = const {},
    List<TransactionView> transactions = const [],
    RecurringTolerance tolerance = const RecurringTolerance(),
    String? accountId,
  }) => RecurringMatcher.find(
    t,
    rules: rules ?? [rule()],
    aliases: aliases,
    transactions: transactions,
    tolerance: tolerance,
    accountId: accountId,
  );

  test('mismo nombre, importe y fecha', () {
    final match = find(detected()).single;
    expect(match.rule.id, 'netflix');
    expect(match.date, dec(12));
    expect(match.score, 100);
    expect(match.sameName, isTrue);
    expect(match.isPaid, isFalse);
    expect(match.differenceFrom(cop(44900)), null);
  });

  test('la fecha puede variar hasta 5 días, o lo que se elija', () {
    for (final (day, matches) in [
      (6, false),
      (7, true),
      (17, true),
      (18, false),
    ]) {
      expect(find(detected(day: day)), hasLength(matches ? 1 : 0));
    }
    const exact = RecurringTolerance(days: 0);
    expect(find(detected(), tolerance: exact), hasLength(1));
    expect(find(detected(day: 13), tolerance: exact), isEmpty);
    const wide = RecurringTolerance(days: 10);
    expect(find(detected(day: 22), tolerance: wide), hasLength(1));
  });

  test('con el mismo nombre, el importe puede cambiar pero no tanto', () {
    final match = find(detected(amount: 54900)).single;
    expect(match.differenceFrom(cop(54900)), cop(10000));
    expect(find(detected(amount: 22450)), hasLength(1));
    expect(find(detected(amount: 89800)), hasLength(1));
    for (final far in [22449, 89801, 450000]) {
      expect(find(detected(amount: far)), isEmpty, reason: '$far');
    }
    // Sin importe leído basta el nombre.
    expect(find(detected(amount: null)), hasLength(1));
    expect(find(detected(amount: null, merchant: null)), isEmpty);
  });

  test('con otro nombre, el importe y la fecha casi exactos', () {
    final match = find(detected(merchant: 'NFLX')).single;
    expect(match.sameName, isFalse);
    expect(find(detected(merchant: 'NFLX', day: 16)), isEmpty);
    expect(find(detected(merchant: 'NFLX', amount: 46000)), isEmpty);
    expect(find(detected(merchant: 'NFLX', amount: 60000)), isEmpty);
    // La misma cuenta ayuda.
    expect(
      find(detected(merchant: 'NFLX', amount: 46000), accountId: 'card'),
      hasLength(1),
    );
    // Si el mensaje no dice el comercio, se exige menos.
    expect(find(detected(merchant: null, amount: 46000)), hasLength(1));
    const strict = RecurringTolerance(percent: 0);
    expect(
      find(detected(merchant: null, amount: 46000), tolerance: strict),
      isEmpty,
    );
  });

  test('un alias vale como el nombre', () {
    final match = find(
      detected(merchant: 'NFLX', day: 16),
      aliases: const {
        'netflix': {'nflx'},
      },
    ).single;
    expect(match.sameName, isTrue);
  });

  test('"No, es otro": no se vuelve a sugerir', () {
    expect(find(detected(dismissed: {'netflix'})), isEmpty);
    expect(find(detected(dismissed: {'otro'})), hasLength(1));
  });

  test('varios candidatos, del más parecido al menos', () {
    final matches = find(
      detected(amount: 44900),
      rules: [
        rule(id: 'gym', description: 'Gimnasio'),
        rule(),
      ],
    );
    expect([for (final m in matches) m.rule.id], ['netflix', 'gym']);
  });

  test('solo lo que está activo, del mismo tipo y moneda', () {
    for (final other in [
      rule(paused: true),
      rule(end: dec(11)),
      rule(type: TransactionType.income),
      rule(type: TransactionType.transfer),
      rule(currency: 'USD'),
    ]) {
      expect(find(detected(), rules: [other]), isEmpty);
    }
    for (final type in [DetectedType.withdrawal, DetectedType.cardPayment]) {
      expect(find(detected(type: type)), isEmpty);
    }
    // Un automático también: si el cobro llega antes, así no se repite.
    expect(
      find(detected(day: 10), rules: [rule(automatic: true)]),
      hasLength(1),
    );
    final salary = rule(
      type: TransactionType.income,
      description: 'Salario',
      amount: 3000000,
    );
    expect(
      find(
        detected(type: DetectedType.income, amount: 3000000, merchant: null),
        rules: [salary],
      ),
      hasLength(1),
    );
  });

  test('si hay pagos anteriores por confirmar, lo dice', () {
    final match = find(
      detected(),
      rules: [rule(next: LocalDate(2026, 10, 12))],
    ).single;
    expect(match.date, dec(12));
    expect(match.earlierPending, 2);
    // Abandonado hace años: no se traba.
    expect(
      find(
        detected(),
        rules: [
          rule(
            next: LocalDate(1990, 1, 1),
            frequency: RecurrenceFrequency.weekly,
          ),
        ],
      ),
      isEmpty,
    );
  });

  test('uno semanal no confunde una semana con otra', () {
    final weekly = rule(next: dec(8), frequency: RecurrenceFrequency.weekly);
    expect(find(detected(day: 11), rules: [weekly]).single.date, dec(8));
    expect(find(detected(day: 12), rules: [weekly]).single.date, dec(15));
  });

  test('si el de ese periodo ya se registró, avisa', () {
    final next = [rule(next: LocalDate(2027, 1, 12))];
    final match = find(detected(), rules: next, transactions: [paid()]).single;
    expect(match.isPaid, isTrue);
    expect(match.recorded!.id, 'tx');

    expect(find(detected(), rules: next), isEmpty);
    for (final other in [
      paid(date: dec(1)),
      paid(ruleId: 'otro'),
      // Otro pedido en el mismo sitio no es la suscripción.
      paid(amount: 30000),
    ]) {
      expect(find(detected(), rules: next, transactions: [other]), isEmpty);
    }
    // El del mes pasado no impide sugerir el de este.
    expect(
      find(
        detected(),
        transactions: [paid(date: LocalDate(2026, 11, 12))],
      ).single.isPaid,
      isFalse,
    );
  });

  test('se registra en la cuenta que dice el mensaje, si sirve', () {
    Account account(AccountKind kind, [String currency = 'COP']) => Account(
      id: 'a',
      name: 'a',
      kind: kind,
      currencyCode: currency,
      openingBalance: Money.zero(currency),
      openingDate: dec(1),
    );
    final card = account(AccountKind.creditCard);
    expect(RecurringMatcher.payingAccount(detected(), card), card);
    expect(RecurringMatcher.payingAccount(detected(), null), null);
    expect(
      RecurringMatcher.payingAccount(
        detected(),
        account(AccountKind.savings, 'USD'),
      ),
      null,
    );
    expect(
      RecurringMatcher.payingAccount(detected(type: DetectedType.income), card),
      null,
    );
  });
}
