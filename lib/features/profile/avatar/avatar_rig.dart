import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

/// Transformación afín de 3 × 4, por filas: giro y escala (3 × 3) más el
/// lugar (la cuarta columna).
typedef Affine = Float64List;

/// Operaciones sobre [Affine].
abstract final class Affines {
  static Affine identity() =>
      Float64List.fromList(const [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0]);

  /// Lugar, giro (cuaternión x, y, z, w) y escala, como en glTF.
  static Affine trs(List<double> t, List<double> q, List<double> s) {
    final x = q[0], y = q[1], z = q[2], w = q[3];
    final xx = x * x, yy = y * y, zz = z * z;
    final xy = x * y, xz = x * z, yz = y * z;
    final wx = w * x, wy = w * y, wz = w * z;
    return Float64List.fromList([
      (1 - 2 * (yy + zz)) * s[0],
      2 * (xy - wz) * s[1],
      2 * (xz + wy) * s[2],
      t[0],
      2 * (xy + wz) * s[0],
      (1 - 2 * (xx + zz)) * s[1],
      2 * (yz - wx) * s[2],
      t[1],
      2 * (xz - wy) * s[0],
      2 * (yz + wx) * s[1],
      (1 - 2 * (xx + yy)) * s[2],
      t[2],
    ]);
  }

  /// [a] después de [b]: primero se aplica [b].
  static Affine times(Affine a, Affine b) {
    final m = Float64List(12);
    for (var r = 0; r < 3; r++) {
      final a0 = a[r * 4], a1 = a[r * 4 + 1], a2 = a[r * 4 + 2];
      for (var c = 0; c < 4; c++) {
        m[r * 4 + c] = a0 * b[c] + a1 * b[4 + c] + a2 * b[8 + c];
      }
      m[r * 4 + 3] += a[r * 4 + 3];
    }
    return m;
  }

  static Affine inverse(Affine m) {
    final a = m[0], b = m[1], c = m[2];
    final d = m[4], e = m[5], f = m[6];
    final g = m[8], h = m[9], i = m[10];
    final det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g);
    if (det.abs() < 1e-12) return identity();
    final k = 1 / det;
    final r = Float64List.fromList([
      (e * i - f * h) * k,
      (c * h - b * i) * k,
      (b * f - c * e) * k,
      0,
      (f * g - d * i) * k,
      (a * i - c * g) * k,
      (c * d - a * f) * k,
      0,
      (d * h - e * g) * k,
      (b * g - a * h) * k,
      (a * e - b * d) * k,
      0,
    ]);
    for (var row = 0; row < 3; row++) {
      r[row * 4 + 3] =
          -(r[row * 4] * m[3] + r[row * 4 + 1] * m[7] + r[row * 4 + 2] * m[11]);
    }
    return r;
  }

  /// Desde la matriz de 4 × 4 de glTF (por columnas).
  static Affine fromColumns(List<double> c) => Float64List.fromList([
    c[0], c[4], c[8], c[12], //
    c[1], c[5], c[9], c[13],
    c[2], c[6], c[10], c[14],
  ]);
}

/// Caras que se mueven distinto al resto de su parte.
enum RigFaceKind {
  plain,

  /// Se achican al parpadear.
  eye,
}

/// Un polígono plano de una parte, en el espacio de esa parte.
final class RigFace {
  RigFace(this.points, this.normal, this.material, this.kind)
    : offset =
          normal[0] * points[0] + normal[1] * points[1] + normal[2] * points[2];

  /// Esquinas seguidas en x, y, z.
  final Float64List points;

  /// Hacia afuera, de largo 1.
  final Float64List normal;
  final double offset;

  /// Índice en [AvatarRig.materials].
  final int material;
  final RigFaceKind kind;
}

/// Plano que separa las caras de una parte en dos lados. Recorrerlo desde la
/// cámara da el orden exacto de lejos a cerca, sin ordenar en cada cuadro.
final class RigNode {
  RigNode(this.normal, this.offset, this.faces, this.back, this.front);

  final Float64List normal;
  final double offset;
  final List<RigFace> faces;
  final RigNode? back;
  final RigNode? front;
}

/// Lo que se mueve junto: lo que cuelga de un hueso o de un nodo.
final class RigPart {
  RigPart(this.node, this.tree, this.center, {required this.eyeLevel});

  /// Nodo cuyo lugar en el mundo lleva la parte.
  final int node;
  final RigNode? tree;

