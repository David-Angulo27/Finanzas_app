// Genera una imagen de los gráficos de Informes con casos difíciles y cifras
// inventadas (D80). No es parte de la suite de pruebas:
//   flutter test tool/report_charts_preview_test.dart --dart-define=OUT=<carpeta>
import 'dart:io';
import 'dart:ui' as ui;

import 'package:finanzas_app/app/theme/app_theme.dart';
import 'package:finanzas_app/app/theme/report_chart_colors.dart';
import 'package:finanzas_app/core/money/money.dart';
import 'package:finanzas_app/core/year_month.dart';
import 'package:finanzas_app/features/reports/presentation/report_charts.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Money cop(int major) => Money.major(major, 'COP');

List<YearMonth> months(int count) {
  var m = YearMonth(2026, 11);
  final list = [m];
  while (list.length < count) {
    list.insert(0, m = m.previous);
  }
  return list;
}

void main() {
  testWidgets('gráficos de Informes', (tester) async {
    const out = String.fromEnvironment('OUT');
    if (out.isEmpty) return;
    tester.view.physicalSize = const Size(760 * 2, 1180 * 2);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final jakarta = FontLoader('PlusJakartaSans');
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold', 'ExtraBold']) {
        jakarta.addFont(
          File('assets/fonts/PlusJakartaSans-$w.ttf')
              .readAsBytes()
              .then(ByteData.sublistView),
        );
      }
      await jakarta.load();
    });

    for (final dark in [false, true]) {
      final key = GlobalKey();
      final c = dark ? ReportChartColors.dark : ReportChartColors.light;
      Widget flows(List<int> income, List<int> expense, {int? selected}) =>
          MonthBarChart(
            months: months(income.length),
            series: [
              ChartSeries(
                label: 'Ingresos',
                tone: c.income,
                values: income.map(cop).toList(),
              ),
              ChartSeries(
                label: 'Gastos',
                tone: c.expense,
                values: expense.map(cop).toList(),
              ),
            ],
            selected: selected ?? income.length - 1,
            onSelect: (_) {},
            semanticsLabel: '',
          );
      Widget line(List<int> values, ReportTone tone) => MonthLineChart(
        months: months(values.length),
        values: values.map(cop).toList(),
        tone: tone,
        selected: values.length - 1,
        onSelect: (_) {},
        semanticsLabel: '',
      );
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: dark ? AppTheme.dark() : AppTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                child: Wrap(
                  spacing: 16,
                  runSpacing: 16,
                  children: [
                    for (final chart in [
                      flows(
                        [2100000, 2100000, 2350000, 2100000, 2480000, 2100000],
                        [1890000, 2240000, 1640000, 2090000, 1980000, 1310000],
                      ),
                      flows(
                        [
                          for (var i = 0; i < 12; i++)
                            i == 3 ? 0 : 1900000 + i * 70000,
                        ],
                        [
                          for (var i = 0; i < 12; i++)
                            i == 3 ? 0 : 900000 + i * i * 14000,
                        ],
                        selected: 7,
                      ),
                      flows([850000, 1200000, 950000], [40000, 1180000, 3000]),
                      line([900000], c.income),
                      line([
                        400000,
                        1250000,
                        1100000,
                        1900000,
                        1850000,
                        2600000,
                      ], c.income),
                      line([300000, -200000, -450000, 350000], c.income),
                      line([0, 0, 0], c.expense),
                      line([
                        for (var i = 0; i < 12; i++) 2400000 - i * 170000,
                      ], c.expense),
                    ])
                      Container(
                        width: 361,
                        padding: const EdgeInsets.all(16),
                        color: c.card,
                        child: chart,
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final png = await (await boundary.toImage(pixelRatio: 1.5))
            .toByteData(format: ui.ImageByteFormat.png);
        await File('$out/graficos-${dark ? 'oscuro' : 'claro'}.png')
            .writeAsBytes(png!.buffer.asUint8List(), flush: true);
      });
    }
  });
}
