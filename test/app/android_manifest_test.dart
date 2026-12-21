import 'dart:io';

import 'package:finanzas_app/domain/capture/capture_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

/// Lo que Google Play revisa del manifiesto (D76).
void main() {
  final manifest = XmlDocument.parse(
    File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
  );
  Iterable<String?> names(String element) => manifest
      .findAllElements(element)
      .map((e) => e.getAttribute('android:name'));

  test('de los SMS solo se piden recibir y leer', () {
    expect(
      names('uses-permission')
          .where((n) => RegExp('SMS|MMS|WAP|CALL_LOG|PHONE').hasMatch(n ?? '')),
      unorderedEquals([
        'android.permission.RECEIVE_SMS',
        'android.permission.READ_SMS',
      ]),
    );
  });

  test('el calendario se abre con el evento lleno, sin permisos (D86)', () {
    expect(
      names('uses-permission').where((n) => (n ?? '').contains('CALENDAR')),
      isEmpty,
    );
    final insert = manifest
        .findAllElements('queries')
        .single
        .findElements('intent')
        .where(
          (i) =>
              i.getElement('action')?.getAttribute('android:name') ==
              'android.intent.action.INSERT',
        );
    expect(
      insert.single.getElement('data')?.getAttribute('android:mimeType'),
      'vnd.android.cursor.dir/event',
    );
  });

  test('la batería se explica, no se pide el permiso restringido', () {
    expect(
      names('uses-permission'),
      isNot(
        contains('android.permission.REQUEST_IGNORE_BATTERY_OPTIMIZATIONS'),
      ),
    );
  });

  test('el teléfono deja ver justo las apps de bancos que se ofrecen', () {
    expect(names('package').toSet(), ListenedApps.banks.keys.toSet());
    expect(ListenedApps.banks.keys.where(ListenedApps.isMessaging), isEmpty);
  });

  test('ni la telemetría de ML Kit ni Firebase arrancan con la app', () {
    for (final name in [
      'com.google.android.datatransport.runtime.backends'
          '.TransportBackendDiscovery',
      'com.google.mlkit.common.internal.MlKitInitProvider',
      'com.google.firebase.provider.FirebaseInitProvider',
    ]) {
      final found = manifest.descendantElements.where(
        (e) => e.getAttribute('android:name') == name,
      );
      expect(found.single.getAttribute('tools:node'), 'remove', reason: name);
    }
  });
}