  /// Centro de la parte, para ordenarlas de lejos a cerca.
  final Float64List center;

  /// Altura de los ojos en la parte (si los tiene), para parpadear.
  final double? eyeLevel;
}

/// Una animación del archivo: cómo cambia cada nodo con el tiempo.
final class RigClip {
  RigClip(this.name, this.duration, this.channels);

  final String name;

  /// Segundos.
  final double duration;
  final List<RigChannel> channels;
}

enum RigPath { translation, rotation, scale }

final class RigChannel {
  RigChannel(this.node, this.path, this.times, this.values);

  final int node;
  final RigPath path;
  final Float64List times;

  /// 3 números por momento (4 en los giros).
  final Float64List values;
}

/// Giros adicionales de un nodo, sobre los de la animación.
typedef RigTurn = ({double yaw, double pitch, double roll});

/// Los avatares del archivo compartido (D108): un esqueleto, sus partes, las
/// variantes (cada avatar, solo o con teléfono o trofeo) y las animaciones.
///
/// No es un lector general de glTF: entiende lo que trae este archivo
/// (triángulos de color plano, una piel con huesos rígidos, la sonrisa como
/// dibujo y KHR_materials_variants).
final class AvatarRig {
  AvatarRig._(
    this._skeleton, {
    required this.materials,
    required this.colors,
    required this.variants,
    required this.clips,
    required this.nodeNames,
  });

  factory AvatarRig.parse(Uint8List glb) => _Parser(glb).parse();

  /// Nombres de los materiales; varios pueden repetir nombre.
  final List<String> materials;

  /// Color propio de cada material (lineal, de 0 a 1).
  final List<List<double>> colors;

  /// Nombres de las variantes, en orden.
  final List<String> variants;

  final Map<String, RigClip> clips;
  final List<String> nodeNames;

  final _Skeleton _skeleton;
  final _parts = <int, List<RigPart>>{};

  /// Material de lo que no se ve en una variante.
  static const hidden = 'Oculto';

  int node(String name) => nodeNames.indexOf(name);

  /// Las partes que se ven en la variante [variant], listas para dibujar.
  List<RigPart> parts(int variant) =>
      _parts[variant] ??= _Assembler(this, variant).build();

  /// Dónde queda cada nodo en el mundo en el segundo [time] de [clip] (sin
  /// animación, en reposo). [turns] agrega giros a algunos nodos; [replaced]
  /// pone a otros en su postura de reposo girada, en lugar de la animación.
  List<Affine> pose(
    RigClip? clip,
    double time, {
    Map<int, RigTurn> turns = const {},
    Map<int, RigTurn> replaced = const {},
  }) {
    final n = _skeleton.parents.length;
    final t = [for (final v in _skeleton.restT) List<double>.of(v)];
    final r = [for (final v in _skeleton.restR) List<double>.of(v)];
    final s = [for (final v in _skeleton.restS) List<double>.of(v)];
    final animated = List<bool>.filled(n, false);
    if (clip != null) {
      for (final c in clip.channels) {
        animated[c.node] = true;
        final value = _sample(c, time);
        switch (c.path) {
          case RigPath.translation:
            t[c.node] = value;
          case RigPath.rotation:
            r[c.node] = value;
          case RigPath.scale:
            s[c.node] = value;
        }
      }
    }
    for (final MapEntry(key: i, value: turn) in replaced.entries) {
      animated[i] = true;
      r[i] = _multiply(_skeleton.restR[i], _euler(turn));
    }
    for (final MapEntry(key: i, value: turn) in turns.entries) {
      animated[i] = true;
      r[i] = _multiply(r[i], _euler(turn));
    }
    final world = List<Affine?>.filled(n, null);
    Affine at(int i) {
      if (world[i] case final w?) return w;
      final local = animated[i]
          ? Affines.trs(t[i], r[i], s[i])
          : _skeleton.rest[i];
      final parent = _skeleton.parents[i];
      return world[i] = parent == null
          ? local
          : Affines.times(at(parent), local);
    }

    return [for (var i = 0; i < n; i++) at(i)];
  }

