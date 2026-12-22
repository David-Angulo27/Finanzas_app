import 'package:finanzas_app/core/money/currency.dart';
import 'package:finanzas_app/domain/capture/bank_signal.dart';
import 'package:finanzas_app/domain/institutions/account_look.dart';
import 'package:finanzas_app/domain/institutions/country.dart';
import 'package:finanzas_app/domain/institutions/institution.dart';
import 'package:finanzas_app/domain/institutions/institution_catalog.dart';
import 'package:finanzas_app/domain/institutions/institution_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  (String?, CardNetwork?, DetectionConfidence?) read(
    String text, {
    String country = Countries.home,
  }) {
    final d = detectInstitution(text, country: country);
    return (d.institution?.id, d.network, d.confidence);
  }

  const high = DetectionConfidence.high;
  const medium = DetectionConfidence.medium;

  group('detección de la entidad', () {
    for (final (text, id, network, confidence) in [
      ('New Bank', 'nu', null, high),
      ('nubank', 'nu', null, high),
      ('Nu', 'nu', null, high),
      ('nueva cuenta', null, null, null),
      ('Bancolombia Jóvenes', 'bancolombia', null, high),
      ('bancolonbia', 'bancolombia', null, medium),
      ('Davi Plata', 'daviplata', null, high),
      ('Mi Davi Plata', 'daviplata', null, high),
      ('Tarjeta Falabella CMR', 'falabella', null, high),
      ('Rappi', 'rappipay', null, high),
      ('Mi alcancía', null, null, null),
      ('Nu Mastercard', 'nu', CardNetwork.mastercard, high),
      ('Tarjeta Nu Mastercard', 'nu', CardNetwork.mastercard, high),
      ('BBVA visa gold', 'bbva', CardNetwork.visa, high),
      ('Banco de Bogotá', 'bogota', null, high),
      ('dale!', 'dale', null, high),
      ('AMEX', null, CardNetwork.amex, null),
      ('', null, null, null),
      ('🐷', null, null, null),
      // Nombres y palabras corrientes: nunca se suponen.
      ('Cuenta David', null, null, null),
      ('Dinero de viaje', null, null, null),
      ('New Balance', null, null, null),
      ('Plata de Davi', 'davivienda', null, medium),
      ('Arriendo Bogotá', 'bogota', null, medium),
    ]) {
      test('"$text"', () => expect(read(text), (id, network, confidence)));
    }

    test('cada nombre y alias del catálogo se reconoce con certeza', () {
      // Cada una en su país (D96): las internacionales, en todos.
      for (final i in Institutions.all) {
        for (final text in [i.name, ...i.aliases, ...i.commonAliases]) {
          // American Express es entidad y también franquicia.
          final (id, _, confidence) = read(
            text,
            country: i.country ?? Countries.home,
          );
          expect((id, confidence), (i.id, high), reason: text);
        }
      }
    });

    test('las iniciales del catálogo son dos mayúsculas', () {
      for (final i in Institutions.all) {
        if (i.initials case final s?) {
          expect(s, matches(RegExp(r'^[A-Z0-9]{2}$')), reason: i.id);
        }
      }
      // Coinciden con su propio logo: ícono genérico.
      expect(Institutions.byId('nu')!.initials, isNull);
      expect(Institutions.byId('paypal')!.initials, isNull);
    });
  });

  group('bancos por país (D96)', () {
    test('el mismo nombre es otro banco en otro país', () {
      expect(read('Banco Popular').$1, 'popular');
      expect(read('Banco Popular', country: 'DO').$1, 'do_popular');
      expect(read('Santander', country: 'ES').$1, 'es_santander');
      expect(read('Santander', country: 'MX').$1, 'mx_santander');
      // En Colombia no se supone un banco de otro país.
      expect(read('Banorte').$1, isNull);
    });

    test('Colombia: Fondo Nacional del Ahorro y la antigua Colpatria', () {
      expect(read('Fondo Nacional del Ahorro'), ('fna', null, high));
      expect(read('FNA'), ('fna', null, high));
      expect(read('Scotiabank Colpatria').$1, 'davivienda');
      expect(read('DAVIbank').$1, 'davivienda');
      // "Mi banco" es como muchos llaman a su cuenta, no Mibanco.
      expect(read('Mi banco').$1, isNull);
    });

    test('los id no se repiten y cada país existe', () {
      final ids = [for (final i in Institutions.all) i.id];
      expect(ids.toSet(), hasLength(ids.length));
      for (final i in Institutions.all) {
        if (!i.international) {
          expect(Countries.byCode(i.country), isNotNull, reason: i.id);
        }
      }
    });

    test('los alias ya van escritos como se comparan', () {
      for (final i in Institutions.all) {
        for (final a in [...i.aliases, ...i.commonAliases]) {
          expect(normalizeName(a), a, reason: i.id);
        }
      }
    });

    test('cada país propone sus bancos más conocidos', () {
      for (final c in Countries.all) {
        final local = [
          for (final i in Institutions.all)
            if (i.country == c.code) i,
        ];
        expect(local.length, greaterThanOrEqualTo(5), reason: c.name);
      }
    });

    test('cada moneda propone un país que la usa', () {
      for (final currency in Currencies.all) {
        expect(
          Countries.forCurrency(currency.code).currencyCode,
          currency.code,
          reason: currency.code,
        );
      }
      expect(Countries.forCurrency('COP').code, 'CO');
      expect(Countries.forCurrency('USD').code, 'US');
      expect(Countries.forCurrency('EUR').code, 'ES');
    });

    test('en los SMS solo se buscan Colombia y las internacionales', () {
      for (final i in Institutions.forMessages) {
        expect(i.country == 'CO' || i.international, isTrue, reason: i.id);
      }
      expect(
        Institutions.forMessages,
        isNot(contains(foreignInstitutions.first)),
      );
      expect(BankSignal.isBankSender('Bancolombia'), isTrue);
      expect(BankSignal.isBankSender('Banorte'), isFalse);
    });
  });

  test('iniciales de "Otra entidad"', () {
    expect(initialsOf('Banco Aurora'), 'AU');
    expect(initialsOf('Mi alcancía'), 'AL');
    expect(initialsOf('Cooperativa Los Andes'), 'CL');
    expect(initialsOf('Cuenta de ahorros'), 'CD');
    expect(initialsOf('X'), 'X');
    expect(initialsOf('🐷'), isNull);
  });

  group('elección en el formulario', () {
    test('lo reconocido se aplica y cambia con el nombre', () {
      var d = const LookDraft().detected(detectInstitution('Nequi'));
      expect((d.institution?.id, d.color), ('nequi', LookColor.violeta));
      d = d.detected(detectInstitution('Mi alcancía'));
      expect((d.institution, d.color), (null, LookColor.grafito));
    });

    test('un error de escritura no aplica nada hasta confirmar', () {
      final d = const LookDraft().detected(detectInstitution('bancolonbia'));
      expect((d.institution, d.color), (null, LookColor.grafito));
    });

    test('lo elegido a mano nunca se sobrescribe', () {
      final d = const LookDraft()
          .withInstitution(Institutions.byId('lulo'))
          .withColor(LookColor.sol)
          .withNetwork(null)
          .detected(detectInstitution('Nu Mastercard'));
      expect(d.institution?.id, 'lulo');
      expect(d.color, LookColor.sol);
      expect(d.network, isNull);
      final look = d.toLook('Nu Mastercard');
      expect((look.institutionManual, look.colorManual), (true, true));
    });

    test('"Otra entidad" a mano tampoco', () {
      final d = const LookDraft()
          .withInstitution(null)
          .detected(detectInstitution('Nequi'));
      expect(d.institution, isNull);
      expect(d.toLook('Nequi').initials, 'NE');
    });

    test('guardar y volver a abrir conserva la elección', () {
      final look = const LookDraft()
          .withInstitution(null)
          .withCustomName('Banco Aurora')
          .withColor(LookColor.cielo)
          .toLook('Viajes');
      expect(look.initials, 'AU');
      final again = LookDraft.from(
        look,
        institutionName: 'Banco Aurora',
      ).detected(detectInstitution('Nequi'));
      expect(again.institution, isNull);
      expect(again.color, LookColor.cielo);
      expect(again.institutionName(), 'Banco Aurora');
    });

    test('el efectivo no lleva entidad', () {
      final look = const LookDraft()
          .detected(detectInstitution('Nequi'))
          .toLook('Efectivo', isCash: true);
      expect((look.institutionId, look.initials), (null, null));
      expect(look.color, AccountLook.cashColor);
    });
  });

  test('cuentas anteriores: "Banco o entidad" manda sobre el nombre', () {
    final look = AccountLook.detected(
      name: 'Nómina Visa',
      institution: 'Davivienda',
      isCard: true,
    );
    expect(look.institutionId, 'davivienda');
    expect((look.initials, look.color), ('DV', LookColor.carmesi));
    expect(look.network, CardNetwork.visa);
    expect((look.institutionManual, look.colorManual), (true, false));

    final other = AccountLook.detected(name: 'Mi alcancía');
    expect((other.institutionId, other.initials), (null, 'AL'));
    expect(other.color, LookColor.grafito);
  });
}
