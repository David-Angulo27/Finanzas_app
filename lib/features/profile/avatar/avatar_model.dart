import 'dart:typed_data';

import 'glb_reader.dart';

/// Hacia dónde mira una cara: −x, +x, −y, +y, −z, +z. Todas son rectas.
typedef FaceSide = int;

/// Un pedazo de cara del modelo: polígono plano con su color y su lado.
final class AvatarFace {
  const AvatarFace(this.points, this.side, this.material, this.kind);

  /// Esquinas seguidas en x, y, z.
  final Float64List points;
  final FaceSide side;
  final int material;
  final FaceKind kind;

  int get axis => side >> 1;
  int get sign => side.isOdd ? 1 : -1;
}

/// Caras que se mueven distinto al resto de su parte.
enum FaceKind {
  plain,

  /// Cabello por debajo del mentón: la cabeza lo arrastra cada vez menos.
  lowHair,
  leftArm,
  rightArm,

  /// Se achican al parpadear.
  eye,
}

/// Plano que separa el espacio en dos; las caras que están en él y, a cada
/// lado, otro nodo. Recorrerlo desde la cámara da el orden exacto de lejos a
/// cerca, sin ordenar en cada cuadro.
final class AvatarNode {
  AvatarNode(this.axis, this.position, this.faces, this.below, this.above);

  final int axis;
  final double position;
  final List<AvatarFace> faces;
  final AvatarNode? below;
  final AvatarNode? above;
}

/// Un avatar listo para dibujar (D65): el cuerpo, la cabeza (con su origen en
/// el cuello) y los brazos aparte, para poder levantarlos.
final class AvatarModel {
  AvatarModel._({
    required this.materials,
    required this.colors,
    required this.body,
    required this.head,
    required this.leftArm,
    required this.rightArm,
    required this.faceCount,
  });

  factory AvatarModel.parse(Uint8List glb) =>
      _Builder(GlbReader.read(glb)).build();

  /// Nombres de los materiales, en el orden de [AvatarFace.material].
  final List<String> materials;

  /// Color propio de cada material (lineal); el de piel, cabello y ojos lo
  /// reemplaza la elección del usuario.
  final List<List<double>> colors;
  final AvatarNode? body;
  final AvatarNode? head;
  final AvatarNode? leftArm;
  final AvatarNode? rightArm;

  /// Caras después de preparar el modelo (para las pruebas).
  final int faceCount;

  /// Altura del cuello: ahí gira la cabeza.
  static const neck = 1.4;

  /// Mentón, en la altura del cuerpo.
  static const chin = neck + 0.026;

  /// Hombro (x, y); el otro, con x negativa.
  static const shoulderX = 0.86, shoulderY = 1.06;

  /// De los pies a lo más alto del cabello.
  static const bottom = -1.38, top = 3.42;
}

/// Bloque con su color y su grupo.
final class _Box {
  _Box(this.low, this.high, this.material, this.kind);

  final List<double> low;
  final List<double> high;
  final int material;
  final FaceKind kind;

  bool get isArm => kind == FaceKind.leftArm || kind == FaceKind.rightArm;
}

/// Pasa de bloques sueltos a las caras que se pueden llegar a ver, y las
/// ordena en un árbol ([AvatarNode]). Se hace una vez por modelo.
final class _Builder {
  _Builder(this.shapes);

  final List<GlbShape> shapes;
  final _materials = <String>[];
  final _colors = <List<double>>[];
  var _count = 0;

  static const _epsilon = 1e-4;

  int _material(String name, List<double> color) {
    final known = _materials.indexOf(name);
    if (known >= 0) return known;
    _materials.add(name);
    _colors.add(color);
    return _materials.length - 1;
  }

