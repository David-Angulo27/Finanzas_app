import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/accounts/debit_card.dart';
import 'package:finanzas_app/domain/capture/capture.dart';
import 'package:finanzas_app/domain/capture/capture_inbox.dart';
import 'package:finanzas_app/domain/capture/capture_notice.dart';
import 'package:finanzas_app/domain/capture/merchant_names.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/domain/recurring/recurring.dart';
import 'package:finanzas_app/domain/reminders/notification_preferences.dart';
import 'package:flutter_test/flutter_test.dart';

Money cop(int major) => Money.major(major, 'COP');

Account account(
  String id,
  String name, {
  AccountKind kind = AccountKind.savings,
  String? digits,
}) => Account(
  id: id,
  name: name,
  kind: kind,
  currencyCode: 'COP',
  openingBalance: cop(0),
  openingDate: LocalDate(2026, 1, 1),
  lastDigits: digits,
);

const food = Category(
  id: 'food',
  name: 'Alimentación',
  kind: CategoryKind.expense,
  emoji: '🍽️',
);

DetectedTransaction detected({
  Set<CaptureSource> sources = const {CaptureSource.sms},
  DetectedType type = DetectedType.expense,
  int? amount = 45900,
  String? merchant = 'Rappi',
  String? last4 = '5678',
  CaptureConfidence confidence = CaptureConfidence.high,
}) => DetectedTransaction(
  id: 'd',
  sources: sources,
  type: type,
  amount: amount == null ? null : cop(amount),
  currencyCode: 'COP',
  merchant: merchant,
  merchantKey: merchant == null ? null : MerchantNames.normalize(merchant),
  last4: last4,
  occurredAt: DateTime(2026, 12, 9, 20, 15),
  receivedAt: DateTime(2026, 12, 9, 20, 15),
  confidence: confidence,
  layer: ExtractionLayer.template,
  status: DetectedStatus.pending,
  fingerprint: 'x',
);

RecurringRule rule(String id, String name, {int amount = 45900}) =>
    RecurringRule(
      id: id,
      type: TransactionType.expense,
      amount: cop(amount),
      accountId: 'bank',
      categoryId: 'food',
      description: name,
      frequency: RecurrenceFrequency.monthly,
      startDate: LocalDate(2026, 1, 9),
      nextDate: LocalDate(2026, 12, 9),
    );

TransactionView recorded({String? ruleId}) => TransactionView(
  id: 'tx',
  type: TransactionType.expense,
  date: LocalDate(2026, 12, 9),
  description: 'Rappi',
  recurringRuleId: ruleId,
  lines: [
    TransactionLine(
      accountId: 'bank',
      accountName: 'Ahorros',
      amount: cop(-45900),
    ),
  ],
);

