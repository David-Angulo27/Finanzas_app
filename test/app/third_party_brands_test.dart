import 'dart:io';

import 'package:finanzas_app/app/theme/look_palette.dart';
import 'package:finanzas_app/domain/institutions/institution.dart';
import 'package:finanzas_app/shared/emojis/hoymoni_emoji.dart';
import 'package:flutter_test/flutter_test.dart';

/// La app no lleva logos de terceros (D63) ni el modo demo.
void main() {
  Iterable<File> files(String folder) =>
      Directory(folder).listSync(recursive: true).whereType<File>();

  test('ningún archivo de la app tiene nombre de una marca', () {
    const forbidden = [
      'mastercard', 'visa', 'amex', 'diners', 'contactless', 'bancolombia', //
      'wallet', 'gpay', 'googlepay', //
      'nequi', 'nubank', 'daviplata', 'davivienda', 'bbva',
    ];
    for (final folder in ['assets', 'lib', 'android/app/src', 'ios/Runner']) {
      for (final file in files(folder)) {
        final name = file.uri.pathSegments.last.toLowerCase();
        for (final brand in forbidden) {
          expect(name, isNot(contains(brand)), reason: file.path);
        }
      }
    }
  });

  test('las únicas imágenes incluidas son las de Hoymoni', () {
    // Aparte: la animación de entrada (de Hoymoni), los avatares (hechos
    // para la app), los emojis del catálogo (D83), los formatos de mensajes
    // (texto) y la tipografía, que es libre (OFL) y lleva su licencia.
    final fonts = files('assets/fonts').map((f) => f.uri.pathSegments.last);
    expect(
      fonts,
      everyElement(matches(r'^PlusJakartaSans-(\w+\.ttf|OFL\.txt)$')),
    );
    expect(fonts, contains('PlusJakartaSans-OFL.txt'));
    final emojis = {
      for (final e in HoymoniEmoji.values)
        for (final dark in [false, true]) e.asset(dark: dark),
    };
    final images = files('assets').where(
      (f) =>
          !f.path.endsWith('.json') &&
          !f.path.endsWith('.glb') &&
          !emojis.contains(f.path.replaceAll(r'\', '/')) &&
          !fonts.contains(f.uri.pathSegments.last),
    );
    expect(images.map((f) => f.uri.pathSegments.last), ['logo.png']);
  });

  test('solo main_demo.dart usa los datos de demostración', () {
    final users = [
      for (final file in files('lib'))
        if (file.path.endsWith('.dart') &&
            RegExp(r"import '[^']*(dev/demo_data|main_demo)")
                .hasMatch(file.readAsStringSync()))
          file.uri.pathSegments.last,
    ];
    expect(users, ['main_demo.dart']);
  });

  test('el texto se lee sobre todos los colores (4,5:1)', () {
    for (final color in LookColor.values) {
      final style = LookPalette.of(color);
      for (final background in [style.start, style.end]) {
        expect(
          LookStyle.contrast(style.on, background),
          greaterThanOrEqualTo(4.5),
          reason: color.label,
        );
      }
    }
  });
}
