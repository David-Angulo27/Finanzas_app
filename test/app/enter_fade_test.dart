import 'package:finanzas_app/shared/widgets/enter_fade.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  double opacity(WidgetTester tester) =>
      tester.widget<FadeTransition>(find.byType(FadeTransition)).opacity.value;

  testWidgets('se arma invisible y el fundido empieza después del primer '
      'cuadro', (tester) async {
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: EnterFade(child: Text('Inicio')),
      ),
    );
    // Primer cuadro: el contenido existe pero aún no se ve.
    expect(find.text('Inicio'), findsOneWidget);
    expect(opacity(tester), 0);

    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(opacity(tester), inExclusiveRange(0, 1));
    await tester.pumpAndSettle();
    expect(opacity(tester), 1);
  });

  testWidgets('con "quitar animaciones" aparece de una vez', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: EnterFade(child: Text('Inicio')),
        ),
      ),
    );
    expect(opacity(tester), 1);
  });
}
