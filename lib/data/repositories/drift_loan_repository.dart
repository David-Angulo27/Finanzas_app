import 'package:drift/drift.dart';

import '../../core/ids.dart';
import '../../core/local_date.dart';
import '../../core/money/money.dart';
import '../../domain/accounts/account.dart';
import '../../domain/cards/installment_terms.dart';
import '../../domain/categories/category.dart';
import '../../domain/errors.dart';
import '../../domain/institutions/account_look.dart';
import '../../domain/ledger/transaction.dart';
import '../../domain/loans/loan.dart';
import '../../domain/recurring/recurring.dart';
import '../database/app_database.dart';
import 'charge_category.dart';
import 'drift_rates_repository.dart';
import 'funds_guard.dart';
import 'mappers.dart';

/// Préstamos del banco (D68).
///
/// Cada préstamo es una cuenta de deuda más sus condiciones. El dinero se
/// mueve siempre a través de [LedgerRepository], dentro de la misma
/// transacción de base de datos: o queda todo, o nada.
final class DriftLoanRepository implements LoanRepository {
  const DriftLoanRepository(this._db, this._ledger);

  final AppDatabase _db;
  final LedgerRepository _ledger;

  /// Movimientos no eliminados del préstamo `a`.
  static const _payments =
      'FROM loan_payments p JOIN transactions t ON t.id = p.transaction_id '
      'WHERE p.loan_id = a.id AND t.deleted_at IS NULL';

  /// De ellos, el último abono que cambió la cuota.
  static const _lowered =
      '$_payments AND p.new_installment IS NOT NULL '
      'ORDER BY t.date DESC, t.created_at DESC LIMIT 1';

  @override
  Stream<List<Loan>> watchLoans() =>
      _loans().watch().map((rows) => [for (final row in rows) _loan(row)]);

  Selectable<QueryRow> _loans() => _db.customSelect(
    // Las condiciones, con nombre: sus columnas de auditoría taparían
    // las de la cuenta.
    'SELECT a.*, l.principal, l.interest_rate, l.interest_basis, '
    '  l.term_count, l.insurance, l.first_due, '
    // La cuota de ahora: la que dejó el último abono que la bajó.
    '  COALESCE((SELECT p.new_installment $_lowered), l.installment) '
    '    AS installment, '
    '  l.prior_paid_count, l.priority, l.disbursement_id, '
    '  a.opening_balance + COALESCE(('
    '    SELECT SUM(e.amount) FROM entries e '
    '    JOIN transactions t ON t.id = e.transaction_id '
    '    WHERE e.account_id = a.id AND t.deleted_at IS NULL'
    '  ), 0) AS balance, '
    "  (SELECT COUNT(*) $_payments AND p.kind = 'installment') "
    '    AS paid_count, '
    '  (SELECT COUNT(*) $_payments) AS payment_count, '
    '  (SELECT SUM(p.interest + p.insurance) $_payments) AS cost_paid '
    'FROM accounts a JOIN loan_details l ON l.account_id = a.id '
    'ORDER BY a.archived_at IS NOT NULL, a.sort_order, a.name',
    readsFrom: {
      _db.accountTable,
      _db.loanDetailsTable,
      _db.loanPaymentTable,
      _db.entryTable,
      _db.transactionTable,
    },
  );

  Loan _loan(QueryRow row) {
    final account = _db.accountTable.map(row.data).toDomain();
    Money money(int minor) => Money(minor, account.currencyCode);
    final rate = row.readNullable<int>('interest_rate');
    return Loan(
      account: account,
      terms: LoanTerms(
        principal: money(row.read<int>('principal')),
        rate: rate == null
            ? null
            : InterestRate(
                rate,
                InterestBasis.values.byName(row.read<String>('interest_basis')),
              ),
        termCount: row.read<int>('term_count'),
        installment: money(row.read<int>('installment')),
        insurance: money(row.read<int>('insurance')),
        firstDue: LocalDate.parse(row.read<String>('first_due')),
        priorPaidCount: row.read<int>('prior_paid_count'),
      ),
      pending: money(-row.read<int>('balance')),
      paidInApp: row.read<int>('paid_count'),
      paymentCount: row.read<int>('payment_count'),
      costPaid: money(row.readNullable<int>('cost_paid') ?? 0),
      disbursementId: row.readNullable<String>('disbursement_id'),
      priority: RecurringPriority.values.byName(row.read<String>('priority')),
    );
  }

