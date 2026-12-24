import '../../core/money/money.dart';
import '../../core/money/money_formatter.dart';
import '../errors.dart';
import 'debit_card.dart';

/// Algo que pasó en una cuenta con tarjetas manejadas aparte (D104), en el
/// orden en que se registró ([at]).
///
/// - Una partida de un movimiento: [effect] es lo que cambió el saldo de la
///   cuenta y [cardId] la tarjeta débito con la que se pagó, si hubo.
/// - Un paso de dinero al bolsillo de [cardId] (positivo) o de vuelta a la
///   cuenta (negativo): no cambia el saldo, solo lo reparte.
final class PocketEvent {
  const PocketEvent.line({required this.at, required int effect, this.cardId})
    : amount = effect,
      isMove = false;

  const PocketEvent.move({
    required this.at,
    required String this.cardId,
    required this.amount,
  }) : isMove = true;

  final DateTime at;
  final String? cardId;

  /// Unidad mínima, en la moneda de la cuenta.
  final int amount;
  final bool isMove;
}

/// Cómo se reparte el saldo de una cuenta: lo disponible y el bolsillo de
/// cada tarjeta manejada aparte. Disponible + bolsillos = saldo, siempre.
final class PocketSplit {
  const PocketSplit({required this.available, required this.pockets});

  final Money available;

  /// Id de la tarjeta → su bolsillo. Solo las tarjetas manejadas aparte.
  final Map<String, Money> pockets;

  bool get hasPockets => pockets.isNotEmpty;

  Money pocketOf(String cardId) =>
      pockets[cardId] ?? Money(0, available.currencyCode);
}

/// El bolsillo de una tarjeta débito (D104), como en Nequi: una parte del
/// saldo de la cuenta apartada para pagar con esa tarjeta.
///
/// No es dinero nuevo ni una cuenta: el saldo de la cuenta se sigue
/// derivando de sus partidas, y aquí solo se reparte. Nada de esto cambia
/// saldos, movimientos ni informes.
abstract final class CardPocketRules {
  /// Reparte [balance] (el saldo derivado de la cuenta) entre lo disponible
  /// y el bolsillo de cada tarjeta de [cards] manejada aparte.
  ///
  /// Se recorren [events] en el orden en que se registraron, desde que la
  /// primera tarjeta se manejó aparte:
  /// - pasar a la tarjeta toma de lo disponible (nunca más de lo que hay);
  ///   devolver, del bolsillo (nunca más de lo que tiene);
  /// - un pago con la tarjeta sale de su bolsillo, y lo que falte, de lo
  ///   disponible;
  /// - lo demás entra o sale de lo disponible; si lo disponible queda en
  ///   negativo, se cubre con los bolsillos, para que el reparto nunca
  ///   invente dinero.
  ///
  /// Lo de una tarjeta antes de manejarla aparte (o de una vez anterior en
  /// que se manejó aparte) no cuenta para su bolsillo.
  static PocketSplit split({
    required Money balance,
    required Iterable<DebitCard> cards,
    required Iterable<PocketEvent> events,
  }) {
    final code = balance.currencyCode;
    final since = {
      for (final c in cards)
        if (c.separateSince case final s? when !c.isArchived) c.id: s,
    };
    if (since.isEmpty) {
      return PocketSplit(available: balance, pockets: const {});
    }
    final start = since.values.reduce((a, b) => a.isBefore(b) ? a : b);
    final later = [
      for (final e in events)
        if (!e.at.isBefore(start)) e,
    ];
    // Orden estable: misma hora → el orden en que llegaron.
    final ordered = [for (var i = 0; i < later.length; i++) (i, later[i])]
      ..sort((a, b) {
        final byTime = a.$2.at.compareTo(b.$2.at);
        return byTime != 0 ? byTime : a.$1.compareTo(b.$1);
      });

    var available = balance.minor;
    for (final e in later) {
      if (!e.isMove) available -= e.amount;
    }
    final pockets = {for (final id in since.keys) id: 0};
    bool open(String? cardId, DateTime at) {
      final s = since[cardId];
      return s != null && !at.isBefore(s);
    }

    void cover() {
      for (final id in pockets.keys) {
        if (available >= 0) return;
        final take = _min(pockets[id]!, -available);
        pockets[id] = pockets[id]! - take;
        available += take;
      }
    }

    for (final (_, e) in ordered) {
      final card = e.cardId;
      if (e.isMove) {
        if (!open(card, e.at)) continue;
        if (e.amount > 0) {
          final take = _min(e.amount, available < 0 ? 0 : available);
          available -= take;
          pockets[card!] = pockets[card]! + take;
        } else {
          final give = _min(-e.amount, pockets[card!]!);
          pockets[card] = pockets[card]! - give;
          available += give;
        }
      } else if (open(card, e.at)) {
        if (e.amount < 0) {
          final fromPocket = _min(-e.amount, pockets[card!]!);
          pockets[card] = pockets[card]! - fromPocket;
          available += e.amount + fromPocket;
          cover();
        } else {
          pockets[card!] = pockets[card]! + e.amount;
        }
      } else {
        available += e.amount;
        cover();
      }
    }
    return PocketSplit(
      available: Money(available, code),
      pockets: {
        for (final MapEntry(:key, :value) in pockets.entries)
          key: Money(value, code),
      },
    );
  }

  /// Valida pasar [amount] al bolsillo de [card] (o devolverlo a la cuenta
  /// si [toCard] es falso) con el reparto actual [split].
  static void checkMove(
    PocketSplit split,
    DebitCard card,
    Money amount, {
    required bool toCard,
  }) {
    if (card.separateSince == null || card.isArchived) {
      throw DomainException(
        'La tarjeta "${card.label}" no se maneja aparte. Actívalo en la '
        'tarjeta para tener su bolsillo.',
      );
    }
    if (!amount.isPositive) {
      throw const DomainException('Escribe un importe mayor que cero.');
    }
    if (amount.currencyCode != split.available.currencyCode) {
      throw const DomainException('El bolsillo usa la moneda de su cuenta.');
    }
    final limit = toCard ? split.available : split.pocketOf(card.id);
    if (amount.minor > limit.minor) {
      throw DomainException(
        toCard
            ? 'Solo hay ${MoneyFormatter.format(limit)} disponibles en la cuenta.'
            : 'El bolsillo de la tarjeta solo tiene ${MoneyFormatter.format(limit)}.',
      );
    }
  }

  static int _min(int a, int b) => a < b ? a : b;
}
