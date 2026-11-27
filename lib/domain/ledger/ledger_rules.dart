import '../accounts/account.dart';
import '../accounts/debit_card.dart';
import '../cards/installment_schedule.dart';
import '../categories/category.dart';
import '../errors.dart';
import 'transaction.dart';

/// Reglas financieras: convierten un borrador en partidas válidas.
///
/// Es Dart puro (sin base de datos ni interfaz) para poder probar cada regla
/// de forma aislada. La capa de datos la llama dentro de una transacción de
/// base de datos antes de escribir.
abstract final class LedgerRules {
  /// Valida [draft] y devuelve sus partidas.
  ///
  /// [accounts], [categories] y [debitCards] deben contener las entidades
  /// referenciadas. [previous] es el borrador original cuando se está
  /// editando: permite conservar una cuenta, categoría o tarjeta ya
  /// archivada que la operación usaba, pero no elegir una archivada nueva.
  static List<Entry> buildEntries(
    TransactionDraft draft, {
    required Map<String, Account> accounts,
    required Map<String, Category> categories,
    Map<String, DebitCard> debitCards = const {},
    TransactionDraft? previous,
  }) {
    if (!draft.amount.isPositive) {
      throw const DomainException('El importe debe ser mayor que cero.');
    }
    _debitCard(draft, accounts, debitCards, previous);

    switch (draft) {
      case IncomeDraft(:final accountId, :final categoryId):
        final account = _account(accounts, accountId, previous, 'destino');
        if (account.group != AccountGroup.available) {
          throw DomainException(
            'Un ingreso debe llegar a una cuenta de dinero disponible '
            '("${account.name}" es ${account.kind.label.toLowerCase()}).',
          );
        }
        _category(categories, categoryId, CategoryKind.income, previous);
        _sameCurrency(draft, account);
        return [Entry(accountId: account.id, amount: draft.amount)];

      case ExpenseDraft(
        :final accountId,
        :final categoryId,
        :final installments,
      ):
        final account = _account(accounts, accountId, previous, 'de pago');
        final allowed =
            account.group == AccountGroup.available ||
            account.kind == AccountKind.creditCard;
        if (!allowed) {
          throw DomainException(
            'No se puede pagar un gasto con "${account.name}" '
            '(${account.kind.label.toLowerCase()}).',
          );
        }
        if (installments < 1 ||
            installments > InstallmentSchedule.maxInstallments) {
          throw const DomainException(
            'El número de cuotas debe estar entre 1 y '
            '${InstallmentSchedule.maxInstallments}.',
          );
        }
        if (installments > 1 && account.kind != AccountKind.creditCard) {
          throw const DomainException(
            'Solo las compras con tarjeta de crédito se pueden diferir a cuotas.',
          );
        }
        _category(categories, categoryId, CategoryKind.expense, previous);
        _sameCurrency(draft, account);
        // Con tarjeta: la partida negativa aumenta la deuda de la tarjeta y
        // el dinero disponible no cambia.
        return [Entry(accountId: account.id, amount: -draft.amount)];

      case TransferDraft(:final fromAccountId, :final toAccountId):
        if (fromAccountId == toAccountId) {
          throw const DomainException(
            'La cuenta de origen y la de destino deben ser distintas.',
          );
        }
        final from = _account(accounts, fromAccountId, previous, 'de origen');
        final to = _account(accounts, toAccountId, previous, 'de destino');
        for (final a in [from, to]) {
          if (a.group != AccountGroup.available) {
            throw DomainException(
              'Las transferencias son entre cuentas propias de dinero '
              'disponible ("${a.name}" es ${a.kind.label.toLowerCase()}).',
            );
          }
        }
        if (from.currencyCode != to.currencyCode) {
          throw const DomainException(
            'Transferir entre monedas distintas requiere una tasa de cambio '
            '(todavía no disponible).',
          );
        }
        _sameCurrency(draft, from);
        // Suma cero: ni ingreso ni gasto, el total disponible no cambia.
        return [
          Entry(accountId: from.id, amount: -draft.amount),
          Entry(accountId: to.id, amount: draft.amount),
        ];

      case CardPaymentDraft(:final fromAccountId, :final cardId):
        final from = _account(accounts, fromAccountId, previous, 'de pago');
        final card = _account(accounts, cardId, previous, 'tarjeta');
        if (from.group != AccountGroup.available) {
          throw DomainException(
            'La tarjeta se paga desde una cuenta de dinero disponible '
            '("${from.name}" es ${from.kind.label.toLowerCase()}).',
          );
        }
        _requireCard(card);
        if (from.currencyCode != card.currencyCode) {
          throw const DomainException(
            'Pagar una tarjeta en otra moneda requiere una tasa de cambio '
            '(todavía no disponible).',
          );
        }
        _sameCurrency(draft, from);
        // Suma cero: reduce la cuenta y la deuda; NO crea un gasto nuevo (el
        // gasto ya se registró al comprar).
        return [
          Entry(accountId: from.id, amount: -draft.amount),
          Entry(accountId: card.id, amount: draft.amount),
        ];

      case CardFeeDraft(:final cardId, :final categoryId):
        final card = _account(accounts, cardId, previous, 'tarjeta');
        _requireCard(card);
        _category(categories, categoryId, CategoryKind.expense, previous);
        _sameCurrency(draft, card);
        return [Entry(accountId: card.id, amount: -draft.amount)];
    }
  }

