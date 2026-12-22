import 'package:finanzas_app/domain/capture/capture_settings.dart';
import 'package:flutter_test/flutter_test.dart';

/// Presentación de "Movimientos detectados" en Inicio (D97).
void main() {
  test('sale como máximo 3 veces', () {
    for (final (shows, expected) in [(0, true), (2, true), (3, false)]) {
      expect(
        CapturePreferences(homeIntroShows: shows).showsHomeIntro,
        expected,
        reason: '$shows',
      );
    }
  });

  test('no sale si ya abrió la bandeja', () {
    final prefs = CapturePreferences(inboxOpenedAt: DateTime(2026, 12, 1));
    expect(prefs.knowsInbox, isTrue);
    expect(prefs.showsHomeIntro, isFalse);
  });
}