  static List<double> _sample(RigChannel c, double time) {
    final width = c.path == RigPath.rotation ? 4 : 3;
    final times = c.times;
    List<double> value(int k) => [
      for (var j = 0; j < width; j++) c.values[k * width + j],
    ];
    if (time <= times.first) return value(0);
    if (time >= times.last) return value(times.length - 1);
    var hi = 1;
    while (times[hi] < time) {
      hi++;
    }
    final lo = hi - 1;
    final u = (time - times[lo]) / (times[hi] - times[lo]);
    final a = value(lo), b = value(hi);
    if (c.path != RigPath.rotation) {
      return [for (var j = 0; j < 3; j++) a[j] + (b[j] - a[j]) * u];
    }
    // Por el camino corto, y de largo 1.
    var dot = 0.0;
    for (var j = 0; j < 4; j++) {
      dot += a[j] * b[j];
    }
    final sign = dot < 0 ? -1.0 : 1.0;
    final q = [for (var j = 0; j < 4; j++) a[j] + (b[j] * sign - a[j]) * u];
    final length = math.sqrt(q.fold(0.0, (sum, v) => sum + v * v));
    return [for (final v in q) v / length];
  }

  static List<double> _euler(RigTurn turn) {
    List<double> around(int axis, double angle) {
      final q = [0.0, 0.0, 0.0, math.cos(angle / 2)];
      q[axis] = math.sin(angle / 2);
      return q;
    }

    return _multiply(
      _multiply(around(1, turn.yaw), around(0, turn.pitch)),
      around(2, turn.roll),
    );
  }

  static List<double> _multiply(List<double> a, List<double> b) {
    final ax = a[0], ay = a[1], az = a[2], aw = a[3];
    final bx = b[0], by = b[1], bz = b[2], bw = b[3];
    return [
      aw * bx + ax * bw + ay * bz - az * by,
      aw * by - ax * bz + ay * bw + az * bx,
      aw * bz + ax * by - ay * bx + az * bw,
      aw * bw - ax * bx - ay * by - az * bz,
    ];
  }
}

/// Los nodos en reposo, los triángulos y, para la piel, de ella al espacio
/// de cada hueso.
typedef _Skeleton = ({
  List<int?> parents,
  List<Affine> rest,
  List<List<double>> restT,
  List<List<double>> restR,
  List<List<double>> restS,
  List<_Primitive> primitives,
  Map<int, Affine> inverseBind,
});

/// Triángulos de un mismo material en el archivo, con su nodo y, si están en
/// la piel, el hueso de cada esquina.
final class _Primitive {
  _Primitive({
    required this.node,
    required this.positions,
    required this.indices,
    required this.material,
    required this.byVariant,
    this.joints,
    this.uvs,
  });

  final int node;
  final Float64List positions;
  final List<int> indices;
  final int material;

  /// Material en cada variante que lo cambia.
  final Map<int, int> byVariant;

  /// Nodo del hueso de cada esquina (ya como índice de nodo).
  final List<int>? joints;
  final Float64List? uvs;
}

final class _Parser {
  _Parser(this.bytes) : data = ByteData.sublistView(bytes);

  final Uint8List bytes;
  final ByteData data;
  late final Map<String, dynamic> json;
  late final int binary;

  static const _magic = 0x46546C67; // "glTF"

  List<Map<String, dynamic>> list(String key) =>
      ((json[key] as List?) ?? const []).cast<Map<String, dynamic>>();

