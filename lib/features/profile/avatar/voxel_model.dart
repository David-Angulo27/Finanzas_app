import '../../../domain/profile/avatar_config.dart';

/// Pieza de un voxel: decide su color (con la paleta del avatar).
enum VoxelPart {
  skin,
  blush,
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

/// Modelo voxel de un avatar: un busto (cabeza, cuello y buzo) en una
/// cuadrícula de cubos. Ejes: x a la derecha, y hacia arriba, z hacia quien
/// mira (el rostro está en la cara de mayor z).
///
/// Hay UN cuerpo base para todos; cada peinado solo agrega o reemplaza los
/// voxels del cabello. El color no vive aquí: cada voxel dice qué pieza es
/// y la paleta del avatar le da el color según la configuración. Así 500
/// combinaciones salen de 4 modelos pequeños (D52).
final class VoxelModel {
  VoxelModel._(this.cells);

  /// Un modelo por peinado, armado una sola vez.
  factory VoxelModel.of(AvatarStyle style) =>
      _cache[style] ??= VoxelModel._(_build(style));

  static final _cache = <AvatarStyle, VoxelModel>{};

  final Map<(int, int, int), VoxelPart> cells;

  // Medidas del busto (en voxels).
  static const _headX0 = 2, _headX1 = 11; // 10 de ancho
  static const _headY0 = 7, _headY1 = 16; // 10 de alto
  static const _headZ0 = 0, _headZ1 = 8; // 9 de fondo
  static const _face = _headZ1;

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

    // --- Buzo de Hoymoni (fijo) ---
    box(0, 13, 0, 5, 0, 7, VoxelPart.hoodie);
    // Hombros redondeados.
    for (final x in [0, 13]) {
      for (var z = 0; z <= 7; z++) {
        m.remove((x, 5, z));
      }
    }
    // Borde de adelante de los hombros biselado (menos caja).
    for (var x = 0; x <= 13; x++) {
      if (x < 4 || x > 9) m.remove((x, 5, 7));
    }
    // Pretina y bolsillo canguro.
    box(0, 13, 0, 0, 0, 7, VoxelPart.hoodieTrim);
    box(4, 9, 1, 2, 7, 7, VoxelPart.hoodieTrim);
    // Capucha: cuello alrededor y el gorro recogido detrás de la cabeza.
    box(3, 10, 6, 6, 1, 7, VoxelPart.hoodieTrim);
    box(3, 10, 6, 9, -1, -1, VoxelPart.hoodieTrim);
    // Cordones, salidos un voxel hacia adelante.
    for (final x in [5, 8]) {
      box(x, x, 3, 5, 8, 8, VoxelPart.cord);
    }
    // Cuello.
    box(5, 8, 6, 6, 3, 6, VoxelPart.skin);

    // --- Cabeza ---
    box(_headX0, _headX1, _headY0, _headY1, _headZ0, _headZ1, VoxelPart.skin);
    // Aristas verticales redondeadas.
    for (var y = _headY0; y <= _headY1; y++) {
      for (final (x, z) in [
        (_headX0, _headZ0),
        (_headX1, _headZ0),
        (_headX0, _headZ1),
        (_headX1, _headZ1),
      ]) {
        m.remove((x, y, z));
      }
    }
    // Orejas.
    for (final x in [_headX0 - 1, _headX1 + 1]) {
      box(x, x, 10, 11, 4, 5, VoxelPart.skin);
    }

    // --- Rostro (en la cara frontal) ---
    // Ojos de 2×2: iris en forma de L y un brillo blanco arriba por fuera.
    for (final (outer, inner) in [(4, 5), (9, 8)]) {
      set(inner, 12, _face, VoxelPart.iris);
      set(inner, 11, _face, VoxelPart.iris);
      set(outer, 11, _face, VoxelPart.iris);
      set(outer, 12, _face, VoxelPart.eyeWhite);
    }
    // Cejas.
    for (final x in [4, 5, 8, 9]) {
      set(x, 14, _face, VoxelPart.brow);
    }
    // Sonrisa: comisuras arriba.
    set(6, 9, _face, VoxelPart.mouth);
    set(7, 9, _face, VoxelPart.mouth);
    set(5, 10, _face, VoxelPart.mouth);
    set(8, 10, _face, VoxelPart.mouth);
    // Mejillas.
    set(3, 10, _face, VoxelPart.blush);
    set(10, 10, _face, VoxelPart.blush);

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
    const top = _headY1 + 1;

