import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/accounts/payment_key.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  PaymentKey parse(PaymentKeyType type, String text) =>
      PaymentKey.parse(type, text);

  Matcher rejects() => throwsA(isA<DomainException>());

  group('Llave Bre-B (D96)', () {
    test('el celular se guarda con sus 10 dígitos, sin el +57', () {
      for (final text in [
        '3001234567',
        '300 123 4567',
        '300-123-4567',
        '+57 300 123 4567',
        '573001234567',
      ]) {
        expect(parse(PaymentKeyType.phone, text).value, '3001234567');
      }
      expect(() => parse(PaymentKeyType.phone, '6011234567'), rejects());
      expect(() => parse(PaymentKeyType.phone, '30012345'), rejects());
      expect(() => parse(PaymentKeyType.phone, '300123456a'), rejects());
    });

    test('el documento, solo sus números', () {
      expect(
        parse(PaymentKeyType.document, '1.020.304.050').value,
        '1020304050',
      );
      expect(() => parse(PaymentKeyType.document, 'CC 123'), rejects());
      expect(() => parse(PaymentKeyType.document, '12'), rejects());
    });

    test('el correo, en minúsculas', () {
      expect(
        parse(PaymentKeyType.email, ' Ana.Perez@Correo.co ').value,
        'ana.perez@correo.co',
      );
      expect(() => parse(PaymentKeyType.email, 'ana@correo'), rejects());
      expect(() => parse(PaymentKeyType.email, 'ana correo.co'), rejects());
    });

    test('la alfanumérica lleva @ y no tiene espacios', () {
      expect(parse(PaymentKeyType.alias, 'Camilo2025').value, '@Camilo2025');
      expect(parse(PaymentKeyType.alias, '@Camilo2025').value, '@Camilo2025');
      expect(() => parse(PaymentKeyType.alias, '@Camilo 2025'), rejects());
      expect(() => parse(PaymentKeyType.alias, '@'), rejects());
    });

    test('vacía no es una llave', () {
      for (final type in PaymentKeyType.values) {
        expect(() => parse(type, '  '), rejects());
      }
    });

    test('en pantalla no queda completa a la vista', () {
      expect(parse(PaymentKeyType.phone, '3001234567').masked, '•••• 4567');
      expect(parse(PaymentKeyType.document, '1020304050').masked, '•••• 4050');
      expect(
        parse(PaymentKeyType.email, 'ana@correo.co').masked,
        'a•••@correo.co',
      );
      expect(parse(PaymentKeyType.alias, '@Camilo2025').masked, '@Camilo2025');
    });

    test('solo en bancos y billeteras en pesos colombianos', () {
      for (final kind in [
        AccountKind.bank,
        AccountKind.savings,
        AccountKind.checking,
        AccountKind.wallet,
      ]) {
        expect(PaymentKey.allowedFor(kind, 'COP'), isTrue, reason: kind.name);
        expect(PaymentKey.allowedFor(kind, 'USD'), isFalse, reason: kind.name);
      }
      for (final kind in [
        AccountKind.cash,
        AccountKind.creditCard,
        AccountKind.bankLoan,
        AccountKind.personPayable,
      ]) {
        expect(PaymentKey.allowedFor(kind, 'COP'), isFalse, reason: kind.name);
      }
    });

    test('lo guardado se lee igual, y un tipo que ya no existe se ignora', () {
      expect(
        PaymentKey.stored('phone', '3001234567'),
        parse(PaymentKeyType.phone, '3001234567'),
      );
      expect(PaymentKey.stored('fax', '123'), isNull);
      expect(PaymentKey.stored(null, '123'), isNull);
      expect(PaymentKey.stored('phone', null), isNull);
    });
  });
}