  AvatarRig parse() {
    if (bytes.length < 20 || data.getUint32(0, Endian.little) != _magic) {
      throw const FormatException('No es un archivo .glb');
    }
    final jsonLength = data.getUint32(12, Endian.little);
    json = jsonDecode(
      utf8.decode(Uint8List.sublistView(bytes, 20, 20 + jsonLength)),
    ) as Map<String, dynamic>;
    // Después del JSON, otro encabezado de 8 bytes y los números.
    binary = 20 + jsonLength + 8;

    final nodes = list('nodes');
    final parents = List<int?>.filled(nodes.length, null);
    for (final (i, n) in nodes.indexed) {
      for (final c in ((n['children'] as List?) ?? const []).cast<int>()) {
        parents[c] = i;
      }
    }
    List<double> numbers(Object? v, List<double> fallback) => v == null
        ? fallback
        : [for (final x in v as List) (x as num).toDouble()];
    final restT = [
      for (final n in nodes) numbers(n['translation'], const [0, 0, 0]),
    ];
    final restR = [
      for (final n in nodes) numbers(n['rotation'], const [0, 0, 0, 1]),
    ];
    final restS = [
      for (final n in nodes) numbers(n['scale'], const [1, 1, 1]),
    ];
    final rest = [
      for (final (i, n) in nodes.indexed)
        n['matrix'] != null
            ? Affines.fromColumns(numbers(n['matrix'], const []))
            : Affines.trs(restT[i], restR[i], restS[i]),
    ];

    final materials = <String>[];
    final colors = <List<double>>[];
    for (final m in list('materials')) {
      materials.add(m['name'] as String? ?? '');
      final look = m['pbrMetallicRoughness'] as Map<String, dynamic>?;
      final c = (look?['baseColorFactor'] as List?)?.cast<num>();
      colors.add([for (var k = 0; k < 3; k++) c?[k].toDouble() ?? 1]);
    }
    final variants = [
      for (final v
          in (((json['extensions'] as Map?)?['KHR_materials_variants']
                          as Map?)?['variants']
                      as List? ??
                  const [])
              .cast<Map<String, dynamic>>())
        v['name'] as String,
    ];

    final skins = list('skins');
    final primitives = <_Primitive>[];
    for (final (i, n) in nodes.indexed) {
      final meshIndex = n['mesh'] as int?;
      if (meshIndex == null) continue;
      final skin = n['skin'] as int?;
      final jointNodes = skin == null
          ? null
          : (skins[skin]['joints'] as List).cast<int>();
      final mesh = list('meshes')[meshIndex];
      for (final p
          in (mesh['primitives'] as List).cast<Map<String, dynamic>>()) {
        final attributes = (p['attributes'] as Map).cast<String, int>();
        final positions = _floats(attributes['POSITION']!);
        final count = positions.length ~/ 3;
        final indices = p['indices'] == null
            ? [for (var k = 0; k < count; k++) k]
            : _integers(p['indices'] as int);
        List<int>? joints;
        if (jointNodes != null && attributes['JOINTS_0'] != null) {
          final raw = _integers(attributes['JOINTS_0']!);
          final weights = _floats(attributes['WEIGHTS_0']!);
          joints = [
            for (var v = 0; v < count; v++)
              jointNodes[raw[v * 4 + _heaviest(weights, v)]],
          ];
        }
        final byVariant = <int, int>{};
        final mappings =
            ((p['extensions'] as Map?)?['KHR_materials_variants']
                    as Map?)?['mappings']
                as List?;
        for (final m in (mappings ?? const []).cast<Map<String, dynamic>>()) {
          for (final v in (m['variants'] as List).cast<int>()) {
            byVariant[v] = m['material'] as int;
          }
        }
        primitives.add(
          _Primitive(
            node: i,
            positions: positions,
            indices: indices,
            material: p['material'] as int,
            byVariant: byVariant,
            joints: joints,
            uvs: attributes['TEXCOORD_0'] == null
                ? null
                : _floats(attributes['TEXCOORD_0']!),
          ),
        );
      }
    }

    // La posición de reposo de los huesos: la piel se lleva a cada uno con
    // su matriz inversa.
    final inverseBind = <int, Affine>{};
    for (final skin in skins) {
      final joints = (skin['joints'] as List).cast<int>();
      final inverse = _floats(skin['inverseBindMatrices'] as int);
      inverseBind.addAll({
        for (final (k, joint) in joints.indexed)
          joint: Affines.fromColumns(inverse.sublist(k * 16, k * 16 + 16)),
      });
    }

    final clips = <String, RigClip>{};
    for (final a in list('animations')) {
      final samplers = (a['samplers'] as List).cast<Map<String, dynamic>>();
      final channels = <RigChannel>[];
      var duration = 0.0;
      for (final c in (a['channels'] as List).cast<Map<String, dynamic>>()) {
        final target = c['target'] as Map<String, dynamic>;
        final path = RigPath.values.asNameMap()[target['path']];
        if (path == null) continue;
        final sampler = samplers[c['sampler'] as int];
        final times = _floats(sampler['input'] as int);
        duration = math.max(duration, times.last);
        channels.add(
          RigChannel(
            target['node'] as int,
            path,
            times,
            _floats(sampler['output'] as int),
          ),
        );
      }
      clips[a['name'] as String] = RigClip(
        a['name'] as String,
        duration,
        channels,
      );
    }

    return AvatarRig._(
      (
        parents: parents,
        rest: rest,
        restT: restT,
        restR: restR,
        restS: restS,
        primitives: primitives,
        inverseBind: inverseBind,
      ),
      materials: materials,
      colors: colors,
      variants: variants,
      clips: clips,
      nodeNames: [for (final n in nodes) n['name'] as String? ?? ''],
    );
  }

