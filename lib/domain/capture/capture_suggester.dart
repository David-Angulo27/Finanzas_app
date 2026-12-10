import '../../core/local_date.dart';
import '../accounts/account.dart';
import '../accounts/debit_card.dart';
import '../categories/category.dart';
import '../ledger/transaction.dart';
import 'capture.dart';
import 'capture_text.dart';
import 'merchant_catalog.dart';

/// Cuenta y categoría sugeridas para un movimiento detectado. Se calculan al
/// mostrarlo (no se guardan): si el usuario agrega los 4 dígitos a una cuenta
/// o enseña un comercio, los pendientes se actualizan solos.
final class CaptureSuggestion {
  const CaptureSuggestion({
    this.account,
    this.debitCard,
    this.category,
    this.draft,
  });

  /// `null` = "Sin asignar".
  final Account? account;
  final DebitCard? debitCard;

  /// `null` = "Sin categoría".
  final Category? category;

  /// Operación lista para registrar; `null` si falta algún dato y hay que
  /// completarlo a mano.
  final TransactionDraft? draft;
}

abstract final class CaptureSuggester {
  /// [aiCategories]: categoría que propuso la IA del teléfono para cada
  /// comercio. Solo cuenta si ni el usuario ni la lista de comercios la saben.
  static CaptureSuggestion suggest(
    DetectedTransaction t, {
    required Iterable<Account> accounts,
    required Iterable<DebitCard> debitCards,
    required Iterable<Category> categories,
    Iterable<MerchantRule> rules = const [],
    Map<String, String> aiCategories = const {},
  }) {
    final usable = [
      for (final a in accounts)
        if (!a.isArchived && !a.kind.isPersonDebt) a,
    ];
    final key = t.merchantKey;
    final rule = key == null ? null : MerchantRule.find(rules, key);

    Account? account;
    DebitCard? card;
    if (t.last4 case final digits?) {
      (account, card) = _byDigits(digits, usable, debitCards);
    }
    account ??= usable.where((a) => a.id == rule?.accountId).firstOrNull;

    final category = _category(t, rule, categories, aiCategories);
    return CaptureSuggestion(
      account: account,
      debitCard: card,
      category: category,
      draft: account == null
          ? null
          : _draft(t, account, card, category, usable),
    );
  }

  /// La cuenta o tarjeta con esos 4 dígitos. Si hay dos iguales no se
  /// adivina.
  static (Account?, DebitCard?) _byDigits(
    String digits,
    List<Account> accounts,
    Iterable<DebitCard> debitCards,
  ) {
    final found = <(Account, DebitCard?)>[
      for (final a in accounts)
        if (a.lastDigits == digits) (a, null),
      for (final c in debitCards)
        if (c.lastDigits == digits && !c.isArchived)
          for (final a in accounts)
            if (a.id == c.accountId) (a, c),
    ];
    if (found.length == 1) return found.single;
    // La cuenta y su propia tarjeta pueden tener los mismos dígitos.
    return found.map((f) => f.$1.id).toSet().length == 1
        ? (found.first.$1, null)
        : (null, null);
  }

  static Category? _category(
    DetectedTransaction t,
    MerchantRule? rule,
    Iterable<Category> categories,
    Map<String, String> aiCategories,
  ) {
    final kind = switch (t.type) {
      DetectedType.expense => CategoryKind.expense,
      DetectedType.income => CategoryKind.income,
      DetectedType.withdrawal || DetectedType.cardPayment => null,
    };
    if (kind == null) return null;
    final usable = [
      for (final c in categories)
        if (c.kind == kind && !c.isArchived) c,
    ];
    final learned = usable.where((c) => c.id == rule?.categoryId).firstOrNull;
    if (learned != null || t.merchantKey == null) return learned;
    if (kind == CategoryKind.income) return null;
    final usual = MerchantCatalog.categoryOf(t.merchantKey!);
    if (usual == null) {
      final id = aiCategories[t.merchantKey];
      return usable.where((c) => c.id == id).firstOrNull;
    }
    final name = CaptureText.fold(usual);
    return usable
        .where((c) => CaptureText.fold(c.name.trim()) == name)
        .firstOrNull;
  }

  static TransactionDraft? _draft(
    DetectedTransaction t,
    Account account,
    DebitCard? card,
    Category? category,
    List<Account> accounts,
  ) {
    final amount = t.amount;
    if (amount == null || amount.currencyCode != account.currencyCode) {
      return null;
    }
    final date = LocalDate.fromDateTime(t.occurredAt);
    final own = account.group == AccountGroup.available;
    switch (t.type) {
      case DetectedType.expense:
        if (category == null) return null;
        return ExpenseDraft(
          date: date,
          amount: amount,
          accountId: account.id,
          categoryId: category.id,
          description: t.merchant,
          debitCardId: card?.id,
        );
      case DetectedType.income:
        if (category == null || !own) return null;
        return IncomeDraft(
          date: date,
          amount: amount,
          accountId: account.id,
          categoryId: category.id,
          description: t.merchant,
        );
      case DetectedType.withdrawal:
        // Pasa a efectivo, si solo hay una cuenta de efectivo posible.
        final cash = accounts.where(
          (a) =>
              a.kind == AccountKind.cash &&
              a.currencyCode == amount.currencyCode &&
              a.id != account.id,
        );
        if (!own || cash.length != 1) return null;
        return TransferDraft(
          date: date,
          amount: amount,
          fromAccountId: account.id,
          toAccountId: cash.single.id,
          description: t.merchant,
          debitCardId: card?.id,
        );
      case DetectedType.cardPayment:
        // El mensaje no dice de qué cuenta salió.
        return null;
    }
  }
}
