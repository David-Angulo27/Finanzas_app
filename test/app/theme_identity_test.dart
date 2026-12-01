import 'package:finanzas_app/app/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Un tema nuevo en cada cambio del perfil haría que MaterialApp animara el
  // cambio de tema reconstruyendo toda la app en cada cuadro.
  test('los temas se construyen una sola vez', () {
    expect(AppTheme.light(), same(AppTheme.light()));
    expect(AppTheme.dark(), same(AppTheme.dark()));
  });
}
