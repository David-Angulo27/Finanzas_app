import 'package:finanzas_app/app/floating_nav_bar.dart';
import 'package:finanzas_app/app/theme/app_theme.dart';
import 'package:finanzas_app/app/theme/report_chart_colors.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/core/year_month.dart';
import 'package:finanzas_app/features/reports/presentation/report_charts.dart';
import 'package:finanzas_app/shared/widgets/glass_app_bar.dart';
import 'package:finanzas_app/shared/widgets/page_list_view.dart';
import 'package:flutter/rendering.dart' show RenderBackdropFilter;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Barra de vidrio y gráficos de Informes (D80).
void main() {
  group('barra de vidrio', () {
    Future<void> pump(
      WidgetTester tester, {
      Widget? header,
      VoidCallback? onTap,
    }) => tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          extendBodyBehindAppBar: true,
          appBar: GlassAppBar(title: const Text('Título'), header: header),
          body: PageListView(
            padding: EdgeInsets.zero,
            children: [
              for (var i = 0; i < 40; i++)
                ListTile(title: Text('Fila $i'), onTap: onTap),
            ],
          ),
        ),
      ),
    );
    double bottomOf(WidgetTester tester) =>
        tester.getBottomLeft(find.byType(GlassAppBar)).dy;

    testWidgets('transparente arriba; difumina al desplazarse', (tester) async {
      await pump(tester);
      expect(find.byType(BackdropFilter), findsNothing);

      await tester.drag(find.byType(PageListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(
        find.ancestor(
          of: find.byType(BackdropFilter),
          matching: find.byType(ClipRect),
        ),
        findsWidgets,
      );
      expect(find.byType(BackdropFilter), findsOneWidget);

      await tester.drag(find.byType(PageListView), const Offset(0, 600));
      await tester.pumpAndSettle();
      expect(find.byType(BackdropFilter), findsNothing);
    });

    testWidgets('la lista empieza debajo, también con buscador', (
      tester,
    ) async {
      await pump(tester);
      expect(
        tester.getTopLeft(find.byType(ListTile).first).dy,
        bottomOf(tester),
      );
      await pump(tester, header: const SizedBox(height: 90));
      expect(bottomOf(tester), kToolbarHeight + 90);
      expect(
        tester.getTopLeft(find.byType(ListTile).first).dy,
        bottomOf(tester),
      );
    });

    testWidgets('un título largo se achica para caber, hasta un mínimo', (
      tester,
    ) async {
      Future<double?> sizeOf(String title, double width) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Center(
              child: SizedBox(
                width: width,
                child: Scaffold(appBar: GlassAppBar(title: Text(title))),
              ),
            ),
          ),
        );
        return tester.widget<Text>(find.text(title)).style?.fontSize;
      }

      // En las pruebas, cada letra mide lo mismo que su tamaño.
      expect(await sizeOf('Corto', 400), isNull);
      final fitted = (await sizeOf('Título de veinte let', 420))!;
      expect(fitted, allOf(greaterThan(17), lessThan(22)));
      expect(
        await sizeOf('Un nombre larguísimo ' * 4, 400),
        closeTo(17.2, 0.1),
      );
    });

    testWidgets('lo que se enfoca no queda escondido detrás', (tester) async {
      await pump(tester);
      await tester.drag(find.byType(PageListView), const Offset(0, -900));
      await tester.pumpAndSettle();
      // Una fila que ya pasó detrás de la barra.
      final hidden = find.byType(ListTile).evaluate().firstWhere((e) {
        final box = e.renderObject! as RenderBox;
        return box.localToGlobal(box.size.bottomLeft(Offset.zero)).dy > 0;
      });
      (hidden.renderObject! as RenderBox).showOnScreen();
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(find.byWidget(hidden.widget)).dy,
        greaterThanOrEqualTo(bottomOf(tester)),
      );
    });

    testWidgets('no se toca lo que pasa por detrás', (tester) async {
      var taps = 0;
      await pump(tester, onTap: () => taps++);
      await tester.drag(find.byType(PageListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(400, 20));
      await tester.pumpAndSettle();
      expect(taps, 0);
    });

    testWidgets(
      'con la isla, las dos barras difuminan una sola vez lo de detrás',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            // Como en el shell de las pestañas.
            home: BackdropGroup(
              child: Scaffold(
                extendBody: true,
                extendBodyBehindAppBar: true,
                appBar: const GlassAppBar(title: Text('Título')),
                body: PageListView(
                  padding: EdgeInsets.zero,
                  children: [
                    for (var i = 0; i < 40; i++)
                      ListTile(title: Text('Fila $i')),
                  ],
                ),
                bottomNavigationBar: FloatingNavBar(
                  selectedIndex: 0,
                  onSelected: (_) {},
                  items: const [
                    (
                      icon: Icons.home_outlined,
                      selectedIcon: Icons.home,
                      label: 'A',
                    ),
                    (
                      icon: Icons.receipt_long_outlined,
                      selectedIcon: Icons.receipt_long,
                      label: 'B',
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.drag(find.byType(PageListView), const Offset(0, -300));
        await tester.pumpAndSettle();

        final keys = tester
            .renderObjectList<RenderBackdropFilter>(find.byType(BackdropFilter))
            .map((r) => r.backdropKey)
            .toList();
        expect(keys, hasLength(2));
        expect(keys.first, isNotNull);
        expect(keys.toSet(), hasLength(1));
      },
    );
  });

  group('gráficos', () {
    Money cop(int major) => Money.major(major, 'COP');
    List<YearMonth> months(int count) => [
      for (var m = 1; m <= count; m++) YearMonth(2026, m),
    ];
    Future<void> pump(WidgetTester tester, Widget chart) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: SizedBox(width: 340, child: chart)),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }

    testWidgets('la línea se dibuja con uno, cero y negativos', (tester) async {
      for (final values in [
        [900000],
        [0],
        [0, 0, 0],
        [300000, -200000, 100000],
        [-5, -900000],
      ]) {
        await pump(
          tester,
          MonthLineChart(
            months: months(values.length),
            values: values.map(cop).toList(),
            tone: ReportChartColors.light.income,
            semanticsLabel: 'línea',
          ),
        );
      }
    });

    testWidgets('tocar una barra elige su mes', (tester) async {
      int? selected;
      await pump(
        tester,
        MonthBarChart(
          months: months(12),
          series: [
            ChartSeries(
              label: 'Gastos',
              tone: ReportChartColors.light.expense,
              values: [for (var i = 0; i < 12; i++) cop(i * 90000)],
            ),
          ],
          onSelect: (i) => selected = i,
          semanticsLabel: 'barras',
        ),
      );
      final box = tester.getRect(find.byType(MonthBarChart));
      await tester.tapAt(Offset(box.right - 4, box.center.dy));
      expect(selected, 11);
      await tester.tapAt(Offset(box.left + 2, box.center.dy));
      expect(selected, 0);
    });

    testWidgets('un porcentaje muy bajo se alcanza a ver', (tester) async {
      await pump(
        tester,
        ReportBar(value: 0.002, tone: ReportChartColors.light.expense),
      );
      final fill = find.descendant(
        of: find.byType(Align),
        matching: find.byType(Container),
      );
      expect(tester.getSize(fill.last).width, 8);
    });
  });
}
