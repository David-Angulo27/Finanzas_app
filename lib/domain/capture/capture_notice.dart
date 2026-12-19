import '../../core/money/money_formatter.dart';
import '../ledger/transaction.dart';
import '../reminders/notification_preferences.dart';
import 'capture.dart';
import 'capture_inbox.dart';

/// Cada clase de aviso es un canal de Android, para poder apagarla también
/// desde los ajustes del teléfono.
enum CaptureNoticeKind { sms, wallet, match, unreadable }

/// Notificación de un movimiento detectado.
final class CaptureNotice {
  const CaptureNotice({
    required this.id,
    required this.kind,
    required this.title,
    required this.body,
    required this.canConfirm,
  });

  /// El del movimiento.
  final String id;
  final CaptureNoticeKind kind;
  final String title;
  final String body;

  /// Lleva el botón "Confirmar". Solo los más seguros: el aviso dice en qué
  /// cuenta y categoría quedarán.
  final bool canConfirm;
}

/// Decide si se avisa de un movimiento detectado, y con qué palabras.
abstract final class CaptureNotices {
  /// `null` si el usuario apagó ese aviso.
  static CaptureNotice? of(InboxItem item, NotificationPreferences prefs) {
    final t = item.transaction;
    final fromWallet =
        t.sources.contains(CaptureSource.googleWallet) && prefs.wallet;
    final bankApp =
        t.sources.contains(CaptureSource.bankApp) &&
        !t.sources.contains(CaptureSource.sms);
    final fromBank =
        (bankApp || t.sources.contains(CaptureSource.sms)) && prefs.sms;

    if (item.hasQuestion && prefs.matches) {
      final (title, body) = _question(item);
      return CaptureNotice(
        id: t.id,
        kind: CaptureNoticeKind.match,
        title: '⚠️ $title',
        body: body,
        canConfirm: false,
      );
    }
    if (!fromWallet && !fromBank) return null;
    if (t.amount == null || t.confidence == CaptureConfidence.low) {
      return CaptureNotice(
        id: t.id,
        kind: CaptureNoticeKind.unreadable,
        title: '🚨 Movimiento que no pudimos leer bien',
        body: ['Revísalo.', ?_what(t)].join(' '),
        canConfirm: false,
      );
    }
    final wallet = fromWallet;
    return CaptureNotice(
      id: t.id,
      kind: wallet ? CaptureNoticeKind.wallet : CaptureNoticeKind.sms,
      title: wallet
          ? '💳 ${t.type == DetectedType.expense ? 'Pago' : t.type.label} '
                'con Google Wallet'
          : bankApp
          ? '🏦 ${t.type.label} detectado en la app de tu banco'
          : '📱 ${t.type.label} detectado por SMS',
      body: [
        ?_what(t),
        ?_where(item),
        ?item.suggestion.category?.name,
        if (!item.isSure) 'Pendiente de confirmar',
      ].join(' · '),
      canConfirm: item.isSure,
    );
  }

  /// Lo que dice el aviso al confirmarlo desde la notificación.
  static ({String title, String body}) confirmed(InboxItem item) => (
    title: '${item.suggestion.draft?.type.label ?? 'Movimiento'} registrado',
    body: [?_what(item.transaction), ?_where(item)].join(' · '),
  );

  /// "$45.900 en Rappi".
  static String? _what(DetectedTransaction t) {
    final amount = t.amount;
    final merchant = t.merchant;
    if (amount == null) return merchant;
    return [
      MoneyFormatter.format(amount),
      if (merchant != null) ...[
        if (t.type == DetectedType.income) 'de' else 'en',
        merchant,
      ],
    ].join(' ');
  }

  /// La cuenta; si no se sabe, los 4 dígitos que trae el mensaje.
  static String? _where(InboxItem item) {
    final suggested = item.suggestion;
    final account = suggested.account;
    if (account == null) {
      final digits = item.transaction.last4;
      return digits == null ? null : 'Tarjeta *$digits';
    }
    final name = suggested.debitCard?.label ?? account.name;
    return suggested.draft is TransferDraft ? '$name → Efectivo' : name;
  }

  static (String, String) _question(InboxItem item) {
    final t = item.transaction;
    final income = t.type == DetectedType.income;
    final detail = _what(t);
    String body(String text) => [?detail, text].join(' · ');
    if (item.paid case final paid?) {
      return (
        'Ya registraste tu recurrente ${paid.rule.title}',
        body('Podría ser un duplicado. Revísalo.'),
      );
    }
    // Igual que en la bandeja: primero el duplicado.
    if (item.duplicate != null) {
      return (
        'Posible duplicado',
        body('Ya tienes un ${t.type.label.toLowerCase()} parecido. Revísalo.'),
      );
    }
    final names = {for (final m in item.matches) m.rule.title};
    return (
      names.length > 1
          ? 'Podría ser uno de tus recurrentes: ${names.join(' o ')}'
          : 'Posible ${income ? 'ingreso' : 'pago'} de tu recurrente '
                '${names.single}',
      body('Confírmalo para evitar duplicados.'),
    );
  }
}
