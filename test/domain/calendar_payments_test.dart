import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/cards/card.dart';
import 'package:finanzas_app/domain/cards/installment_terms.dart';
import 'package:finanzas_app/domain/loans/loan.dart';
import 'package:finanzas_app/domain/recurring/calendar_event.dart';
import 'package:flutter_test/flutter_test.dart';

/// "Agregar al calendario" en préstamos y tarjetas (D98).
void main() {
  Money cop(int major) => Money.major(major, 'COP');
  final today = LocalDate(2026, 12, 22);

  Account account(String name, AccountKind kind) => Account(
    id: name,
    name: name,
    kind: kind,
    currencyCode: 'COP',
    openingBalance: cop(0),
    openingDate: LocalDate(2026, 1, 1),
  );

  Loan loan({int count = 12, int day = 15, int pending = 1000000}) => Loan(
    account: account('Libre inversión', AccountKind.bankLoan),
    terms: LoanTerms(
      principal: cop(1000000),
      rate: const InterestRate(10000, InterestBasis.monthly),
      termCount: count,
      installment: cop(88849),
      insurance: cop(0),
      firstDue: LocalDate(2027, 1, day),
      priorPaidCount: 0,
    ),
    pending: cop(pending),
    paidInApp: 0,
    costPaid: cop(0),
  );

  CardSummary card({int dueDay = 15}) => CardSummary(
    account: account('Tarjeta Nu', AccountKind.creditCard),
    details: CardDetails(
      creditLimit: cop(3000000),
      statementDay: 30,
      dueDay: dueDay,
    ),
    balance: cop(-500000),
    pendingInstallments: const [],
  );

  group('cuota de un préstamo', () {
    test('cada mes el día de la cuota, hasta la última', () {
      final event = CalendarEvents.forLoan(loan(), includeAmount: false)!;
      expect(event.title, 'Cuota: Libre inversión');
      expect(event.date, LocalDate(2027, 1, 15));
      expect(
        event.recurrence!.toRRule(),
        'FREQ=MONTHLY;BYMONTHDAY=15;UNTIL=20271215',
      );
      // Sin monto salvo que se pida.
      expect(event.description, 'Recordatorio de Hoymoni.');
    });

    test('el monto es la cuota, solo si se pide', () {
      final event = CalendarEvents.forLoan(loan(), includeAmount: true)!;
      expect(event.description, contains(r'Monto: $88.849'));
    });

    test('una cuota a fin de mes va una sola vez, con aviso', () {
      final event = CalendarEvents.forLoan(
        loan(day: 31),
        includeAmount: false,
      )!;
      expect(event.recurrence, isNull);
      expect(event.repeatNote, isNotNull);
    });

    test('la última cuota es un solo evento, sin aviso', () {
      final event = CalendarEvents.forLoan(
        loan(count: 1),
        includeAmount: false,
      )!;
      expect(event.recurrence, isNull);
      expect(event.repeatNote, isNull);
    });

    test('un préstamo pagado no tiene evento', () {
      expect(
        CalendarEvents.forLoan(loan(pending: 0), includeAmount: false),
        isNull,
      );
    });
  });

  group('pago de una tarjeta', () {
    test('cada mes el día de pago, sin fecha final ni monto', () {
      final event = CalendarEvents.forCard(card(), today);
      expect(event.title, 'Pago: Tarjeta Nu');
      expect(event.date, LocalDate(2027, 1, 15));
      expect(event.recurrence!.toRRule(), 'FREQ=MONTHLY;BYMONTHDAY=15');
      expect(event.description, 'Recordatorio de Hoymoni.');
    });

    test('un día de pago 30 va una sola vez, con aviso', () {
      final event = CalendarEvents.forCard(card(dueDay: 30), today);
      expect(event.date, LocalDate(2026, 12, 30));
      expect(event.recurrence, isNull);
      expect(event.repeatNote, isNotNull);
    });

    test('nunca lleva los últimos dígitos', () {
      final event = CalendarEvents.forCard(card(), today);
      expect(event.toMap().toString(), isNot(contains('1234')));
    });
  });
}