  /// La tarjeta débito es solo el medio de pago: debe ser de la cuenta de
  /// la que sale el dinero.
  static void _debitCard(
    TransactionDraft draft,
    Map<String, Account> accounts,
    Map<String, DebitCard> debitCards,
    TransactionDraft? previous,
  ) {
    final id = draft.debitCardId;
    if (id == null) return;
    final sourceId = switch (draft) {
      ExpenseDraft(:final accountId) => accountId,
      TransferDraft(:final fromAccountId) => fromAccountId,
      CardPaymentDraft(:final fromAccountId) => fromAccountId,
      IncomeDraft() || CardFeeDraft() => throw DomainException(
        'Un ${draft.type.label.toLowerCase()} no se paga con tarjeta débito.',
      ),
    };
    final card = debitCards[id];
    if (card == null) {
      throw const DomainException('Selecciona una tarjeta débito válida.');
    }
    if (card.accountId != sourceId) {
      final account = accounts[sourceId];
      throw DomainException(
        'La tarjeta "${card.label}" no es de '
        '"${account?.name ?? 'esa cuenta'}". Elige una tarjeta de la cuenta '
        'que paga.',
      );
    }
    if (card.isArchived && previous?.debitCardId != id) {
      throw DomainException(
        'La tarjeta "${card.label}" está archivada. Reactívala para usarla.',
      );
    }
  }

  static void _requireCard(Account account) {
    if (account.kind != AccountKind.creditCard) {
      throw DomainException('"${account.name}" no es una tarjeta de crédito.');
    }
  }

  static Account _account(
    Map<String, Account> accounts,
    String id,
    TransactionDraft? previous,
    String role,
  ) {
    final account = accounts[id];
    if (account == null) {
      throw DomainException('Selecciona una cuenta $role válida.');
    }
    if (account.isArchived && !_previousUsesAccount(previous, id)) {
      throw DomainException(
        'La cuenta "${account.name}" está archivada. Reactívala para usarla.',
      );
    }
    return account;
  }

  static void _category(
    Map<String, Category> categories,
    String id,
    CategoryKind expected,
    TransactionDraft? previous,
  ) {
    final category = categories[id];
    if (category == null) {
      throw const DomainException('Selecciona una categoría.');
    }
    if (category.kind != expected) {
      throw DomainException(
        '"${category.name}" es una categoría de '
        '${category.kind.label.toLowerCase()}, no de '
        '${expected.label.toLowerCase()}.',
      );
    }
    if (category.isArchived && !_previousUsesCategory(previous, id)) {
      throw DomainException(
        'La categoría "${category.name}" está desactivada.',
      );
    }
  }

  static void _sameCurrency(TransactionDraft draft, Account account) {
    if (draft.amount.currencyCode != account.currencyCode) {
      throw DomainException(
        'El importe está en ${draft.amount.currencyCode} pero '
        '"${account.name}" maneja ${account.currencyCode}.',
      );
    }
  }

  static bool _previousUsesAccount(TransactionDraft? p, String id) =>
      p != null && accountsOf(p).contains(id);

  static bool _previousUsesCategory(TransactionDraft? p, String id) =>
      p != null && categoryOf(p) == id;

  /// Cuentas que toca el borrador.
  static List<String> accountsOf(TransactionDraft draft) => switch (draft) {
    IncomeDraft(:final accountId) => [accountId],
    ExpenseDraft(:final accountId) => [accountId],
    TransferDraft(:final fromAccountId, :final toAccountId) => [
      fromAccountId,
      toAccountId,
    ],
    CardPaymentDraft(:final fromAccountId, :final cardId) => [
      fromAccountId,
      cardId,
    ],
    CardFeeDraft(:final cardId) => [cardId],
  };

  /// Categoría que corresponde al borrador (o `null` si el tipo no la usa).
  static String? categoryOf(TransactionDraft draft) => switch (draft) {
    IncomeDraft(:final categoryId) => categoryId,
    ExpenseDraft(:final categoryId) => categoryId,
    CardFeeDraft(:final categoryId) => categoryId,
    TransferDraft() || CardPaymentDraft() => null,
  };
}
