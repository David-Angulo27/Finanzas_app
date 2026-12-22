import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/reference_rates.dart';
import 'package:finanzas_app/core/clock.dart';
import 'package:finanzas_app/core/local_date.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/repositories/drift_profile_repository.dart';
import 'package:finanzas_app/data/repositories/drift_reference_rates_repository.dart';
import 'package:finanzas_app/domain/rates/reference_rates.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_rates.dart';
import '../helpers/test_database.dart';

void main() {
  late AppDatabase db;
  late DriftReferenceRatesRepository repo;

  setUp(() {
    db = createTestDatabase();
    repo = DriftReferenceRatesRepository(db);
  });
  tearDown(() => db.close());

  test('la base nueva trae todo el catálogo de monedas (D93)', () async {
    final codes = await db.select(db.currencyTable).map((r) => r.code).get();
    expect(codes, hasLength(28));
    expect(codes, containsAll(['COP', 'MXN', 'CLP', 'GBP', 'CAD']));
  });

  test('reemplaza todo de una vez y recuerda cuándo', () async {
    expect(await repo.lastFetchedAt(), isNull);
    final at = DateTime(2026, 12, 22, 9);
    await repo.replaceAll([trm(4000)], at: at);
    await repo.replaceAll([
      trm(3405),
      ReferenceLeg(
        code: 'EUR',
        perUsdMicros: 934050,
        date: LocalDate(2026, 12, 21),
        provider: 'ECB',
      ),
    ], at: at.add(const Duration(hours: 1)));
    final legs = await repo.watch().first;
    expect(legs.keys, unorderedEquals(['COP', 'EUR']));
    expect(legs['COP']!.perUsdMicros, 3405000000);
    expect(await repo.lastFetchedAt(), at.add(const Duration(hours: 1)));
  });

  group('Al abrir la app', () {
    late FakeRatesSource source;
    late ProviderContainer container;

    setUp(() {
      source = FakeRatesSource([trm(4000)]);
      container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          referenceRatesSourceProvider.overrideWithValue(source),
          clockProvider.overrideWithValue(
            FixedClock(DateTime(2026, 12, 22, 9)),
          ),
        ],
      );
    });
    tearDown(() => container.dispose());

    ReferenceRatesUpdater updater() =>
        container.read(referenceRatesUpdaterProvider);

    test('las pide una vez al día', () async {
      await updater().refreshIfDue();
      await updater().refreshIfDue();
      expect(source.calls, 1);
      expect((await repo.watch().first)['COP']!.provider, 'BANREP');
    });

    test('apagadas, no sale a internet', () async {
      await DriftProfileRepository(db).setAutoExchangeRates(enabled: false);
      await updater().refreshIfDue();
      expect(source.calls, 0);
    });

    test('sin internet conserva las que tenía y no falla', () async {
      await repo.replaceAll([trm(3900)], at: DateTime(2026, 12, 20));
      source.fail = true;
      await updater().refreshIfDue();
      expect(await updater().refreshNow(), RefreshOutcome.failed);
      expect((await repo.watch().first)['COP']!.perUsdMicros, 3900000000);
    });
  });
}