  @override
  Future<String> create(LoanInput input) => _db.transaction(() async {
    LoanRules.validate(input);
    final name = cleanName(input.name, what: 'deuda');
    await _checkUniqueName(name);
    final id = newId();
    final deposit = input.depositAccountId;
    final maxOrder = await _db
        .customSelect('SELECT COALESCE(MAX(sort_order), 0) AS m FROM accounts')
        .getSingle();
    await _db
        .into(_db.accountTable)
        .insert(
          AccountTableCompanion.insert(
            id: id,
            name: name,
            kind: AccountKind.bankLoan,
            currencyCode: input.terms.currencyCode,
            // Si el dinero entra a una cuenta, la deuda nace con ese
            // movimiento; si no, es el saldo inicial.
            openingBalance: Value(deposit == null ? -input.pending.minor : 0),
            openingDate: input.startDate,
            institution: Value(cleanOptional(input.institution)),
            sortOrder: Value(maxOrder.read<int>('m') + 1),
          ).withLook(
            input.look ??
                AccountLook.detected(
                  name: name,
                  institution: input.institution,
                ),
          ),
        );
    final disbursement = deposit == null
        ? null
        : await _ledger.record(
            BankLoanDraft(
              date: input.startDate,
              amount: input.pending,
              accountId: deposit,
              loanId: id,
            ),
          );
    await _db
        .into(_db.loanDetailsTable)
        .insert(
          _terms(
            input.terms,
          ).copyWith(accountId: Value(id), disbursementId: Value(disbursement)),
        );
    await _rememberRate(input.terms.rate);
    return id;
  });

  static LoanDetailsTableCompanion _terms(LoanTerms t) =>
      LoanDetailsTableCompanion(
        principal: Value(t.principal.minor),
        interestRate: Value(t.rate?.ppm),
        interestBasis: Value(t.rate?.basis),
        termCount: Value(t.termCount),
        installment: Value(t.installment.minor),
        insurance: Value(t.insurance.minor),
        firstDue: Value(t.firstDue),
        priorPaidCount: Value(t.priorPaidCount),
      );

  @override
  Future<void> update(String loanId, LoanInput input) => _db.transaction(
    () async {
      final (account, details) = await _get(loanId);
      // La cuota tiene que alcanzar para los intereses de lo que se debe
      // hoy, no de lo que se debía al principio.
      final paid = await _paidCapital(loanId, details.disbursementId);
      LoanRules.validate(
        input,
        owed: input.pending - Money(paid, input.terms.currencyCode),
      );
      final name = cleanName(input.name, what: 'deuda');
      await _checkUniqueName(name, exceptId: loanId);
      if (input.terms.currencyCode != account.currencyCode) {
        throw const DomainException(
          'No se puede cambiar la moneda de un préstamo.',
        );
      }
      final now = DateTime.now();
      final disbursement = details.disbursementId;
      final lowered =
          (await _db
                  .customSelect(
                    'SELECT (SELECT p.transaction_id $_lowered) AS id '
                    'FROM accounts a WHERE a.id = ?',
                    variables: [Variable.withString(loanId)],
                  )
                  .getSingle())
              .readNullable<String>('id');
      final changes = AccountTableCompanion(
        name: Value(name),
        openingBalance: Value(disbursement == null ? -input.pending.minor : 0),
        openingDate: Value(input.startDate),
        institution: Value(cleanOptional(input.institution)),
        updatedAt: Value(now),
      );
      await (_db.update(
        _db.accountTable,
      )..where((a) => a.id.equals(loanId))).write(switch (input.look) {
        null => changes,
        final look => changes.withLook(look),
      });
      await (_db.update(
        _db.loanDetailsTable,
      )..where((l) => l.accountId.equals(loanId))).write(
        _terms(input.terms).copyWith(
          updatedAt: Value(now),
          // Si un abono bajó la cuota, la que se corrige es esa.
          installment: lowered == null ? null : const Value.absent(),
        ),
      );
      if (lowered != null) {
        await (_db.update(
          _db.loanPaymentTable,
        )..where((p) => p.transactionId.equals(lowered))).write(
          LoanPaymentTableCompanion(
            newInstallment: Value(input.terms.installment.minor),
          ),
        );
      }
      if (disbursement != null) {
        final deposit = await _db
            .customSelect(
              'SELECT e.account_id, t.description FROM entries e '
              'JOIN transactions t ON t.id = e.transaction_id '
              'WHERE e.transaction_id = ? AND e.account_id <> ?',
              variables: [
                Variable.withString(disbursement),
                Variable.withString(loanId),
              ],
            )
            .getSingle();
        // Valida también que lo ya pagado no supere el valor nuevo.
        await _ledger.update(
          disbursement,
          BankLoanDraft(
            date: input.startDate,
            amount: input.pending,
            accountId: deposit.read<String>('account_id'),
            loanId: loanId,
            description: deposit.readNullable<String>('description'),
          ),
        );
      } else {
        if (paid > input.pending.minor) {
          throw const DomainException(
            'Ya registraste pagos por más de lo que dices que faltaba. '
            'Revisa el valor o los pagos.',
          );
        }
      }
      if (input.terms.rate?.ppm != details.interestRate ||
          input.terms.rate?.basis != details.interestBasis) {
        await _rememberRate(input.terms.rate);
      }
    },
  );