  AvatarModel build() {
    final body = <_Box>[], head = <_Box>[], arms = <_Box>[];
    final decals = <AvatarFace>[];
    for (final shape in shapes) {
      final onHead = shape.node == 'Cabeza';
      final material = _material(shape.material, shape.color);
      for (final b in shape.boxes) {
        final low = b.sublist(0, 3), high = b.sublist(3);
        if (onHead) {
          if (shape.material.startsWith('Pelo') &&
              low[1] < AvatarModel.chin - AvatarModel.neck) {
            // El cabello largo se parte en el mentón: lo de abajo va con el
            // cuerpo.
            const cut = AvatarModel.chin - AvatarModel.neck;
            body.add(
              _Box(
                [low[0], low[1] + AvatarModel.neck, low[2]],
                [high[0], _min(high[1], cut) + AvatarModel.neck, high[2]],
                material,
                FaceKind.lowHair,
              ),
            );
            if (high[1] <= cut) continue;
            low[1] = cut;
          }
          head.add(_Box(low, high, material, FaceKind.plain));
        } else if (high[0] < -0.6 || low[0] > 0.6) {
          final kind = low[0] > 0 ? FaceKind.leftArm : FaceKind.rightArm;
          arms.add(_Box(low, high, material, kind));
        } else {
          body.add(_Box(low, high, material, FaceKind.plain));
        }
      }
      for (final q in shape.quads) {
        if (shape.material == 'Sonrisa') {
          decals.addAll(_smile(q));
        } else {
          final eye = shape.material.startsWith('Ojo');
          decals.add(
            AvatarFace(q, 5, material, eye ? FaceKind.eye : FaceKind.plain),
          );
        }
      }
    }
    AvatarNode? tree(List<AvatarFace> faces) => _tree(faces);
    List<_Box> arm(FaceKind kind) => [
      for (final b in arms)
        if (b.kind == kind) b,
    ];
    return AvatarModel._(
      // Los brazos también van con el cuerpo (mientras están abajo), para que
      // el cabello largo los tape bien. No tapan nada: se pueden levantar.
      body: tree(_visible([...body, ...arms], body)),
      head: tree([..._visible(head, head), ...decals]),
      leftArm: tree(_visible(arm(FaceKind.leftArm), arm(FaceKind.leftArm))),
      rightArm: tree(_visible(arm(FaceKind.rightArm), arm(FaceKind.rightArm))),
      materials: _materials,
      colors: _colors,
      faceCount: _count,
    );
  }

  static double _min(double a, double b) => a < b ? a : b;

  /// La sonrisa es un dibujo transparente; aquí, sus mismas formas en
  /// polígonos: las comisuras, la boca (media elipse) y los dientes.
  List<AvatarFace> _smile(Float64List quad) {
    final left = quad[0], bottom = quad[1], z = quad[2];
    final width = quad[6] - left, height = quad[7] - bottom;
    final dark = _material('SonrisaBoca', const [0.0168, 0.0086, 0.0056]);
    final teeth = _material('SonrisaDientes', const [0.871, 0.775, 0.665]);
    // Medidas del dibujo original, de 256 × 128.
    AvatarFace polygon(List<(double, double)> points, int material) =>
        AvatarFace(
          Float64List.fromList([
            for (final (x, y) in points) ...[
              left + x / 256 * width,
              bottom + (1 - y / 128) * height,
              z,
            ],
          ]),
          5,
          material,
          FaceKind.plain,
        );
    AvatarFace rect(double l, double t, double r, double b, int material) =>
        polygon([(l, b), (r, b), (r, t), (l, t)], material);
    return [
      rect(0, 15, 20, 62, dark),
      rect(236, 15, 256, 62, dark),
      polygon(const [
        (15, 60), (22, 76), (40, 90), (66, 102), (96, 109), (128, 111), //
        (160, 109), (190, 102), (216, 90), (234, 76), (241, 60),
      ], dark),
      rect(40, 56, 215, 74, teeth),
    ];
  }

  /// Caras de [boxes] que quedan a la vista: se recorta lo que está dentro de
  /// algún bloque de [solids].
  List<AvatarFace> _visible(List<_Box> boxes, List<_Box> solids) {
    final faces = <AvatarFace>[];
    for (final box in boxes) {
      for (var side = 0; side < 6; side++) {
        final axis = side >> 1;
        final (u, v) = switch (axis) {
          0 => (1, 2),
          1 => (2, 0),
          _ => (0, 1),
        };
        final at = side.isOdd ? box.high[axis] : box.low[axis];
        final outside = at + (side.isOdd ? _epsilon : -_epsilon);
        // Rectángulos (u0, v0, u1, v1) que quedan de la cara.
        var pieces = [(box.low[u], box.low[v], box.high[u], box.high[v])];
        for (final solid in solids) {
          if (identical(solid, box) ||
              outside <= solid.low[axis] ||
              outside >= solid.high[axis]) {
            continue;
          }
          pieces = [
            for (final p in pieces)
              ..._subtract(p, (
                solid.low[u],
                solid.low[v],
                solid.high[u],
                solid.high[v],
              )),
          ];
        }
        for (final (u0, v0, u1, v1) in pieces) {
          Float64List corner(double a, double b) => Float64List(3)
            ..[axis] = at
            ..[u] = a
            ..[v] = b;
          final corners = [
            corner(u0, v0),
            corner(u1, v0),
            corner(u1, v1),
            corner(u0, v1),
          ];
          faces.add(
            AvatarFace(
              Float64List.fromList([
                for (final c in side.isOdd ? corners : corners.reversed) ...c,
              ]),
              side,
              box.material,
              box.kind,
            ),
          );
        }
      }
    }
    return faces;
  }

