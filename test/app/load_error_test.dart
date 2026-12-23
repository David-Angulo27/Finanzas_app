import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/theme/app_theme.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/features/data_grid/presentation/data_grid_page.dart';
import 'package:finanzas_app/features/transactions/presentation/transactions_page.dart';
import 'package:finanzas_app/shared/widgets/dialogs.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/test_database.dart';

/// Si la lista de movimientos no carga, se ve un resumen corto: nunca el
/// detalle técnico del error.
void main() {
  late AppDatabase db;
  setUp(() => db = createTestDatabase());
  tearDown(() => db.close());

  const technical = 'SqliteException(11): database disk image is malformed';

  for (final (name, page, key) in [
    ('Movimientos', const TransactionsPage(), 'transactions-error'),
    ('Datos', const DataGridPage(), 'grid-error'),
  ]) {
    testWidgets('$name: el error se resume', (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            transactionsProvider.overrideWith(
              (ref) =>
                  Stream<List<TransactionView>>.error(StateError(technical)),
            ),
          ],
          child: MaterialApp(theme: AppTheme.light(), home: page),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(Key(key)), findsOneWidget);
      expect(find.text(unexpectedErrorMessage), findsOneWidget);
      expect(find.textContaining('Sqlite'), findsNothing);
    });
  }
}
