import 'package:finanzas_app/domain/profile/avatar_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('las 500 combinaciones se guardan y se leen igual, cada una con su '
      'clave', () {
    final keys = <String>{};
    for (final style in AvatarStyle.values) {
      for (var s = 0; s < AvatarConfig.options; s++) {
        for (var h = 0; h < AvatarConfig.options; h++) {
          for (var e = 0; e < AvatarConfig.options; e++) {
            final config = AvatarConfig(
              style: style,
              skinTone: s,
              hairColor: h,
              eyeColor: e,
            );
            expect(AvatarConfig.tryParse(config.key), config);
            keys.add(config.key);
          }
        }
      }
    }
    expect(keys, hasLength(4 * 5 * 5 * 5));
  });

  test('formato de la clave: tipo, versión, peinado y tres colores', () {
    const config = AvatarConfig(
      style: AvatarStyle.maleCurly,
      skinTone: 3,
      hairColor: 0,
      eyeColor: 1,
    );
    expect(config.key, 'voxel:1:male_curly:3:0:1');
  });

  test('una clave que no es de avatar voxel válido no se lee', () {
    for (final key in [
      null,
      'emoji:🍄', // avatar de antes: se sigue mostrando como emoji
      'voxel:2:male_curly:0:0:0', // versión desconocida
      'voxel:1:robot:0:0:0', // peinado desconocido
      'voxel:1:female_long:5:0:0', // fuera de rango
      'voxel:1:female_long:-1:0:0',
      'voxel:1:female_long:0:0', // faltan datos
      'voxel:1:female_long:a:0:0',
    ]) {
      expect(AvatarConfig.tryParse(key), isNull, reason: key);
    }
  });
}
