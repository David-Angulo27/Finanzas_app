import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/features/permissions/permission_texts.dart';
import 'package:finanzas_app/features/permissions/presentation/permissions_page.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xml/xml.dart';

import '../helpers/fake_capture.dart';
import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/settle.dart';
import '../helpers/test_database.dart';

/// Lo preparado para iPhone sin poder compilarlo (D74).
void main() {
  /// Las claves de un `.plist` y su valor, si es un texto.
  Map<String, String?> plist(String path) {
    final dict = XmlDocument.parse(File(path).readAsStringSync())
        .rootElement
        .childElements
        .single;
    final items = dict.childElements.toList();
    return {
      for (var i = 0; i < items.length; i += 2)
        items[i].innerText: items[i + 1].name.local == 'string'
            ? items[i + 1].innerText
            : items[i + 1].name.local,
    };
  }

  test('Info.plist explica cada permiso, con los textos de la app', () {
    final info = plist('ios/Runner/Info.plist');
    expect({
      for (final e in info.entries)
        if (e.key.endsWith('UsageDescription')) e.key: e.value,
    }, PermissionTexts.ios);
  });

  test(
    'el archivo de privacidad va dentro de la app y dice que no rastrea',
    () {
      final privacy = plist('ios/Runner/PrivacyInfo.xcprivacy');
      expect(privacy['NSPrivacyTracking'], 'false');
      final project = File('ios/Runner.xcodeproj/project.pbxproj')
          .readAsStringSync();
      // Definido, en la carpeta y copiado a la app.
      expect(
        'PrivacyInfo.xcprivacy in Resources'.allMatches(project).length,
        2,
      );
      expect(project, contains('path = PrivacyInfo.xcprivacy;'));
      expect(
        RegExp(r'Info\.plist \*/,\s+\w{24} /\* PrivacyInfo\.xcprivacy \*/,')
            .hasMatch(project),
        isTrue,
      );
    },
  );

  testWidgets('en iPhone, Permisos dice que la cámara se pide', (tester) async {
    tester.view.physicalSize = const Size(1080, 4800);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    final db = createTestDatabase();
    addTearDown(db.close);
    await tester.runAsync(
      () => db
          .update(db.userProfileTable)
          .write(
            const UserProfileTableCompanion(onboardingCompleted: Value(true)),
          ),
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            ...securityOverrides(),
            notificationSchedulerProvider.overrideWithValue(
              FakeNotificationScheduler(),
            ),
            captureBridgeProvider.overrideWithValue(
              FakeCaptureBridge(isSupported: false),
            ),
          ],
          child: const MaterialApp(home: PermissionsPage()),
        ),
      );
      await settleBackgroundTasks(tester);
      for (final note in [
        ...PermissionTexts.iosChoices,
        ...PermissionTexts.iosUnused,
      ]) {
        expect(find.text(note.title), findsOneWidget);
      }
      expect(find.text('Acceso a notificaciones'), findsNothing);
      expect(find.text(PermissionTexts.automaticTitle), findsNothing);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
