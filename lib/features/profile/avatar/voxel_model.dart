import '../../../domain/profile/avatar_config.dart';

/// Pieza de un voxel: decide su color (con la paleta del avatar).
enum VoxelPart {
  skin,
  mouth,
  eyeWhite,
  iris,
  lash,
  brow,
  hair,
  hairShade,
  hoodie,
  hoodieTrim,
  cord,
}

/// Modelo voxel de un avatar: un busto (cabeza grande, cuello y buzo con
/// capucha) en una cuadrícula de cubos. Ejes: x a la derecha, y hacia arriba,
/// z hacia quien mira (el rostro está en la cara de mayor z).
///
/// Hay UN cuerpo base para todos; cada peinado solo agrega los voxels del
/// cabello. El color no vive aquí: cada voxel dice qué pieza es y la paleta
/// del avatar le da el color según la configuración. Así 500 combinaciones
/// salen de 4 modelos pequeños (D52).
final class VoxelModel {
  VoxelModel._(this.cells);

  /// Un modelo por peinado, armado una sola vez.
  factory VoxelModel.of(AvatarStyle style) =>
      _cache[style] ??= VoxelModel._(_build(style));

  static final _cache = <AvatarStyle, VoxelModel>{};

  final Map<(int, int, int), VoxelPart> cells;

  // Cabeza grande respecto al cuerpo: 10 × 10 × 9 voxels.
  static const _x0 = 2, _x1 = 11;
  static const _y0 = 6, _y1 = 15;
  static const _z0 = 0, _z1 = 8;
  static const _face = _z1;
  static const _top = _y1 + 1;

  static Map<(int, int, int), VoxelPart> _build(AvatarStyle style) {
    final m = <(int, int, int), VoxelPart>{};
    void box(int x0, int x1, int y0, int y1, int z0, int z1, VoxelPart part) {
      for (var x = x0; x <= x1; x++) {
        for (var y = y0; y <= y1; y++) {
          for (var z = z0; z <= z1; z++) {
            m[(x, y, z)] = part;
          }
        }
      }
    }

    void set(int x, int y, int z, VoxelPart part) => m[(x, y, z)] = part;

    // --- Buzo de Hoymoni (fijo): solo asoman los hombros ---
    const hoodie = VoxelPart.hoodie;
    box(0, 13, 0, 4, 0, 7, hoodie);
    for (var z = 0; z <= 7; z++) {
      m
        ..remove((0, 4, z))
        ..remove((13, 4, z));
    }
    for (final x in [0, 13]) {
      m
        ..remove((x, 3, 0))
        ..remove((x, 3, 7));
    }
    // Capucha recogida alrededor del cuello: detrás y a los lados, un tono
    // más oscuro para que se lea el pliegue.
    const trim = VoxelPart.hoodieTrim;
    box(2, 11, 5, 6, 0, 1, trim);
    for (final x in [2, 3, 10, 11]) {
      box(x, x, 5, 5, 2, 6, trim);
    }
    for (var x = 1; x <= 12; x++) {
      set(x, 4, 7, trim);
    }
    // Cordones blancos, salidos un voxel hacia adelante.
    for (final x in [5, 8]) {
      box(x, x, 1, 3, 8, 8, VoxelPart.cord);
    }
    // Cuello.
    box(5, 8, 4, 5, 3, 6, VoxelPart.skin);

    // --- Cabeza: un cubo, sin esquinas redondeadas ni orejas ---
    box(_x0, _x1, _y0, _y1, _z0, _z1, VoxelPart.skin);

    // --- Rostro plano y pixelado, al estilo de los juegos de bloques: cada
    // rasgo es un cuadro de color liso en el frente del cubo, sin relieve ni
    // degradados. Ojos (blanco afuera, pupila del color elegido adentro),
    // cejas del color del pelo y sonrisa ---
    for (final (white, pupil) in [(3, 4), (10, 9)]) {
      for (final y in [10, 11]) {
        set(white, y, _face, VoxelPart.eyeWhite);
        set(pupil, y, _face, VoxelPart.iris);
      }
      set(white, 12, _face, VoxelPart.brow);
      set(pupil, 12, _face, VoxelPart.brow);
    }
    // Sonrisa pixelada: la línea de la boca con las esquinas un cuadro más
    // arriba, con una fila de piel entre ella y los ojos para que no se
    // confundan.
    for (var x = 5; x <= 8; x++) {
      set(x, 7, _face, VoxelPart.mouth);
    }
    set(4, 8, _face, VoxelPart.mouth);
    set(9, 8, _face, VoxelPart.mouth);

    _hair(style, m, set, box);
    return m;
  }

