import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/domain/accounts/card_pocket.dart';
import 'package:finanzas_app/domain/accounts/debit_card.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:flutter_test/flutter_test.dart';

/// El bolsillo de una tarjeta débito (D104) solo reparte el saldo de la
/// cuenta: disponible + bolsillos = saldo, siempre, y nunca aparece dinero.
void main() {
  Money cop(int pesos) => Money(pesos * 100, 'COP');
  DateTime at(int minute) => DateTime(2026, 12, 23, 10, minute);

  DebitCard card(String id, {int? since, bool archived = false}) => DebitCard(
    id: id,
    accountId: 'banco',
    name: 'Débito $id',
    lastDigits: '1234',
    isArchived: archived,
    separateSince: since == null ? null : at(since),
  );

  PocketEvent move(int minute, String cardId, int pesos) =>
      PocketEvent.move(at: at(minute), cardId: cardId, amount: pesos * 100);
  PocketEvent line(int minute, int pesos, {String? cardId}) =>
      PocketEvent.line(at: at(minute), effect: pesos * 100, cardId: cardId);

  void expectAddsUp(PocketSplit split, Money balance) {
    final pockets = split.pockets.values.fold(0, (a, b) => a + b.minor);
    expect(split.available.minor + pockets, balance.minor);
    expect(split.pockets.values.every((p) => !p.isNegative), isTrue);
  }

  test('sin tarjetas aparte, todo es disponible (como siempre)', () {
    final split = CardPocketRules.split(
      balance: cop(500000),
      cards: [card('a')],
      events: [line(1, -20000, cardId: 'a')],
    );
    expect(split.available, cop(500000));
    expect(split.hasPockets, isFalse);
  });

  test('pasar a la tarjeta reparte el saldo sin cambiarlo', () {
    final balance = cop(500000);
    final split = CardPocketRules.split(
      balance: balance,
      cards: [card('a', since: 0)],
      events: [move(1, 'a', 100000)],
    );
    expect(split.available, cop(400000));
    expect(split.pocketOf('a'), cop(100000));
    expectAddsUp(split, balance);
  });

  test('un pago con la tarjeta sale de su bolsillo', () {
    // Saldo antes: 500.000. Pasó 100.000 y pagó 30.000 con la tarjeta.
    final balance = cop(470000);
    final split = CardPocketRules.split(
      balance: balance,
      cards: [card('a', since: 0)],
      events: [
        move(1, 'a', 100000),
        line(2, -30000, cardId: 'a'),
      ],
    );
    expect(split.pocketOf('a'), cop(70000));
    expect(split.available, cop(400000));
    expectAddsUp(split, balance);
  });

  test('si el bolsillo no alcanza, lo que falta sale de lo disponible', () {
    // Saldo antes: 500.000. Pasó 50.000 y pagó 80.000 con la tarjeta.
    final balance = cop(420000);
    final split = CardPocketRules.split(
      balance: balance,
      cards: [card('a', since: 0)],
      events: [
        move(1, 'a', 50000),
        line(2, -80000, cardId: 'a'),
      ],
    );
    expect(split.pocketOf('a'), cop(0));
    expect(split.available, cop(420000));
    expectAddsUp(split, balance);
  });

  test('un gasto sin la tarjeta sale de lo disponible', () {
    final balance = cop(460000);
    final split = CardPocketRules.split(
      balance: balance,
      cards: [card('a', since: 0)],
      events: [move(1, 'a', 100000), line(2, -40000)],
    );
    expect(split.pocketOf('a'), cop(100000));
    expect(split.available, cop(360000));
    expectAddsUp(split, balance);
  });

  test('si lo disponible no alcanza, se cubre con los bolsillos', () {
    // Saldo antes: 100.000. Pasó 80.000 y salió una transferencia de 50.000.
    final balance = cop(50000);
    final split = CardPocketRules.split(
      balance: balance,
      cards: [card('a', since: 0)],
      events: [move(1, 'a', 80000), line(2, -50000)],
    );
    expect(split.available, cop(0));
    expect(split.pocketOf('a'), cop(50000));
    expectAddsUp(split, balance);
  });

  test('no se pasa más de lo disponible ni se devuelve más del bolsillo', () {
    final balance = cop(100000);
    final split = CardPocketRules.split(
      balance: balance,
      cards: [card('a', since: 0)],
      events: [move(1, 'a', 150000), move(2, 'a', -500000)],
    );
    expect(split.available, cop(100000));
    expect(split.pocketOf('a'), cop(0));
    expectAddsUp(split, balance);
  });

  test('devolver a la cuenta vuelve a lo disponible', () {
    final balance = cop(300000);
    final split = CardPocketRules.split(
      balance: balance,
      cards: [card('a', since: 0)],
      events: [move(1, 'a', 100000), move(2, 'a', -40000)],
    );
    expect(split.pocketOf('a'), cop(60000));
    expect(split.available, cop(240000));
    expectAddsUp(split, balance);
  });

  test('lo de antes de manejarla aparte no cuenta para su bolsillo', () {
    // Una vez aparte (minuto 0 a 5), se unificó y se volvió a separar en el
    // minuto 10: el bolsillo empieza de cero.
    final balance = cop(400000);
    final split = CardPocketRules.split(
      balance: balance,
      cards: [card('a', since: 10)],
      events: [
        move(1, 'a', 100000),
        line(3, -20000, cardId: 'a'),
        move(11, 'a', 30000),
      ],
    );
    expect(split.pocketOf('a'), cop(30000));
    expect(split.available, cop(370000));
    expectAddsUp(split, balance);
  });

  test('una tarjeta archivada no tiene bolsillo: vuelve a lo disponible', () {
    final balance = cop(200000);
    final split = CardPocketRules.split(
      balance: balance,
      cards: [card('a', since: 0, archived: true)],
      events: [move(1, 'a', 100000)],
    );
    expect(split.hasPockets, isFalse);
    expect(split.available, balance);
  });

  test('varias tarjetas: cada una con su bolsillo', () {
    final balance = cop(490000);
    final split = CardPocketRules.split(
      balance: balance,
      cards: [card('a', since: 0), card('b', since: 2), card('c')],
      events: [
        move(1, 'a', 100000),
        move(3, 'b', 50000),
        line(4, -10000, cardId: 'b'),
        line(5, -5000, cardId: 'c'),
      ],
    );
    // 'c' no se maneja aparte: su pago sale de lo disponible.
    expect(split.pocketOf('a'), cop(100000));
    expect(split.pocketOf('b'), cop(40000));
    expect(split.pockets.containsKey('c'), isFalse);
    expectAddsUp(split, balance);
  });

  test('el orden de llegada no importa, sí la hora', () {
    final events = [line(2, -30000, cardId: 'a'), move(1, 'a', 100000)];
    final split = CardPocketRules.split(
      balance: cop(470000),
      cards: [card('a', since: 0)],
      events: events,
    );
    expect(split.pocketOf('a'), cop(70000));
  });

  group('checkMove', () {
    final split = PocketSplit(
      available: cop(100000),
      pockets: {'a': cop(20000)},
    );

    test('permite pasar hasta lo disponible y devolver hasta el bolsillo', () {
      CardPocketRules.checkMove(
        split,
        card('a', since: 0),
        cop(100000),
        toCard: true,
      );
      CardPocketRules.checkMove(
        split,
        card('a', since: 0),
        cop(20000),
        toCard: false,
      );
    });

    test('rechaza pasar más de lo disponible', () {
      expect(
        () => CardPocketRules.checkMove(
          split,
          card('a', since: 0),
          cop(100001),
          toCard: true,
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test('rechaza devolver más de lo que tiene el bolsillo', () {
      expect(
        () => CardPocketRules.checkMove(
          split,
          card('a', since: 0),
          cop(20001),
          toCard: false,
        ),
        throwsA(isA<DomainException>()),
      );
    });

    test('rechaza una tarjeta que no se maneja aparte o un importe cero', () {
      expect(
        () =>
            CardPocketRules.checkMove(split, card('a'), cop(10), toCard: true),
        throwsA(isA<DomainException>()),
      );
      expect(
        () => CardPocketRules.checkMove(
          split,
          card('a', since: 0),
          cop(0),
          toCard: true,
        ),
        throwsA(isA<DomainException>()),
      );
    });
  });
}
