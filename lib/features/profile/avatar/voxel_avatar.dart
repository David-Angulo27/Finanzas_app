import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/avatar_palette.dart';
import '../../../domain/profile/avatar_config.dart';
import 'voxel_model.dart';

/// Avatar voxel dibujado en vista 3/4 (D52).
///
/// Sin motor 3D, sin archivos y sin texturas: el modelo es una cuadrícula
/// de cubos ([VoxelModel]) que se proyecta una vez, se colorea con la
/// configuración y se dibuja en UNA sola llamada (`drawVertices`). El
/// resultado queda en caché, así que mostrarlo de nuevo (por ejemplo en el
/// inicio) solo cuesta esa llamada.
class VoxelAvatar extends StatelessWidget {
  const VoxelAvatar({
    required this.config,
    this.yaw = defaultYaw,
    this.framing = AvatarFraming.bust,
    super.key,
  });

  /// Giro por defecto: casi de frente, apenas de lado para que se vea 3D.
  static const defaultYaw = -0.3;

  final AvatarConfig config;

  /// Giro en radianes alrededor del eje vertical (0 = de frente).
  final double yaw;
  final AvatarFraming framing;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _VoxelPainter(VoxelMesh.of(config, yaw: yaw), framing),
    child: const SizedBox.expand(),
  );
}

/// Encuadre: busto entero (selector, perfil), más cerca de la cara
/// (círculos pequeños) o la figura llenando el cuadro (ilustraciones).
enum AvatarFraming {
  bust(centerY: 10.4, radius: 11.4),
  face(centerY: 11.6, radius: 9.2),

  /// La figura entera llena el cuadro, sin margen (ilustraciones, D57).
  figure(centerY: 9.4, radius: 9.6);

  const AvatarFraming({required this.centerY, required this.radius});

  /// Centro vertical (en voxels) y radio de lo que debe caber.
  final double centerY;
  final double radius;
}

class _VoxelPainter extends CustomPainter {
  _VoxelPainter(this.mesh, this.framing);

  final VoxelMesh mesh;
  final AvatarFraming framing;

  @override
  void paint(Canvas canvas, Size size) {
    final scale = size.shortestSide / (2 * framing.radius);
    canvas
      ..save()
      ..translate(size.width / 2, size.height / 2)
      ..scale(scale)
      // El centro del modelo está en y = 9,5; se sube o baja según el
      // encuadre.
      ..translate(0, (framing.centerY - VoxelMesh.centerY) * mesh.pitchCos)
      ..drawVertices(mesh.vertices, BlendMode.dst, Paint())
      ..restore();
  }

  @override
  bool shouldRepaint(_VoxelPainter old) =>
      old.mesh != mesh || old.framing != framing;
}

/// Triángulos ya proyectados, ordenados y coloreados de un avatar.
final class VoxelMesh {
  VoxelMesh._(this.vertices, this.faceCount);

  /// Por configuración y giro; los últimos 24 en memoria.
  factory VoxelMesh.of(AvatarConfig config, {required double yaw}) {
    final key = (config, (yaw * 1000).round());
    final cached = _cache.remove(key);
    if (cached != null) return _cache[key] = cached;
    final mesh = _build(config, yaw);
    _cache[key] = mesh;
    if (_cache.length > 24) _cache.remove(_cache.keys.first);
    return mesh;
  }

  /// Calcula de antemano las figuras de [configs] (cada una toma unos 13 ms
  /// en un teléfono de gama media). Se llama cuando nada se mueve en
  /// pantalla, para que la que las muestre no tenga que armarlas todas en el
  /// primer cuadro de una animación.
  static void prewarm(
    Iterable<AvatarConfig> configs, {
    double yaw = VoxelAvatar.defaultYaw,
  }) {
    for (final config in configs) {
      VoxelMesh.of(config, yaw: yaw);
    }
  }

  // Un mapa de Dart conserva el orden de inserción: el primero es el más
  // antiguo.
  static final _cache = <(AvatarConfig, int), VoxelMesh>{};

  final ui.Vertices vertices;

  /// Caras dibujadas (para medir y para las pruebas).
  final int faceCount;

  /// Centro del modelo (en voxels).
  static const centerX = 7.0, centerY = 9.5, centerZ = 4.0;

  /// Inclinación de la cámara: mira un poco desde arriba.
  static const _pitch = 0.22;
  double get pitchCos => math.cos(_pitch);