  static void _hair(
    AvatarStyle style,
    Map<(int, int, int), VoxelPart> m,
    void Function(int, int, int, VoxelPart) set,
    void Function(int, int, int, int, int, int, VoxelPart) box,
  ) {
    const h = VoxelPart.hair;

    // Casquete: arriba (con volumen), atrás y a los lados, desde [backFrom]
    // y [sideFrom] hacia arriba.
    void cap({required int backFrom, required int sideFrom}) {
      box(_x0, _x1, _top, _top, _z0, _z1, h);
      box(_x0 + 1, _x1 - 1, _top + 1, _top + 1, _z0 + 1, _z1 - 1, h);
      box(_x0, _x1, backFrom, _top, _z0 - 1, _z0 - 1, h);
      for (final x in [_x0 - 1, _x1 + 1]) {
        box(x, x, sideFrom, _top, _z0, _z1 - 1, h);
      }
    }

    // Flequillo irregular: cuántas filas baja en cada columna desde la
    // frente, con las primeras salidas hacia adelante para dar volumen.
    void fringe(List<int> lengths, {int raised = 2}) {
      for (var i = 0; i < lengths.length; i++) {
        final x = _x0 + i;
        for (var k = 0; k < lengths[i]; k++) {
          set(x, _y1 - k, _face, h);
        }
        for (var k = 0; k < raised && k < lengths[i]; k++) {
          set(x, _y1 - k + 1, _face + 1, h);
        }
      }
    }

    switch (style) {
      case AvatarStyle.maleStraight:
        // Liso, desordenado y peinado hacia un lado.
        cap(backFrom: 9, sideFrom: 10);
        fringe([3, 3, 2, 3, 2, 2, 1, 2, 1, 1], raised: 3);
        // Volumen arriba, un poco irregular (no un bloque plano).
        for (var x = _x0 + 1; x <= _x1 - 1; x++) {
          for (var z = _z0 + 2; z <= _z1; z++) {
            if ((x * 3 + z) % 5 != 0) set(x, _top + 2, z, h);
          }
        }

      case AvatarStyle.maleCurly:
        // Crespo: más volumen y bordes salteados.
        cap(backFrom: 9, sideFrom: 10);
        for (var x = _x0; x <= _x1; x++) {
          for (var z = _z0; z <= _z1; z++) {
            if ((x + z).isEven) set(x, _top + 2, z, h);
          }
        }
        for (final x in [_x0 - 2, _x1 + 2]) {
          for (var y = 12; y <= _top; y++) {
            for (var z = _z0; z <= _z1 - 2; z++) {
              if ((y + z).isEven) set(x, y, z, h);
            }
          }
        }
        for (var x = _x0 - 1; x <= _x1 + 1; x++) {
          for (var y = 10; y <= _top + 1; y++) {
            if ((x + y).isEven) set(x, y, _z0 - 2, h);
          }
        }
        fringe([2, 3, 2, 2, 3, 2, 2, 3, 2, 2], raised: 3);

      case AvatarStyle.femaleLong:
        // Largo y liso hasta los hombros, con raya al medio.
        cap(backFrom: 2, sideFrom: 3);
        box(_x0 - 1, _x1 + 1, 2, _top, _z0 - 1, _z0 - 1, h);
        fringe([4, 3, 2, 1, 1, 1, 1, 2, 3, 4]);
        // Cae enmarcando la cara y sobre los hombros.
        for (final x in [_x0 - 1, _x1 + 1]) {
          box(x, x, 3, 12, _z1, _z1 + 1, h);
        }

      case AvatarStyle.femaleShort:
        // Moño: corto a los lados (hasta el mentón) y el pelo recogido arriba.
        cap(backFrom: 6, sideFrom: 6);
        fringe([4, 3, 2, 2, 1, 2, 2, 3, 3, 4]);
        for (final x in [_x0 - 1, _x1 + 1]) {
          box(x, x, 6, 12, _z1, _z1, h);
        }
        box(5, 8, _top + 2, _top + 4, 2, 5, h);
        for (final (x, z) in [(5, 2), (8, 2), (5, 5), (8, 5)]) {
          m.remove((x, _top + 4, z));
        }
    }

    // Pestañas: un toque en la esquina de afuera de cada ojo.
    if (style == AvatarStyle.femaleLong || style == AvatarStyle.femaleShort) {
      set(2, 11, _face, VoxelPart.lash);
      set(11, 11, _face, VoxelPart.lash);
    }

    // Textura sin texturas: algunos voxels del cabello un tono más oscuro.
    // Crespo → damero; liso y largo → mechones verticales; moño → diagonal.
    for (final e in m.entries.toList()) {
      if (e.value != h) continue;
      final (x, y, z) = e.key;
      final shade = switch (style) {
        AvatarStyle.maleCurly => (x + y + z).isEven,
        AvatarStyle.maleStraight || AvatarStyle.femaleLong => x % 3 == 0,
        AvatarStyle.femaleShort => (x + z) % 3 == 0,
      };
      if (shade) m[e.key] = VoxelPart.hairShade;
    }
  }
}