  static int _heaviest(Float64List weights, int vertex) {
    var best = 0;
    for (var k = 1; k < 4; k++) {
      if (weights[vertex * 4 + k] > weights[vertex * 4 + best]) best = k;
    }
    return best;
  }

  ({int start, int count, int components, int type, bool normalized}) _view(
    int accessorIndex,
  ) {
    final accessor = list('accessors')[accessorIndex];
    final view = list('bufferViews')[accessor['bufferView'] as int];
    return (
      start:
          binary +
          (view['byteOffset'] as int? ?? 0) +
          (accessor['byteOffset'] as int? ?? 0),
      count: accessor['count'] as int,
      components: switch (accessor['type']) {
        'SCALAR' => 1,
        'VEC2' => 2,
        'VEC3' => 3,
        'VEC4' => 4,
        'MAT4' => 16,
        final other => throw FormatException('Tipo $other no esperado'),
      },
      type: accessor['componentType'] as int,
      normalized: accessor['normalized'] as bool? ?? false,
    );
  }

  double _component(int type, int at, {required bool normalized}) =>
      switch (type) {
        5126 => data.getFloat32(at, Endian.little),
        5121 => data.getUint8(at) / (normalized ? 255 : 1),
        5123 => data.getUint16(at, Endian.little) / (normalized ? 65535 : 1),
        5125 => data.getUint32(at, Endian.little).toDouble(),
        final other => throw FormatException('Número $other no esperado'),
      };

  static int _size(int type) => switch (type) {
    5126 || 5125 => 4,
    5123 => 2,
    _ => 1,
  };

  Float64List _floats(int accessor) {
    final v = _view(accessor);
    final size = _size(v.type);
    return Float64List.fromList([
      for (var i = 0; i < v.count * v.components; i++)
        _component(v.type, v.start + i * size, normalized: v.normalized),
    ]);
  }

  List<int> _integers(int accessor) {
    final v = _view(accessor);
    final size = _size(v.type);
    return [
      for (var i = 0; i < v.count * v.components; i++)
        _component(v.type, v.start + i * size, normalized: false).toInt(),
    ];
  }
}

/// Arma las partes que se ven en una variante: cada triángulo va a su hueso
/// o nodo, en el espacio de ese hueso, y cada parte ordena sus caras en un
/// árbol ([RigNode]).
final class _Assembler {
  _Assembler(this.rig, this.variant);

  final AvatarRig rig;
  final int variant;

  static const _epsilon = 1e-4;

  /// Nodos que se mueven por su cuenta: los huesos y los que anima alguna
  /// animación. Lo demás se pega al primero de ellos hacia arriba.
  late final Set<int> _moving = {
    ...rig._skeleton.inverseBind.keys,
    for (final clip in rig.clips.values)
      for (final c in clip.channels) c.node,
  };

  /// El nodo que lleva a [node] y cómo pasar de [node] a él, en reposo.
  (int, Affine?) _anchor(int node) {
    Affine? toAnchor;
    var at = node;
    while (!_moving.contains(at)) {
      final parent = rig._skeleton.parents[at];
      if (parent == null) break;
      final rest = rig._skeleton.rest[at];
      toAnchor = toAnchor == null ? rest : Affines.times(rest, toAnchor);
      at = parent;
    }
    return (at, toAnchor);
  }