    // Casquete común: arriba, atrás y a los lados, desde [backFrom] y
    // [sideFrom] hacia arriba.
    void shell({required int backFrom, required int sideFrom}) {
      box(_headX0, _headX1, top, top, _headZ0, _headZ1, h);
      for (final (x, z) in [
        (_headX0, _headZ0),
        (_headX1, _headZ0),
        (_headX0, _headZ1),
        (_headX1, _headZ1),
      ]) {
        m.remove((x, top, z));
      }
      box(_headX0, _headX1, backFrom, top - 1, _headZ0 - 1, _headZ0 - 1, h);
      for (final x in [_headX0 - 1, _headX1 + 1]) {
        box(x, x, sideFrom, top - 1, _headZ0, _headZ1 - 1, h);
      }
    }

    switch (style) {
      case AvatarStyle.maleStraight:
        shell(backFrom: 10, sideFrom: 12);
        // Flequillo peinado de lado.
        box(_headX0, _headX1, 16, 16, _face, _face, h);
        box(_headX0, 8, 16, 16, _face + 1, _face + 1, h);
        box(_headX0, 6, 15, 15, _face, _face, h);

      case AvatarStyle.maleCurly:
        shell(backFrom: 10, sideFrom: 12);
        // Volumen con rizos: una capa extra salteada arriba y a los lados.
        for (var x = _headX0 + 1; x <= _headX1 - 1; x++) {
          for (var z = _headZ0; z <= _headZ1; z++) {
            if ((x + z).isEven) set(x, top + 1, z, h);
          }
        }
        for (final x in [_headX0 - 2, _headX1 + 2]) {
          for (var y = 13; y <= top - 1; y++) {
            for (var z = _headZ0; z <= _headZ1 - 2; z++) {
              if ((y + z).isEven) set(x, y, z, h);
            }
          }
        }
        for (var x = _headX0; x <= _headX1; x++) {
          for (var y = 11; y <= top; y++) {
            if ((x + y).isEven) set(x, y, _headZ0 - 2, h);
          }
        }
        // Flequillo rizado.
        box(_headX0, _headX1, 16, 16, _face, _face, h);
        for (var x = _headX0; x <= _headX1; x++) {
          if (x.isEven) set(x, 15, _face, h);
          if (x.isOdd) set(x, 16, _face + 1, h);
        }

      case AvatarStyle.femaleShort:
        // Melena corta (bob) a la altura del mentón, con flequillo recto.
        shell(backFrom: 8, sideFrom: 8);
        box(_headX0, _headX1, 15, 16, _face, _face, h);
        box(_headX0, _headX1, 16, 16, _face + 1, _face + 1, h);
        for (final x in [_headX0, _headX1]) {
          box(x, x, 8, 14, _face - 1, _face, h);
        }

      case AvatarStyle.femaleLong:
        // Pelo largo: cae por la espalda y sobre los hombros, con raya al
        // lado.
        shell(backFrom: 2, sideFrom: 6);
        box(_headX0 - 1, _headX1 + 1, 2, 9, _headZ0 - 1, _headZ0 - 1, h);
        box(_headX0, _headX1, 16, 16, _face, _face, h);
        box(6, _headX1, 16, 16, _face + 1, _face + 1, h);
        box(8, _headX1, 15, 15, _face, _face, h);
        for (final x in [_headX0, _headX1]) {
          box(x, x, 8, 15, _face - 1, _face, h);
        }
        // El pelo cae sobre los hombros, por delante.
        for (final x in [_headX0 - 1, _headX1 + 1]) {
          box(x, x, 3, 7, 1, 6, h);
        }
    }

    // Pestañas: un toque en la esquina de afuera de cada ojo.
    if (style == AvatarStyle.femaleLong || style == AvatarStyle.femaleShort) {
      set(3, 13, _face, VoxelPart.lash);
      set(10, 13, _face, VoxelPart.lash);
    }

    // Textura sin texturas: algunos voxels del cabello un tono más oscuro.
    // Rizado → damero (se ve crespo); liso y largo → mechones verticales;
    // corto → mechones en diagonal.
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
