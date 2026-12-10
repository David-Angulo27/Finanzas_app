import 'package:finanzas_app/app/theme/app_theme.dart';
import 'package:finanzas_app/app/theme/capture_colors.dart';
import 'package:finanzas_app/app/theme/finance_colors.dart';
import 'package:finanzas_app/app/theme/look_palette.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final (name, theme, capture) in [
    ('claro', AppTheme.light(), CaptureColors.light),
    ('oscuro', AppTheme.dark(), CaptureColors.dark),
  ]) {
    test('el violeta de la captura se lee bien en modo $name', () {
      expect(theme.extension<CaptureColors>(), same(capture));
      final scheme = theme.colorScheme;
      final card = scheme.surfaceContainerLow;
      final finance = theme.extension<FinanceColors>()!;
      final pairs = <String, (Color, Color)>{
        'texto del botón': (capture.onAccent, capture.accent),
        'título en la bandeja': (capture.textStrong, capture.surface),
        'secundario en la bandeja': (capture.textSoft, capture.surface),
        'acento en la bandeja': (capture.accent, capture.surface),
        'acento sobre el fondo': (capture.accent, scheme.surface),
        'acento sobre una tarjeta': (capture.accent, card),
        'aviso sobre una tarjeta': (finance.warning, card),
      };
      for (final MapEntry(:key, value: (text, background)) in pairs.entries) {
        expect(
          LookStyle.contrast(text, background),
          greaterThanOrEqualTo(4.5),
          reason: key,
        );
      }
    });
  }
}