  List<RigPart> build() {
    final faces = <int, List<RigFace>>{};
    final eyes = <int, List<double>>{};
    for (final p in rig._skeleton.primitives) {
      final material = p.byVariant[variant] ?? p.material;
      final name = rig.materials[material];
      if (name == AvatarRig.hidden) continue;
      final kind = name.startsWith('Ojo') ? RigFaceKind.eye : RigFaceKind.plain;
      for (var k = 0; k < p.indices.length; k += 3) {
        final corners = [p.indices[k], p.indices[k + 1], p.indices[k + 2]];
        // El hueso de la mayoría de las esquinas (en estos modelos, todas).
        final joint = p.joints == null
            ? null
            : _majority([for (final c in corners) p.joints![c]]);
        final (node, toLocal) = joint == null
            ? _anchor(p.node)
            : (joint, rig._skeleton.inverseBind[joint]);
        final points = Float64List(9);
        for (final (j, c) in corners.indexed) {
          var x = p.positions[c * 3];
          var y = p.positions[c * 3 + 1];
          var z = p.positions[c * 3 + 2];
          if (toLocal != null) {
            final m = toLocal;
            (x, y, z) = (
              m[0] * x + m[1] * y + m[2] * z + m[3],
              m[4] * x + m[5] * y + m[6] * z + m[7],
              m[8] * x + m[9] * y + m[10] * z + m[11],
            );
          }
          points
            ..[j * 3] = x
            ..[j * 3 + 1] = y
            ..[j * 3 + 2] = z;
        }
        final normal = _normal(points);
        if (normal == null) continue;
        if (name == 'Sonrisa' && p.uvs != null) {
          // La sonrisa es un dibujo transparente: se hace con sus formas.
          if (k == 0) {
            faces.putIfAbsent(node, () => []).addAll(_smile(p, toLocal));
          }
          continue;
        }
        faces
            .putIfAbsent(node, () => [])
            .add(RigFace(points, normal, material, kind));
        if (kind == RigFaceKind.eye) {
          eyes.putIfAbsent(node, () => []).addAll([
            points[1],
            points[4],
            points[7],
          ]);
        }
      }
    }
    for (final leg in [rig.node('pierna_L'), rig.node('pierna_R')]) {
      if (faces[leg] case final list?) _dropTop(list);
    }
    final head = rig.node('cabeza');
    return [
      for (final MapEntry(key: node, value: list) in faces.entries)
        for (final group in node == head ? _hanging(list) : [list])
          if (group.isNotEmpty)
            RigPart(
              node,
              _tree(group),
              _center(group),
              eyeLevel: switch (eyes[node]) {
                final ys? => (ys.reduce(math.min) + ys.reduce(math.max)) / 2,
                null => null,
              },
            ),
    ];
  }

  /// Quita la tapa de arriba de la pierna: queda dentro del pantalón y nunca
  /// se ve, pero al ordenar las partes por su centro se pintaría encima de él
  /// y la pierna parecería cortada.
  static void _dropTop(List<RigFace> faces) {
    var top = double.negativeInfinity;
    for (final f in faces) {
      for (var i = 1; i < f.points.length; i += 3) {
        top = math.max(top, f.points[i]);
      }
    }
    faces.removeWhere((f) {
      if (f.normal[1] < 0.9) return false;
      for (var i = 1; i < f.points.length; i += 3) {
        if (f.points[i] < top - 0.02) return false;
      }
      return true;
    });
  }

  /// Cuánto se traslapan las mitades de la cabeza.
  static const _overlap = 0.03;

  /// La cabeza va en dos mitades, la de atrás y la de adelante: el cabello
  /// largo cuelga detrás o delante del cuerpo, y así se dibuja antes o después
  /// que él según de dónde se mire. Las dos se mueven con la cabeza.
  static List<List<RigFace>> _hanging(List<RigFace> faces) {
    final ahead = Float64List.fromList(const [0, 0, 1]);
    // Los cortes se traslapan un poco: sin eso, se vería una línea entre
    // ellos. Lo que cabe entero en el traslape va solo adelante: repetido,
    // se pintaría encima de lo otro.
    final back = <RigFace>[], front = <RigFace>[], ignored = <RigFace>[];
    for (final f in faces) {
      _divide(f, ahead, -_overlap, front, ignored);
      if (!_within(f, 2, -_overlap, _overlap)) {
        _divide(f, ahead, _overlap, ignored, back);
      }
    }
    return [back, front];
  }

  static bool _within(RigFace f, int axis, double from, double to) {
    for (var i = axis; i < f.points.length; i += 3) {
      if (f.points[i] < from - _epsilon || f.points[i] > to + _epsilon) {
        return false;
      }
    }
    return true;
  }

  /// Pone [f] en [front] o en [back] según el lado del plano en que queda, y
  /// la parte si lo cruza.
  static void _divide(
    RigFace f,
    Float64List normal,
    double offset,
    List<RigFace> front,
    List<RigFace> back,
  ) {
    final (low, high) = _range(f, normal, offset);
    if (low >= -_epsilon) {
      front.add(f);
    } else if (high <= _epsilon) {
      back.add(f);
    } else {
      if (_clip(f, normal, offset, front: true) case final a?) front.add(a);
      if (_clip(f, normal, offset, front: false) case final b?) back.add(b);
    }
  }

