import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/errors.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ícono de una categoría propia', () {
    test('acepta un solo emoji, también compuesto, con tono o bandera', () {
      for (final e in ['🍕', '☕', '✈️', '👨‍👩‍👧', '👍🏽', '🇨🇴']) {
        expect(CategoryRules.cleanEmoji(e), e, reason: e);
      }
      expect(CategoryRules.cleanEmoji('  🍕 '), '🍕', reason: 'sin espacios');
    });

    test('rechaza vacío, texto, varios emojis o una bandera incompleta', () {
      expect(
        () => CategoryRules.cleanEmoji('  '),
        throwsA(
          isA<DomainException>().having(
            (e) => e.message,
            'message',
            'Elige un ícono.',
          ),
        ),
      );
      for (final e in ['a', 'ab', 'a🍕', '🍕🍔', '🍕 🍔', '1', '🇨']) {
        expect(
          () => CategoryRules.cleanEmoji(e),
          throwsA(isA<DomainException>()),
          reason: e,
        );
      }
    });
  });

  group('categoría "Cuota de manejo" (la usan los cobros automáticos)', () {
    const fee = Category(
      id: 'c1',
      name: DefaultCategories.cardFee,
      kind: CategoryKind.expense,
      emoji: '💳',
    );
    const mine = Category(
      id: 'c2',
      name: 'Mascotas',
      kind: CategoryKind.expense,
      emoji: '🐶',
    );

    test('está protegida; las demás no', () {
      expect(fee.isProtected, isTrue);
      expect(mine.isProtected, isFalse);
    });

    test('se le puede cambiar el ícono', () {
      expect(
        () => CategoryRules.checkEdit(
          fee,
          const CategoryInput(
            name: 'cuota de manejo',
            kind: CategoryKind.expense,
            emoji: '🏦',
          ),
        ),
        returnsNormally,
      );
    });

    test('no se le puede cambiar el nombre ni el tipo', () {
      for (final input in const [
        CategoryInput(
          name: 'Cuota tarjeta',
          kind: CategoryKind.expense,
          emoji: '💳',
        ),
        CategoryInput(
          name: DefaultCategories.cardFee,
          kind: CategoryKind.income,
          emoji: '💳',
        ),
      ]) {
        expect(
          () => CategoryRules.checkEdit(fee, input),
          throwsA(isA<DomainException>()),
        );
      }
    });

    test('una categoría propia sí se puede renombrar', () {
      expect(
        () => CategoryRules.checkEdit(
          mine,
          const CategoryInput(
            name: 'Mis mascotas',
            kind: CategoryKind.expense,
            emoji: '🐕',
          ),
        ),
        returnsNormally,
      );
    });
  });
}