  // Las 6 caras de un cubo unitario en (x, y, z): normal y esquinas.
  static const _faces = <((int, int, int), List<(int, int, int)>)>[
    ((1, 0, 0), [(1, 0, 0), (1, 1, 0), (1, 1, 1), (1, 0, 1)]),
    ((-1, 0, 0), [(0, 0, 0), (0, 0, 1), (0, 1, 1), (0, 1, 0)]),
    ((0, 1, 0), [(0, 1, 0), (0, 1, 1), (1, 1, 1), (1, 1, 0)]),
    ((0, -1, 0), [(0, 0, 0), (1, 0, 0), (1, 0, 1), (0, 0, 1)]),
    ((0, 0, 1), [(0, 0, 1), (1, 0, 1), (1, 1, 1), (0, 1, 1)]),
    ((0, 0, -1), [(0, 0, 0), (0, 1, 0), (1, 1, 0), (1, 0, 0)]),
  ];

  static VoxelMesh _build(AvatarConfig config, double yaw) {
    final model = VoxelModel.of(config.style);
    final colors = _colorsFor(config);
    final cy = math.cos(yaw), sy = math.sin(yaw);
    final cp = math.cos(_pitch), sp = math.sin(_pitch);

    // Gira (eje vertical) e inclina (eje horizontal): devuelve x, y y
    // profundidad (mayor = más cerca).
    (double, double, double) view(double x, double y, double z) {
      final x1 = x * cy + z * sy;
      final z1 = -x * sy + z * cy;
      return (x1, y * cp - z1 * sp, y * sp + z1 * cp);
    }

    // Luz suave fija respecto a quien mira: arriba, a la izquierda, al
    // frente. Solo cambia el tono de cada cara: no hay sombras.
    const lx = -0.42, ly = 0.78, lz = 0.46;

    final faces = <(double, List<(double, double)>, int)>[];
    for (final MapEntry(key: (x, y, z), value: part) in model.cells.entries) {
      for (final ((nx, ny, nz), corners) in _faces) {
        if (model.cells.containsKey((x + nx, y + ny, z + nz))) continue;
        final (vnx, vny, vnz) = view(
          nx.toDouble(),
          ny.toDouble(),
          nz.toDouble(),
        );
        if (vnz <= 0.001) continue; // mira hacia atrás
        final light = 0.64 + 0.36 * math.max(0, vnx * lx + vny * ly + vnz * lz);
        final points = <(double, double)>[];
        var depth = 0.0;
        for (final (dx, dy, dz) in corners) {
          final (px, py, pz) = view(
            x + dx - centerX,
            y + dy - centerY,
            z + dz - centerZ,
          );
          points.add((px, -py));
          depth += pz;
        }
        faces.add((depth, points, _shade(colors[part]!, light)));
      }
    }
    // De lo más lejano a lo más cercano.
    faces.sort((a, b) => a.$1.compareTo(b.$1));

    final positions = Float32List(faces.length * 12);
    final vertexColors = Int32List(faces.length * 6);
    var p = 0, c = 0;
    for (final (_, pts, color) in faces) {
      for (final i in const [0, 1, 2, 0, 2, 3]) {
        positions[p++] = pts[i].$1;
        positions[p++] = pts[i].$2;
        vertexColors[c++] = color;
      }
    }
    return VoxelMesh._(
      ui.Vertices.raw(VertexMode.triangles, positions, colors: vertexColors),
      faces.length,
    );
  }

  static int _shade(Color color, double light) {
    int ch(double v) => (v * light * 255).round().clamp(0, 255);
    return 0xFF000000 | ch(color.r) << 16 | ch(color.g) << 8 | ch(color.b);
  }

  static Map<VoxelPart, Color> _colorsFor(AvatarConfig config) {
    final skin = AvatarPalette.skin[config.skinTone];
    final hair = AvatarPalette.hair[config.hairColor];
    // En el cabello negro un tono más oscuro no se notaría: se aclara.
    final hairShade = hair.computeLuminance() < 0.03
        ? Color.lerp(hair, const Color(0xFFFFFFFF), 0.08)!
        : AvatarPalette.darker(hair, 0.12);
    return {
      VoxelPart.skin: skin,
      VoxelPart.blush: AvatarPalette.blush(skin),
      VoxelPart.mouth: AvatarPalette.mouthFor(skin),
      VoxelPart.eyeWhite: AvatarPalette.eyeWhite,
      VoxelPart.iris: AvatarPalette.eyes[config.eyeColor],
      VoxelPart.lash: AvatarPalette.lash,
      VoxelPart.brow: AvatarPalette.darker(hair, 0.25),
      VoxelPart.hair: hair,
      VoxelPart.hairShade: hairShade,
      VoxelPart.hoodie: AvatarPalette.hoodie,
      VoxelPart.hoodieTrim: AvatarPalette.hoodieTrim,
      VoxelPart.cord: AvatarPalette.cord,
    };
  }
}
