import 'dart:io';

import 'package:finanzas_app/app/theme/app_theme.dart';
import 'package:finanzas_app/domain/accounts/account.dart';
import 'package:finanzas_app/domain/categories/category.dart';
import 'package:finanzas_app/domain/institutions/account_look.dart';
import 'package:finanzas_app/domain/ledger/transaction.dart';
import 'package:finanzas_app/shared/emojis/hoymoni_emoji.dart';
import 'package:finanzas_app/shared/emojis/transaction_drawing.dart';
import 'package:finanzas_app/shared/widgets/emoji_view.dart';
import 'package:finanzas_app/shared/widgets/entity_avatar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('catálogo', () {
    test('cada dibujo tiene sus dos imágenes y no sobra ninguna', () {
      for (final dark in [false, true]) {
        final expected = {
          for (final e in HoymoniEmoji.values) e.asset(dark: dark),
        };
        final files = {
          for (final f in Directory(
            'assets/emojis/${dark ? 'dark' : 'light'}',
          ).listSync())
            f.path.replaceAll(r'\', '/'),
        };
        expect(files, expected);
      }
    });

    test('todo dibujo que se puede elegir se puede guardar', () {
      for (final e in HoymoniEmoji.forCategories) {
        expect(CategoryRules.cleanEmoji(e.emoji!), e.emoji, reason: e.name);
        // Lo que admite la columna de la base de datos.
        expect(e.emoji!.length, lessThanOrEqualTo(16));
        expect(HoymoniEmoji.of(e.emoji), e);
      }
    });

    test('ningún emoji corresponde a dos dibujos', () {
      final all = [
        for (final e in HoymoniEmoji.values) ...[?e.emoji, ...e.also],
      ].map((e) => e.replaceAll('\uFE0F', '')).toList();
      expect(all.toSet(), hasLength(all.length));
    });

    test('todas las categorías iniciales tienen dibujo', () {
      for (final (name, emoji) in [
        ...DefaultCategories.expense,
        ...DefaultCategories.income,
      ]) {
        expect(HoymoniEmoji.of(emoji), isNotNull, reason: name);
      }
    });

    test('reconoce un emoji con o sin su carácter invisible', () {
      expect(HoymoniEmoji.of('🍽'), HoymoniEmoji.alimentacion);
      expect(HoymoniEmoji.of('🍽️'), HoymoniEmoji.alimentacion);
      expect(HoymoniEmoji.of('🦜'), isNull);
      expect(HoymoniEmoji.of(null), isNull);
    });

    test('separa los emojis del texto sin perder nada', () {
      const text = 'Categoría: 🍽️ Alimentación · 🦜 Loro';
      final parts = HoymoniEmoji.split(text);
      expect(parts.map((p) => p.text).join(), text);
      expect(parts.map((p) => p.drawing), [
        null,
        HoymoniEmoji.alimentacion,
        null,
      ]);
    });

    test('todo movimiento sin categoría propia tiene su dibujo', () {
      for (final type in TransactionType.values) {
        final drawing = transactionDrawing(type);
        // Los que mueven dinero entre cuentas o deudas no llevan categoría.
        expect(drawing != null, type.showsPlainAmount, reason: type.name);
      }
      expect(
        transactionDrawing(TransactionType.transfer),
        HoymoniEmoji.transferencia,
      );
      expect(
        transactionDrawing(TransactionType.cardPayment),
        HoymoniEmoji.cuotaManejo,
      );
      expect(
        transactionDrawing(TransactionType.debtPayment),
        HoymoniEmoji.prestamo,
      );
      expect(
        transactionDrawing(TransactionType.bankLoanPayment),
        HoymoniEmoji.banco,
      );
    });

    test('no parte un emoji compuesto ni uno con tono de piel', () {
      for (final text in [
        '👨‍👩‍👧‍👦 Casa',
        '🤝🏽 Trato',
        '🏋️‍♀️ Gimnasio',
        '❤️‍🔥 Pasión',
      ]) {
        expect(HoymoniEmoji.split(text).single.drawing, isNull, reason: text);
      }
      expect(
        HoymoniEmoji.split('👨‍👩‍👧 Familia').first.drawing,
        HoymoniEmoji.familia,
      );
    });
  });

  group('en pantalla', () {
    Widget app(Widget child, {bool dark = false, double scale = 1}) =>
        MaterialApp(
          theme: dark ? AppTheme.dark() : AppTheme.light(),
          home: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Scaffold(body: Center(child: child)),
          ),
        );

    List<String> images(WidgetTester tester) => [
      for (final i in tester.widgetList<Image>(find.byType(Image)))
        (i.image as AssetImage).assetName,
    ];

    testWidgets('usa el juego de imágenes de cada tema', (tester) async {
      await tester.pumpWidget(app(EmojiIcon('🍽️')));
      expect(images(tester), ['assets/emojis/light/alimentacion.webp']);
      await tester.pumpWidget(app(EmojiIcon('🍽️'), dark: true));
      await tester.pumpAndSettle();
      expect(images(tester), ['assets/emojis/dark/alimentacion.webp']);
    });

    testWidgets('en un fondo al revés del tema, sigue al color de la letra', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(
          const EmojiText('🍽️ Comida', style: TextStyle(color: Colors.white)),
        ),
      );
      expect(images(tester), ['assets/emojis/dark/alimentacion.webp']);
    });

    testWidgets('un emoji que no está en el paquete se ve como siempre', (
      tester,
    ) async {
      await tester.pumpWidget(
        app(Column(children: [EmojiIcon('🦜'), const EmojiText('🦜 Loro')])),
      );
      expect(find.text('🦜'), findsOneWidget);
      expect(find.text('🦜 Loro'), findsOneWidget);
      expect(images(tester), isEmpty);
    });

    testWidgets('el lector de pantalla lee solo el nombre', (tester) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(app(const EmojiText('🍽️ Alimentación')));
      expect(find.bySemanticsLabel('Alimentación'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('un texto puede llevar un dibujo sin emoji antes', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        app(
          const EmojiText('Transferencia', leading: HoymoniEmoji.transferencia),
        ),
      );
      expect(images(tester), ['assets/emojis/light/transferencia.webp']);
      expect(find.bySemanticsLabel('Transferencia'), findsOneWidget);
      handle.dispose();
    });

    testWidgets('el dibujo crece con la letra del teléfono', (tester) async {
      for (final (scale, side) in [(1.0, 24.0), (2.0, 48.0)]) {
        await tester.pumpWidget(app(EmojiIcon('🏠'), scale: scale));
        expect(tester.getSize(find.byType(Image)), Size.square(side));
      }
    });

    testWidgets('una cuenta sin iniciales muestra el dibujo de su tipo', (
      tester,
    ) async {
      for (final (kind, file) in [
        (AccountKind.cash, 'efectivo'),
        (AccountKind.bank, 'banco'),
        (AccountKind.creditCard, 'cuota_manejo'),
        (AccountKind.bankLoan, 'prestamo'),
      ]) {
        await tester.pumpWidget(
          app(
            EntityAvatar(
              kind: kind,
              look: const AccountLook(),
              color: AccountLook.defaultColor,
            ),
          ),
        );
        expect(images(tester), ['assets/emojis/light/$file.webp']);
      }
    });
  });
}
