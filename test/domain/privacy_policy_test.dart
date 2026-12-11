import 'dart:io';

import 'package:finanzas_app/domain/account/account.dart';
import 'package:finanzas_app/domain/privacy/legal_info.dart';
import 'package:finanzas_app/domain/privacy/privacy_policy.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../tool/legal_pages.dart';

void main() {
  test('las páginas web dicen lo mismo que la app '
      '(dart run tool/legal_pages.dart)', () {
    legalPages().forEach((path, html) {
      expect(
        File(path).readAsStringSync().replaceAll('\r\n', '\n'),
        html,
        reason: path,
      );
    });
  });

  test('la política tiene lo que exige el Decreto 1377 de 2013 (art. 13)', () {
    final text = legalPages()['legal/politica-privacidad.html']!;
    for (final needed in [
      LegalInfo.responsible,
      LegalInfo.city,
      LegalInfo.address,
      LegalInfo.email,
      LegalInfo.phone,
      LegalInfo.effectiveDate,
      'Para qué se usan',
      'Tus derechos',
      'Superintendencia de Industria y Comercio',
      '10 días hábiles',
      '15 días hábiles',
      'base de datos de cuentas estará vigente',
      'Versión ${PrivacyPolicy.version}',
    ]) {
      expect(text, contains(needed));
    }
  });

  test('los marcadores por llenar se reconocen', () {
    expect(
      LegalInfo.pendingIn('De [CIUDAD] y [CORREO_CONTACTO], a[0] y [x].'),
      {'[CIUDAD]', '[CORREO_CONTACTO]'},
    );
  });

  test('una política que cambió dice qué cambió', () {
    expect(PrivacyPolicy.changes.isEmpty, PrivacyPolicy.version == '1.0');
    expect(
      PrivacyConsent(version: '0.9', acceptedAt: DateTime(2026)).isCurrent,
      isFalse,
    );
  });

  test('el correo se tapa en la pantalla de bloqueo', () {
    String? masked(String? email) =>
        AccountUser(uid: 'x', email: email).maskedEmail;
    expect(masked('ana.prueba@ejemplo.com'), 'an•••@ejemplo.com');
    expect(masked('yo@ejemplo.com'), 'y•••@ejemplo.com');
    expect(masked('sin-arroba'), isNull);
    expect(masked('@ejemplo.com'), isNull);
    expect(masked(null), isNull);
  });
}
