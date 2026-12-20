import 'dart:io';

import 'package:finanzas_app/domain/account/account.dart';
import 'package:finanzas_app/domain/backup/backup.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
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
    final text = legalPages()['docs/privacy.html']!;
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

  test('la de docs/ y la dirección de antes son la misma, y sin scripts', () {
    final pages = legalPages();
    expect(
      pages['legal/politica-privacidad.html']!.replaceAll(
        'eliminar-cuenta.html',
        'delete-account.html',
      ),
      pages['docs/privacy.html'],
    );
    for (final html in pages.values) {
      expect(html, isNot(contains('<script')));
    }
  });

  test('las secciones 1, 8 y la de menores no cambian sin revisarlas', () {
    String text(String title) => [
      for (final b
          in PrivacyPolicy.sections
              .singleWhere((s) => s.title.endsWith(title))
              .blocks)
        switch (b) {
          PolicyText(:final text) => text,
          PolicyList(:final items) => [
            for (final i in items) '${i.title}${i.text}',
          ].join(),
        },
    ].join();
    expect(text('Quién responde por tus datos'), contains(LegalInfo.address));
    expect(text('Tus derechos'), contains('máximo 15 días hábiles'));
    expect(
      text('Menores de edad'),
      startsWith('Hoymoni es para mayores de 18'),
    );
  });

  test('lo que exige Google para los SMS y para Drive', () {
    final text = legalPages()['docs/privacy.html']!;
    for (final needed in [
      'Mensajes SMS (recibir y leer)',
      'el texto completo no se guarda',
      'últimos 90 días',
      'Google API Services User Data Policy',
      'incluidos los requisitos de uso limitado',
      'las últimas 5 copias automáticas',
      'nunca los de las apps de mensajes',
      LegalInfo.deletePage,
    ]) {
      expect(text, contains(needed));
    }
  });

  test('dice lo que queda en el teléfono y cómo se protege (D79)', () {
    final text = legalPages()['docs/privacy.html']!;
    for (final needed in [
      'quedan las últimas ${BackupRules.safetyCopiesKept},',
      'a los ${deletedRetention.inDays} días',
      'no llevan contraseña',
      'Ahí no llevan un cifrado propio',
      'puede seguir dentro de ella',
      'si le ahorra batería a Hoymoni',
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
