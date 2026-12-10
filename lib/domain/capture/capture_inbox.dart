import '../accounts/account.dart';
import '../accounts/debit_card.dart';
import '../categories/category.dart';
import '../ledger/transaction.dart';
import '../recurring/recurring.dart';
import 'capture.dart';
import 'capture_dedupe.dart';
import 'capture_suggester.dart';
import 'merchant_catalog.dart';
import 'recurring_matcher.dart';

/// Un pendiente de la bandeja con lo que la app sugiere para él.
final class InboxItem {
  const InboxItem(
    this.transaction,
    this.suggestion, {
    this.duplicate,
    this.paid,
    this.matches = const [],
  });

  final DetectedTransaction transaction;
  final CaptureSuggestion suggestion;

  /// Lo que el usuario ya registró a mano y parece ser lo mismo.
  final TransactionView? duplicate;

  /// El recurrente que parece ser, si el de ese periodo ya se registró.
  final RecurringMatch? paid;

  /// Los recurrentes por pagar que podría ser, del más parecido al menos.
  final List<RecurringMatch> matches;

  /// Antes de confirmarlo hay que decir si es lo mismo que algo que ya está.
  bool get hasQuestion =>
      duplicate != null || paid != null || matches.isNotEmpty;

  /// Se puede confirmar sin abrirlo, junto con otros.
  bool get isSure =>
      transaction.confidence == CaptureConfidence.high &&
      !hasQuestion &&
      suggestion.draft != null;
}

/// Arma la bandeja "Movimientos detectados".
abstract final class CaptureInbox {
  static List<InboxItem> build({
    required List<DetectedTransaction> pending,
    required Iterable<Account> accounts,
    required Iterable<DebitCard> debitCards,
    required Iterable<Category> categories,
    required Iterable<MerchantRule> merchantRules,
    required Iterable<TransactionView> recorded,
    required Set<String> detectedIds,
    required Iterable<RecurringRule> recurring,
    required Map<String, Set<String>> aliases,
    RecurringTolerance tolerance = const RecurringTolerance(),
    Map<String, String> aiCategories = const {},
  }) {
    InboxItem item(DetectedTransaction t) {
      final suggestion = CaptureSuggester.suggest(
        t,
        accounts: accounts,
        debitCards: debitCards,
        categories: categories,
        rules: merchantRules,
        aiCategories: aiCategories,
      );
      final found = RecurringMatcher.find(
        t,
        rules: recurring,
        aliases: aliases,
        transactions: recorded,
        tolerance: tolerance,
        accountId: suggestion.account?.id,
      );
      if (found.firstOrNull case final best? when best.isPaid) {
        return InboxItem(t, suggestion, paid: best);
      }
      return InboxItem(
        t,
        suggestion,
        duplicate: CaptureDedupe.alreadyRecorded(
          t,
          recorded,
          alreadyDetected: detectedIds,
          accountId: suggestion.account?.id,
        ),
        matches: [
          for (final m in found)
            if (!m.isPaid) m,
        ],
      );
    }

    return [for (final t in pending) item(t)];
  }
}
