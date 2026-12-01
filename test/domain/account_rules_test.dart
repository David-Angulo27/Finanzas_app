import 'package:finanzas_app/domain/account/account.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const user = AccountUser(
    uid: 'u1',
    displayName: '  Ana María Prueba ',
    email: 'ana@example.com',
  );

  group('Cuenta de Hoymoni (D56)', () {
    test('la bienvenida se muestra si no eligió o si la sesión ya no está', () {
      bool welcome(AccountMode mode, {bool known = true, AccountUser? u}) =>
          AccountRules.needsWelcome(mode: mode, sessionKnown: known, user: u);

      expect(welcome(AccountMode.undecided), isTrue);
      expect(welcome(AccountMode.local), isFalse);
      expect(welcome(AccountMode.google, u: user), isFalse);
      // Cerró sesión o Google la revocó: vuelve a la bienvenida.
      expect(welcome(AccountMode.google), isTrue);
      // Mientras Firebase no responde se asume la sesión guardada (sin
      // conexión se sigue entrando).
      expect(welcome(AccountMode.google, known: false), isFalse);
    });

    test('el modo guardado se lee; uno desconocido vuelve a preguntar', () {
      expect(AccountMode.byName('google'), AccountMode.google);
      expect(AccountMode.byName('local'), AccountMode.local);
      expect(AccountMode.byName(null), AccountMode.undecided);
      expect(AccountMode.byName('otro'), AccountMode.undecided);
    });

    test('nombre para mostrar y primer nombre', () {
      expect(user.label, 'Ana María Prueba');
      expect(user.firstName, 'Ana');
      const noName = AccountUser(uid: 'u2', email: 'x@example.com');
      expect(noName.label, 'x@example.com');
      expect(noName.firstName, isNull);
      expect(const AccountUser(uid: 'u3').label, 'Cuenta de Google');
    });

    test('mensajes de error claros; cancelar no muestra nada', () {
      expect(AccountRules.message(AuthErrorKind.cancelled), isNull);
      expect(AccountRules.message(AuthErrorKind.network), contains('conexión'));
      expect(
        AccountRules.message(AuthErrorKind.notConfigured),
        contains('sin cuenta'),
      );
      for (final kind in AuthErrorKind.values.skip(1)) {
        expect(AccountRules.message(kind), isNotEmpty);
      }
    });

    test('al fallar eliminar la cuenta, el mensaje aclara que no se borró '
        'nada; cancelar no muestra nada', () {
      expect(AccountRules.deleteMessage(AuthErrorKind.cancelled), isNull);
      expect(
        AccountRules.deleteMessage(AuthErrorKind.network),
        contains('internet'),
      );
      expect(
        AccountRules.deleteMessage(AuthErrorKind.wrongAccount),
        contains('misma'),
      );
      for (final kind in AuthErrorKind.values.skip(1)) {
        expect(
          AccountRules.deleteMessage(kind)!.toLowerCase(),
          contains('no se borró nada'),
        );
      }
    });
  });
}
