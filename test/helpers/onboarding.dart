import 'package:finanzas_app/features/onboarding/presentation/onboarding_hero.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Botón "Omitir" del recorrido inicial: si se ve, el recorrido está abierto.
final onboardingSkip = find.byKey(const Key('onboarding-skip'));

/// De la bienvenida al paso de la cuenta con "Siguiente", pasando por las
/// pantallas de lo que hace la app (D110).
Future<void> nextToAccountStep(WidgetTester tester) async {
  for (var i = 0; i < OnboardingSteps.account; i++) {
    await tester.tap(find.byKey(const Key('onboarding-next')));
    await tester.pumpAndSettle();
  }
}

/// Termina el recorrido inicial sin configurar nada (D57, D95): "Omitir"
/// hasta el paso del PIN (si falta elegir la cuenta, el paso de Google la deja
/// "sin cuenta"; luego cada paso de configuración se omite) y "Continuar sin
/// PIN". [settle] reemplaza a `pumpAndSettle` en
/// pruebas que avanzan el trabajo real a mano.
Future<void> skipOnboarding(
  WidgetTester tester, {
  Future<void> Function()? settle,
}) async {
  final wait = settle ?? tester.pumpAndSettle;
  final noPin = find.byKey(const Key('onboarding-no-pin'));
  for (var i = 0; i < 8 && noPin.evaluate().isEmpty; i++) {
    await tester.tap(onboardingSkip);
    await wait();
  }
  await tester.tap(noPin);
  await wait();
}
