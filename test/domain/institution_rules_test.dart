import 'package:finanzas_app/domain/institutions/account_look.dart';
import 'package:finanzas_app/domain/institutions/institution.dart';
import 'package:finanzas_app/domain/institutions/institution_detector.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  (String?, CardNetwork?, DetectionConfidence?) read(String text) {
    final d = detectInstitution(text);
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
      for (final i in Institutions.all) {
        for (final text in [i.name, ...i.aliases, ...i.commonAliases]) {
          expect(read(text), (i.id, null, high), reason: text);
        }
      }
    });

    test('las iniciales del catálogo son dos mayúsculas', () {
      for (final i in Institutions.all) {
        if (i.initials case final s?) expect(s, matches(RegExp(r'^[A-Z]{2}$')));
      }
      // Coinciden con su propio logo: ícono genérico.
      expect(Institutions.byId('nu')!.initials, isNull);
      expect(Institutions.byId('paypal')!.initials, isNull);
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