  static int _majority(List<int> values) =>
      values[1] == values[2] ? values[1] : values[0];

  static Float64List? _normal(Float64List p) {
    final ax = p[3] - p[0], ay = p[4] - p[1], az = p[5] - p[2];
    final bx = p[6] - p[0], by = p[7] - p[1], bz = p[8] - p[2];
    final nx = ay * bz - az * by,
        ny = az * bx - ax * bz,
        nz = ax * by - ay * bx;
    final length = math.sqrt(nx * nx + ny * ny + nz * nz);
    if (length < 1e-12) return null;
    return Float64List.fromList([nx / length, ny / length, nz / length]);
  }

  static Float64List _center(List<RigFace> faces) {
    final low = [double.infinity, double.infinity, double.infinity];
    final high = [
      double.negativeInfinity,
      double.negativeInfinity,
      double.negativeInfinity,
    ];
    for (final f in faces) {
      for (var i = 0; i < f.points.length; i++) {
        final k = i % 3;
        low[k] = math.min(low[k], f.points[i]);
        high[k] = math.max(high[k], f.points[i]);
      }
    }
    return Float64List.fromList([
      for (var k = 0; k < 3; k++) (low[k] + high[k]) / 2,
    ]);
  }

  /// La sonrisa con las formas del dibujo (256 × 128): las comisuras, la boca
  /// (media elipse) y los dientes, puestas sobre el rectángulo del dibujo.
  List<RigFace> _smile(_Primitive p, Affine? toLocal) {
    final uv = p.uvs!;
    final corners = <(double, double, List<double>)>[];
    final count = p.positions.length ~/ 3;
    for (var v = 0; v < count; v++) {
      var point = [
        p.positions[v * 3],
        p.positions[v * 3 + 1],
        p.positions[v * 3 + 2],
      ];
      if (toLocal != null) {
        final m = toLocal;
        point = [
          for (var r = 0; r < 3; r++)
            m[r * 4] * point[0] +
                m[r * 4 + 1] * point[1] +
                m[r * 4 + 2] * point[2] +
                m[r * 4 + 3],
        ];
      }
      corners.add((uv[v * 2], uv[v * 2 + 1], point));
    }
    // Esquinas del dibujo: (u, v) de 0 a 1, con v hacia abajo.
    List<double> at(double u, double v) {
      final (u0, v0, p00) = corners.reduce(
        (a, b) => a.$1 + a.$2 <= b.$1 + b.$2 ? a : b,
      );
      final (u1, v1, p11) = corners.reduce(
        (a, b) => a.$1 + a.$2 >= b.$1 + b.$2 ? a : b,
      );
      final (_, _, p10) = corners.reduce(
        (a, b) => a.$1 - a.$2 >= b.$1 - b.$2 ? a : b,
      );
      final (_, _, p01) = corners.reduce(
        (a, b) => a.$2 - a.$1 >= b.$2 - b.$1 ? a : b,
      );
      final s = ((u - u0) / (u1 - u0)).clamp(0.0, 1.0);
      final t = ((v - v0) / (v1 - v0)).clamp(0.0, 1.0);
      return [
        for (var k = 0; k < 3; k++)
          p00[k] * (1 - s) * (1 - t) +
              p10[k] * s * (1 - t) +
              p01[k] * (1 - s) * t +
              p11[k] * s * t,
      ];
    }

    final dark = _extra('SonrisaBoca', const [0.0168, 0.0086, 0.0056]);
    final teeth = _extra('SonrisaDientes', const [0.871, 0.775, 0.665]);
    // Un poco hacia afuera de la cara, para quedar encima de la piel.
    final out = _normal(
      Float64List.fromList([...at(0, 1), ...at(1, 1), ...at(1, 0)]),
    )!;
    RigFace polygon(List<(double, double)> points, int material) {
      final flat = <double>[];
      for (final (x, y) in points) {
        final p = at(x / 256, y / 128);
        flat.addAll([for (var k = 0; k < 3; k++) p[k] + out[k] * 0.002]);
      }
      return RigFace(
        Float64List.fromList(flat),
        out,
        material,
        RigFaceKind.plain,
      );
    }

    RigFace rect(double l, double t, double r, double b, int material) =>
        polygon([(l, b), (r, b), (r, t), (l, t)], material);
    final faces = [
      rect(0, 15, 20, 62, dark),
      rect(236, 15, 256, 62, dark),
      polygon(const [
        (15, 60), (22, 76), (40, 90), (66, 102), (96, 109), (128, 111), //
        (160, 109), (190, 102), (216, 90), (234, 76), (241, 60),
      ], dark),
      rect(40, 56, 215, 74, teeth),
    ];
    // De frente a la cámara, como el resto de la cara.
    return [
      for (final f in faces)
        if (_facesOut(f, out)) f else _flip(f),
    ];
  }