  @override
  Future<void> delete(String loanId) => guardFunds(_db, () async {
    final (_, details) = await _get(loanId);
    final used = await _db
        .customSelect(
          'SELECT EXISTS(SELECT 1 FROM entries e '
          'JOIN transactions t ON t.id = e.transaction_id '
          'WHERE e.account_id = ?1 AND t.deleted_at IS NULL '
          'AND t.id IS NOT ?2) '
          'OR EXISTS(SELECT 1 FROM loan_payments p '
          'JOIN transactions t ON t.id = p.transaction_id '
          'WHERE p.loan_id = ?1 AND t.deleted_at IS NULL) AS used',
          variables: [
            Variable.withString(loanId),
            Variable(details.disbursementId),
          ],
        )
        .getSingle();
    if (used.read<bool>('used')) {
      throw const DomainException(
        'Este préstamo tiene pagos registrados: no se puede eliminar sin '
        'perder historial. Puedes archivarlo.',
      );
    }
    // Lo que queda es el dinero que entró y los pagos que el usuario ya
    // había eliminado: sin el préstamo no significan nada.
    await _db.customStatement(
      'DELETE FROM reconciliations WHERE account_id = ?',
      [loanId],
    );
    await _db.customUpdate(
      'DELETE FROM transactions WHERE id IN ('
      '  SELECT transaction_id FROM entries WHERE account_id = ?1 '
      '  UNION SELECT transaction_id FROM loan_payments WHERE loan_id = ?1)',
      variables: [Variable.withString(loanId)],
      updates: {
        _db.transactionTable,
        _db.entryTable,
        _db.loanPaymentTable,
        _db.reconciliationTable,
      },
      updateKind: UpdateKind.delete,
    );
    await (_db.delete(
      _db.accountTable,
    )..where((a) => a.id.equals(loanId))).go();
  });

  @override
  Future<String> recordPayment(LoanPaymentInput input) =>
      _db.transaction(() async {
        await _get(input.loanId);
        return _ledger.record(
          LoanPaymentDraft(
            date: input.date,
            amount: input.amount,
            fromAccountId: input.fromAccountId,
            loanId: input.loanId,
            interest: input.interest,
            insurance: input.insurance,
            categoryId: await chargeCategoryId(_db, DefaultCategories.interest),
            description: input.description,
          ),
        );
      });

  @override
  Future<String> recordExtra(LoanExtraInput input) => _db.transaction(() async {
    await _get(input.loanId);
    final loan = [for (final row in await _loans().get()) _loan(row)]
        .firstWhere((l) => l.id == input.loanId);
    // El mensaje de "pagas más de lo que debes" lo da el registro.
    final lower =
        input.mode == LoanExtraMode.lowerInstallment &&
        input.amount < loan.pending;
    return _ledger.record(
      LoanPaymentDraft(
        date: input.date,
        amount: input.amount,
        fromAccountId: input.fromAccountId,
        loanId: input.loanId,
        kind: LoanPaymentKind.extra,
        newInstallment: lower
            ? LoanRules.afterExtra(loan, input.amount, input.mode).installment
            : null,
        interest: Money.zero(loan.currencyCode),
        insurance: Money.zero(loan.currencyCode),
        categoryId: await chargeCategoryId(_db, DefaultCategories.interest),
      ),
    );
  });

  @override
  Future<void> updatePriority(String loanId, RecurringPriority priority) =>
      _db.transaction(() async {
        await _get(loanId);
        await (_db.update(
          _db.loanDetailsTable,
        )..where((l) => l.accountId.equals(loanId))).write(
          LoanDetailsTableCompanion(
            priority: Value(priority),
            updatedAt: Value(DateTime.now()),
          ),
        );
      });

  /// Lo que han bajado la deuda los pagos y ajustes.
  Future<int> _paidCapital(String loanId, String? disbursementId) async =>
      (await _db
              .customSelect(
                'SELECT COALESCE(SUM(e.amount), 0) AS s FROM entries e '
                'JOIN transactions t ON t.id = e.transaction_id '
                'WHERE e.account_id = ? AND t.deleted_at IS NULL '
                'AND t.id IS NOT ?',
                variables: [
                  Variable.withString(loanId),
                  Variable(disbursementId),
                ],
              )
              .getSingle())
          .read<int>('s');

  Future<(AccountRow, LoanDetailsRow)> _get(String loanId) async {
    final account = await (_db.select(
      _db.accountTable,
    )..where((a) => a.id.equals(loanId))).getSingleOrNull();
    final details = await (_db.select(
      _db.loanDetailsTable,
    )..where((l) => l.accountId.equals(loanId))).getSingleOrNull();
    if (account == null || details == null) {
      throw const DomainException('El préstamo no existe.');
    }
    return (account, details);
  }

  Future<void> _rememberRate(InterestRate? rate) async {
    if (rate != null) await DriftRatesRepository(_db).saveInterestRate(rate);
  }

  Future<void> _checkUniqueName(String name, {String? exceptId}) async {
    final rows = await _db
        .customSelect(
          'SELECT id FROM accounts WHERE lower(name) = lower(?) '
          'AND kind NOT IN (?, ?)',
          variables: [
            Variable.withString(name),
            Variable.withString(AccountKind.personReceivable.name),
            Variable.withString(AccountKind.personPayable.name),
          ],
        )
        .get();
    if (rows.any((r) => r.read<String>('id') != exceptId)) {
      throw DomainException(
        'Ya existe una cuenta llamada "$name". Ponle, por ejemplo, '
        '"Préstamo $name".',
      );
    }
  }
}
