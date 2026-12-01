import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart' show SqliteException;
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/domain/profile/user_profile.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DriftProfileRepository repo;

  setUp(() {
    db = createTestDatabase();
    repo = DriftProfileRepository(db);
  });

  tearDown(() => db.close());

  test('la base de datos nueva trae las monedas COP, USD y EUR', () async {
    final codes = await db.select(db.currencyTable).map((r) => r.code).get();
    expect(codes, containsAll(['COP', 'USD', 'EUR']));
  });

  test('perfil inicial: sin configurar, en COP, tema del sistema', () async {
    final p = await repo.get();
    expect(p.onboardingCompleted, isFalse);
    expect(p.displayName, isNull);
    expect(p.mainCurrencyCode, 'COP');
    expect(p.themePreference, ThemePreference.system);
  });

  test('completar la configuración guarda los datos', () async {
    await repo.completeOnboarding(
      displayName: '  David  ',
      avatarKey: 'emoji:🍄',
    );
    final p = await repo.get();
    expect(p.onboardingCompleted, isTrue);
    expect(p.displayName, 'David', reason: 'se eliminan espacios');
    expect(p.avatarKey, 'emoji:🍄');
    expect(p.mainCurrencyCode, 'COP', reason: 'se cambia en Ajustes');
  });

  test('omitir la configuración conserva los valores por defecto', () async {
    await repo.completeOnboarding();
    final p = await repo.get();
    expect(p.onboardingCompleted, isTrue);
    expect(p.displayName, isNull);
    expect(p.mainCurrencyCode, 'COP');
  });

  test('el tema se guarda y se observa en vivo', () async {
    final emitted = <ThemePreference>[];
    final sub = repo.watch().listen((p) => emitted.add(p.themePreference));
    await pumpEventQueue();
    await repo.updateThemePreference(ThemePreference.dark);
    await pumpEventQueue();
    await sub.cancel();
    expect(emitted, [ThemePreference.system, ThemePreference.dark]);
  });

  test('integridad: no se puede asignar una moneda inexistente', () async {
    await expectLater(
      repo.updateMainCurrency('XXX'),
      throwsA(isA<SqliteException>()),
    );
  });

  test('integridad: solo puede existir un perfil', () async {
    await expectLater(
      db
          .into(db.userProfileTable)
          .insert(UserProfileTableCompanion.insert(id: const Value(2))),
      throwsA(isA<SqliteException>()),
    );
  });
}