  int _extra(String name, List<double> color) {
    final known = rig.materials.indexOf(name);
    if (known >= 0) return known;
    rig.materials.add(name);
    rig.colors.add(color);
    return rig.materials.length - 1;
  }

  static bool _facesOut(RigFace f, Float64List out) {
    final n = _normal(f.points.sublist(0, 9));
    return n == null || n[0] * out[0] + n[1] * out[1] + n[2] * out[2] >= 0;
  }

  static RigFace _flip(RigFace f) {
    final count = f.points.length ~/ 3;
    final points = Float64List(f.points.length);
    for (var i = 0; i < count; i++) {
      final from = (count - 1 - i) * 3;
      points
        ..[i * 3] = f.points[from]
        ..[i * 3 + 1] = f.points[from + 1]
        ..[i * 3 + 2] = f.points[from + 2];
    }
    return RigFace(points, f.normal, f.material, f.kind);
  }

  RigNode? _tree(List<RigFace> faces) {
    if (faces.isEmpty) return null;
    // Entre varios planos posibles, el que menos caras parte y más equilibra.
    var best = faces.first;
    var bestScore = double.infinity;
    final step = (faces.length / 24).ceil();
    for (var i = 0; i < faces.length; i += step) {
      final plane = faces[i];
      var back = 0, front = 0, split = 0;
      for (final f in faces) {
        final (low, high) = _range(f, plane.normal, plane.offset);
        if (low < -_epsilon && high > _epsilon) {
          split++;
        } else if (high > _epsilon) {
          front++;
        } else if (low < -_epsilon) {
          back++;
        }
      }
      final score = split * 8.0 + (back - front).abs();
      if (score < bestScore) {
        bestScore = score;
        best = plane;
      }
    }
    final here = <RigFace>[], back = <RigFace>[], front = <RigFace>[];
    for (final f in faces) {
      final (low, high) = _range(f, best.normal, best.offset);
      if (high <= _epsilon && low >= -_epsilon) {
        here.add(f);
      } else if (low >= -_epsilon) {
        front.add(f);
      } else if (high <= _epsilon) {
        back.add(f);
      } else {
        if (_clip(f, best.normal, best.offset, front: false) case final b?) {
          back.add(b);
        }
        if (_clip(f, best.normal, best.offset, front: true) case final a?) {
          front.add(a);
        }
      }
    }
    return RigNode(best.normal, best.offset, here, _tree(back), _tree(front));
  }

  static double _distance(
    Float64List normal,
    double offset,
    Float64List p,
    int i,
  ) => normal[0] * p[i] + normal[1] * p[i + 1] + normal[2] * p[i + 2] - offset;

  static (double, double) _range(RigFace f, Float64List normal, double offset) {
    var low = double.infinity, high = double.negativeInfinity;
    for (var i = 0; i < f.points.length; i += 3) {
      final d = _distance(normal, offset, f.points, i);
      if (d < low) low = d;
      if (d > high) high = d;
    }
    return (low, high);
  }

  static RigFace? _clip(
    RigFace f,
    Float64List normal,
    double offset, {
    required bool front,
  }) {
    final out = <double>[];
    final n = f.points.length ~/ 3;
    for (var i = 0; i < n; i++) {
      final j = (i + 1) % n;
      final da = _distance(normal, offset, f.points, i * 3) * (front ? 1 : -1);
      final db = _distance(normal, offset, f.points, j * 3) * (front ? 1 : -1);
      if (da >= 0) out.addAll(f.points.sublist(i * 3, i * 3 + 3));
      if ((da > 0 && db < 0) || (da < 0 && db > 0)) {
        final t = da / (da - db);
        for (var k = 0; k < 3; k++) {
          final a = f.points[i * 3 + k], b = f.points[j * 3 + k];
          out.add(a + (b - a) * t);
        }
      }
    }
    if (out.length < 9) return null;
    return RigFace(Float64List.fromList(out), f.normal, f.material, f.kind);
  }
}
