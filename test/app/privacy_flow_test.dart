import 'package:drift/drift.dart' show Value;
import 'package:finanzas_app/app/app.dart';
import 'package:finanzas_app/app/di.dart';
import 'package:finanzas_app/app/floating_nav_bar.dart';
import 'package:finanzas_app/data/database/app_database.dart';
import 'package:finanzas_app/data/io/external_links.dart';
import 'package:finanzas_app/data/privacy/privacy_consent_repository.dart';
import 'package:finanzas_app/data/security/secure_store.dart';
import 'package:finanzas_app/domain/privacy/legal_info.dart';
import 'package:finanzas_app/domain/privacy/privacy_policy.dart';
import 'package:finanzas_app/features/backup/presentation/backup_page.dart';
import 'package:finanzas_app/features/privacy/presentation/privacy_consent_page.dart';
import 'package:finanzas_app/features/privacy/presentation/privacy_policy_page.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_notifications.dart';
import '../helpers/fake_security.dart';
import '../helpers/test_database.dart';

final class _FakeLinks implements ExternalLinks {
  bool hasMail = true;
  final mails = <String>[];

  @override
  Future<bool> mail(String address, {required String subject}) async {
    if (hasMail) mails.add(address);
    return hasMail;
  }

  @override
  Future<bool> sheet(Uri url) async => false;

  @override
  Future<bool> suggestions() async => false;
}

void main() {
  late AppDatabase db;
  late MemorySecureStore store;
  late _FakeLinks links;

  setUp(() {
    db = createTestDatabase();
    store = MemorySecureStore();
    links = _FakeLinks();
  });
  tearDown(() => db.close());

  final gate = find.byType(PrivacyConsentPage);
  final accept = find.byKey(const Key('privacy-accept'));
  final tick = find.byKey(const Key('privacy-tick'));

  /// Un teléfono en uso: con el recorrido hecho y entrando "sin cuenta".
  Future<void> pumpApp(
    WidgetTester tester, {
    bool accepted = false,
    double textScale = 1,
    Size size = const Size(1080, 2400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 2.5;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    await tester.runAsync(
      () => db
          .update(db.userProfileTable)
          .write(
            const UserProfileTableCompanion(onboardingCompleted: Value(true)),
          ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          ...securityOverrides(store: store, privacyAccepted: accepted),
          externalLinksProvider.overrideWithValue(links),
          notificationSchedulerProvider.overrideWithValue(
            FakeNotificationScheduler(),
          ),
        ],
        child: const FinanzasApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> openSettings(WidgetTester tester, String key) async {
    await tester.tap(
      find.descendant(
        of: find.byType(FloatingNavBar),
        matching: find.text('Ajustes'),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(Key(key)), 300);
    await tap(tester, find.byKey(Key(key)));
  }

  testWidgets('a quien ya usaba la app se le pide aceptar antes de seguir', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(gate, findsOneWidget);
    expect(find.text('Tu privacidad en Hoymoni'), findsOneWidget);
    expect(find.byType(FloatingNavBar), findsNothing);

    // Sin marcar la casilla no se puede aceptar.
    expect(tester.widget<CheckboxListTile>(tick).value, isFalse);
    expect(tester.widget<FilledButton>(accept).onPressed, isNull);
    await tap(tester, tick);
    await tap(tester, accept);
    expect(gate, findsNothing);
    expect(find.text('Dinero disponible'), findsOneWidget);
    expect(
      store.values[PrivacyConsentRepository.versionKey],
      PrivacyPolicy.version,
    );
    expect(store.values[PrivacyConsentRepository.dateKey], isNotNull);
  });

  testWidgets('si ya la aceptó, entra directo', (tester) async {
    await pumpApp(tester, accepted: true);
    expect(gate, findsNothing);
    expect(find.text('Dinero disponible'), findsOneWidget);
  });

  testWidgets('si la política cambió, avisa y la vuelve a pedir', (
    tester,
  ) async {
    store.values[PrivacyConsentRepository.versionKey] = '0.9';
    store.values[PrivacyConsentRepository.dateKey] = DateTime.utc(2026)
        .toIso8601String();
    await pumpApp(tester);
    expect(find.text('Cambió la Política de privacidad'), findsOneWidget);
    await tap(tester, tick);
    await tap(tester, accept);
    expect(gate, findsNothing);
    expect(
      store.values[PrivacyConsentRepository.versionKey],
      PrivacyPolicy.version,
    );
  });

  testWidgets('sin aceptarla, puede leerla, hacer una copia o borrar todo', (
    tester,
  ) async {
    await pumpApp(tester);
    await tap(tester, find.byKey(const Key('privacy-read')));
    expect(find.byType(PrivacyPolicyPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    await tap(tester, find.byKey(const Key('privacy-backup')));
    expect(find.byType(BackupPage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(gate, findsOneWidget);

    await tap(tester, find.byKey(const Key('erase-data')));
    await tester.tap(find.byKey(const Key('erase-backup-first')));
    await tester.pumpAndSettle();
    expect(find.byType(BackupPage), findsOneWidget);
  });

  testWidgets('cabe en pantallas pequeñas con letra grande', (tester) async {
    await pumpApp(tester, textScale: 2, size: const Size(800, 1420));
    await tap(tester, tick);
    await tap(tester, accept);
    expect(gate, findsNothing);
  });

  testWidgets('Ajustes: la política se lee completa y sin internet', (
    tester,
  ) async {
    await pumpApp(tester, accepted: true);
    await openSettings(tester, 'settings-privacy-policy');
    expect(
      find.textContaining('Versión ${PrivacyPolicy.version}'),
      findsOneWidget,
    );
    for (final section in PrivacyPolicy.sections) {
      await tester.scrollUntilVisible(
        find.text(section.title),
        300,
        scrollable: find.descendant(
          of: find.byType(PrivacyPolicyPage),
          matching: find.byType(Scrollable).first,
        ),
      );
    }
  });

  testWidgets('Contacto: abre el correo o copia la dirección', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await pumpApp(tester, accepted: true);
    await openSettings(tester, 'settings-contact');
    await tester.tap(find.text('Escribir'));
    await tester.pumpAndSettle();
    expect(links.mails, [LegalInfo.email]);

    links.hasMail = false;
    await tap(tester, find.byKey(const Key('settings-contact')));
    await tester.tap(find.text('Escribir'));
    await tester.pumpAndSettle();
    expect(copied, LegalInfo.email);
    expect(find.textContaining('copiamos la dirección'), findsOneWidget);
  });
}
