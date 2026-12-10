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

  test('formato de la clave: tipo, versión, personaje y tres colores', () {
    const config = AvatarConfig(
      style: AvatarStyle.maleCurly,
      skinTone: 3,
      hairColor: 0,
      eyeColor: 1,
    );
    expect(config.key, 'avatar:2:male_curly:3:0:1');
  });

  test('los avatares de antes pasan al que más se les parece', () {
    for (final (old, now) in [
      ('voxel:1:male_straight:2:1:1', 'avatar:2:male_straight:2:1:1'),
      ('voxel:1:female_long:0:0:4', 'avatar:2:female_straight:0:0:4'),
      // Castaño claro → castaño; rubio sigue rubio.
      ('voxel:1:male_curly:4:3:2', 'avatar:2:male_curly:4:2:2'),
      ('voxel:1:female_short:1:4:0', 'avatar:2:female_curly:1:3:0'),
    ]) {
      expect(AvatarConfig.parse(old).key, now);
    }
  });

  test('una clave que no es de un avatar válido pasa al de por defecto', () {
    for (final key in [
      null,
      '',
      'emoji:🍄',
      'avatar:3:male_curly:0:0:0', // versión desconocida
      'avatar:2:robot:0:0:0', // personaje desconocido
      'avatar:2:female_curly:5:0:0', // fuera de rango
      'avatar:2:female_curly:-1:0:0',
      'avatar:2:female_curly:0:0', // faltan datos
      'avatar:2:female_curly:a:0:0',
      'voxel:1:robot:0:0:0',
      'voxel:1:male_curly:0:9:0',
    ]) {
      expect(AvatarConfig.tryParse(key), isNull, reason: key);
      expect(AvatarConfig.parse(key), AvatarConfig.defaults, reason: key);
    }
  });

  test('al cambiar de personaje se conservan los colores que el usuario '
      'eligió; si no tocó ninguno, los del nuevo', () {
    final factory = AvatarConfig.of(AvatarStyle.maleStraight);
    expect(
      factory.withStyle(AvatarStyle.femaleCurly),
      AvatarConfig.of(AvatarStyle.femaleCurly),
    );
    final mine = factory.copyWith(eyeColor: 4);
    final other = mine.withStyle(AvatarStyle.femaleCurly);
    expect(other, mine.copyWith(style: AvatarStyle.femaleCurly));
  });
}