  static List<(double, double, double, double)> _subtract(
    (double, double, double, double) from,
    (double, double, double, double) cut,
  ) {
    final (u0, v0, u1, v1) = from;
    final (a0, b0, a1, b1) = cut;
    if (a0 >= u1 - _epsilon ||
        a1 <= u0 + _epsilon ||
        b0 >= v1 - _epsilon ||
        b1 <= v0 + _epsilon) {
      return [from];
    }
    final l = a0 > u0 ? a0 : u0, r = a1 < u1 ? a1 : u1;
    return [
      if (a0 > u0 + _epsilon) (u0, v0, a0, v1),
      if (a1 < u1 - _epsilon) (a1, v0, u1, v1),
      if (b0 > v0 + _epsilon) (l, v0, r, b0),
      if (b1 < v1 - _epsilon) (l, b1, r, v1),
    ];
  }

  AvatarNode? _tree(List<AvatarFace> faces) {
    if (faces.isEmpty) return null;
    // Entre varios planos posibles, el que menos caras parte y más equilibra.
    var bestScore = double.infinity;
    var axis = 0;
    var at = 0.0;
    final step = (faces.length / 20).ceil();
    for (var i = 0; i < faces.length; i += step) {
      final a = faces[i].axis, p = faces[i].points[faces[i].axis];
      var below = 0, above = 0, split = 0;
      for (final f in faces) {
        final (low, high) = _range(f, a);
        if (low < p - _epsilon && high > p + _epsilon) {
          split++;
        } else if (high > p + _epsilon) {
          above++;
        } else if (low < p - _epsilon) {
          below++;
        }
      }
      final score = split * 8.0 + (below - above).abs();
      if (score < bestScore) {
        bestScore = score;
        axis = a;
        at = p;
      }
    }
    final here = <AvatarFace>[], below = <AvatarFace>[], above = <AvatarFace>[];
    for (final f in faces) {
      final (low, high) = _range(f, axis);
      if (high <= at + _epsilon && low >= at - _epsilon) {
        here.add(f);
      } else if (low >= at - _epsilon) {
        above.add(f);
      } else if (high <= at + _epsilon) {
        below.add(f);
      } else {
        below.add(_clip(f, axis, at, above: false));
        above.add(_clip(f, axis, at, above: true));
      }
    }
    _count += here.length;
    return AvatarNode(axis, at, here, _tree(below), _tree(above));
  }

  static (double, double) _range(AvatarFace f, int axis) {
    var low = f.points[axis], high = low;
    for (var i = axis + 3; i < f.points.length; i += 3) {
      if (f.points[i] < low) low = f.points[i];
      if (f.points[i] > high) high = f.points[i];
    }
    return (low, high);
  }

  static AvatarFace _clip(
    AvatarFace f,
    int axis,
    double at, {
    required bool above,
  }) {
    final out = <double>[];
    final n = f.points.length ~/ 3;
    for (var i = 0; i < n; i++) {
      final a = f.points.sublist(i * 3, i * 3 + 3);
      final j = (i + 1) % n;
      final b = f.points.sublist(j * 3, j * 3 + 3);
      final da = above ? a[axis] - at : at - a[axis];
      final db = above ? b[axis] - at : at - b[axis];
      if (da >= 0) out.addAll(a);
      if ((da > 0 && db < 0) || (da < 0 && db > 0)) {
        final t = da / (da - db);
        out.addAll([for (var k = 0; k < 3; k++) a[k] + (b[k] - a[k]) * t]);
      }
    }
    return AvatarFace(Float64List.fromList(out), f.side, f.material, f.kind);
  }
}
