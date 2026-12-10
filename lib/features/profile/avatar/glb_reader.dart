import 'dart:convert';
import 'dart:typed_data';

/// Piezas de un color dentro de un modelo `.glb`.
final class GlbShape {
  const GlbShape({
    required this.node,
    required this.material,
    required this.color,
    required this.boxes,
    required this.quads,
  });

  /// Objeto al que pertenece ("Cabeza" o "Cuerpo").
  final String node;
  final String material;

  /// Color base del material (rojo, verde y azul lineales, de 0 a 1).
  final List<double> color;

  /// Bloques: mínimo y máximo en x, y, z.
  final List<Float64List> boxes;

  /// Calcomanías planas (cejas, ojos, sonrisa): 4 esquinas en x, y, z.
  final List<Float64List> quads;
}

/// Lee los avatares exportados de Blender (D65). No es un lector general de
/// glTF: sabe que estos modelos están hechos solo de bloques rectos (24
/// vértices) y de calcomanías (4 vértices), y rechaza lo demás.
abstract final class GlbReader {
  static const _magic = 0x46546C67; // "glTF"

  static List<GlbShape> read(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    if (bytes.length < 20 || data.getUint32(0, Endian.little) != _magic) {
      throw const FormatException('No es un archivo .glb');
    }
    final jsonLength = data.getUint32(12, Endian.little);
    final json = jsonDecode(
      utf8.decode(Uint8List.sublistView(bytes, 20, 20 + jsonLength)),
    ) as Map<String, dynamic>;
    // Después del JSON, otro encabezado de 8 bytes y los números.
    final binary = 20 + jsonLength + 8;

    List<Map<String, dynamic>> list(String key) =>
        (json[key] as List).cast<Map<String, dynamic>>();
    final accessors = list('accessors');
    final views = list('bufferViews');
    final materials = list('materials');
    final meshes = list('meshes');

    List<Float64List> positions(int index) {
      final accessor = accessors[index];
      final view = views[accessor['bufferView'] as int];
      final start =
          binary +
          (view['byteOffset'] as int? ?? 0) +
          (accessor['byteOffset'] as int? ?? 0);
      return [
        for (var i = 0; i < (accessor['count'] as int); i++)
          Float64List.fromList([
            for (var k = 0; k < 3; k++)
              data.getFloat32(start + i * 12 + k * 4, Endian.little),
          ]),
      ];
    }

    final shapes = <GlbShape>[];
    for (final node in list('nodes')) {
      final mesh = meshes[node['mesh'] as int];
      for (final primitive
          in (mesh['primitives'] as List).cast<Map<String, dynamic>>()) {
        final material = materials[primitive['material'] as int];
        final look = material['pbrMetallicRoughness'] as Map<String, dynamic>?;
        final color = (look?['baseColorFactor'] as List?)?.cast<num>();
        final vertices = positions(
          (primitive['attributes'] as Map)['POSITION'] as int,
        );
        final boxes = <Float64List>[];
        final quads = <Float64List>[];
        if (vertices.length % 24 == 0) {
          for (var i = 0; i < vertices.length; i += 24) {
            boxes.add(_bounds(vertices.sublist(i, i + 24)));
          }
        } else if (vertices.length % 4 == 0) {
          for (var i = 0; i < vertices.length; i += 4) {
            quads.add(
              Float64List.fromList([
                for (final v in vertices.sublist(i, i + 4)) ...v,
              ]),
            );
          }
        } else {
          throw const FormatException('El modelo no es de bloques');
        }
        shapes.add(
          GlbShape(
            node: node['name'] as String,
            material: material['name'] as String,
            color: [for (var k = 0; k < 3; k++) color?[k].toDouble() ?? 1],
            boxes: boxes,
            quads: quads,
          ),
        );
      }
    }
    return shapes;
  }

  static Float64List _bounds(List<Float64List> vertices) {
    final b = Float64List(6);
    for (var k = 0; k < 3; k++) {
      var low = vertices.first[k], high = low;
      for (final v in vertices) {
        if (v[k] < low) low = v[k];
        if (v[k] > high) high = v[k];
      }
      b[k] = low;
      b[k + 3] = high;
    }
    return b;
  }
}