void main() {
  InboxItem item(
    DetectedTransaction t, {
    List<DebitCard> debitCards = const [],
    List<RecurringRule> rules = const [],
    List<TransactionView> transactions = const [],
  }) => CaptureInbox.build(
    pending: [t],
    accounts: [
      account('bank', 'Ahorros', digits: '5678'),
      account('cash', 'Efectivo', kind: AccountKind.cash),
    ],
    debitCards: debitCards,
    categories: const [food],
    merchantRules: const [],
    recorded: transactions,
    detectedIds: const {},
    recurring: rules,
    aliases: const {},
  ).single;

  CaptureNotice? notice(
    InboxItem item, [
    NotificationPreferences prefs = const NotificationPreferences(),
  ]) => CaptureNotices.of(item, prefs);

  group('Qué dice', () {
    test('un SMS seguro: con cuenta y categoría, y se puede confirmar', () {
      final n = notice(item(detected()))!;
      expect(n.kind, CaptureNoticeKind.sms);
      expect(n.title, '📱 Gasto detectado por SMS');
      expect(n.body, r'$45.900 en Rappi · Ahorros · Alimentación');
      expect(n.canConfirm, isTrue);
    });

    test('Google Wallet sin cuenta conocida: solo se puede revisar', () {
      final n = notice(
        item(
          detected(
            sources: {CaptureSource.googleWallet},
            merchant: 'Tienda D1',
            amount: 18500,
            last4: null,
          ),
        ),
      )!;
      expect(n.kind, CaptureNoticeKind.wallet);
      expect(n.title, '💳 Pago con Google Wallet');
      expect(n.body, startsWith(r'$18.500 en Tienda D1 · '));
      expect(n.body, endsWith('Pendiente de confirmar'));
      expect(n.canConfirm, isFalse);
    });

    test('con 4 dígitos que no son de ninguna cuenta, los muestra', () {
      final n = notice(item(detected(last4: '1234')))!;
      expect(n.body, contains('Tarjeta *1234'));
      expect(n.canConfirm, isFalse);
    });

    test('un retiro dice de dónde y a dónde pasa', () {
      final n = notice(
        item(detected(type: DetectedType.withdrawal, merchant: null)),
      )!;
      expect(n.title, '📱 Retiro detectado por SMS');
      expect(n.body, r'$45.900 · Ahorros → Efectivo');
    });

    test('lo que no se leyó bien no se puede confirmar', () {
      for (final t in [
        detected(
          amount: null,
          merchant: null,
          confidence: CaptureConfidence.low,
        ),
        detected(confidence: CaptureConfidence.low),
      ]) {
        final n = notice(item(t))!;
        expect(n.kind, CaptureNoticeKind.unreadable);
        expect(n.title, '🚨 Movimiento que no pudimos leer bien');
        expect(n.canConfirm, isFalse);
      }
    });

    test('con confianza media tampoco se puede confirmar', () {
      final n = notice(item(detected(confidence: CaptureConfidence.medium)))!;
      expect(n.kind, CaptureNoticeKind.sms);
      expect(n.canConfirm, isFalse);
    });

    test('parece un recurrente', () {
      final n = notice(item(detected(), rules: [rule('r', 'Rappi')]))!;
      expect(n.kind, CaptureNoticeKind.match);
      expect(n.title, '⚠️ Posible pago de tu recurrente Rappi');
      expect(n.body, endsWith('Confírmalo para evitar duplicados.'));
      expect(n.canConfirm, isFalse);
    });

    test('parece un recurrente ya registrado, o algo anotado a mano', () {
      final again = notice(
        item(
          detected(),
          rules: [
            RecurringRule(
              id: 'r',
              type: TransactionType.expense,
              amount: cop(45900),
              accountId: 'bank',
              categoryId: 'food',
              description: 'Rappi',
              frequency: RecurrenceFrequency.monthly,
              startDate: LocalDate(2026, 1, 9),
              nextDate: LocalDate(2027, 1, 9),
            ),
          ],
          transactions: [recorded(ruleId: 'r')],
        ),
      )!;
      expect(again.title, '⚠️ Ya registraste tu recurrente Rappi');

      final twice = notice(item(detected(), transactions: [recorded()]))!;
      expect(twice.title, '⚠️ Posible duplicado');
      expect(twice.canConfirm, isFalse);
    });
  });

  group('Se respetan las preferencias', () {
    final sms = item(detected());
    final wallet = item(detected(sources: {CaptureSource.googleWallet}));
    final match = item(detected(), rules: [rule('r', 'Rappi')]);

    test('cada fuente se apaga por separado', () {
      const noSms = NotificationPreferences(sms: false);
      expect(notice(sms, noSms), isNull);
      expect(notice(wallet, noSms), isNotNull);
      const noWallet = NotificationPreferences(wallet: false);
      expect(notice(sms, noWallet), isNotNull);
      expect(notice(wallet, noWallet), isNull);
    });

    test('sin avisos de coincidencias queda el normal, sin "Confirmar"', () {
      final n = notice(match, const NotificationPreferences(matches: false))!;
      expect(n.kind, CaptureNoticeKind.sms);
      expect(n.canConfirm, isFalse);
      expect(n.body, endsWith('Pendiente de confirmar'));
    });

    test('con los de SMS apagados, una coincidencia sí se avisa', () {
      expect(
        notice(match, const NotificationPreferences(sms: false))!.kind,
        CaptureNoticeKind.match,
      );
    });
  });

  group('Recordatorio de copia', () {
    // 10 de diciembre de 2026: jueves.
    final now = DateTime(2026, 12, 10, 8);

    test('por defecto, el domingo a las 7:00 p. m.', () {
      expect(
        const NotificationPreferences().nextBackupReminder(now),
        DateTime(2026, 12, 13, 19),
      );
    });

    test('el mismo día, si la hora no ha pasado; si no, en una semana', () {
      const p = NotificationPreferences(
        backupWeekday: DateTime.thursday,
        backupMinute: 8 * 60 + 30,
      );
      expect(p.nextBackupReminder(now), DateTime(2026, 12, 10, 8, 30));
      expect(
        p.nextBackupReminder(DateTime(2026, 12, 10, 8, 30)),
        DateTime(2026, 12, 17, 8, 30),
      );
    });
  });
}
