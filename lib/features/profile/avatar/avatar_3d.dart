import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/avatar_palette.dart';
import '../../../domain/profile/avatar_config.dart';
import 'avatar_model.dart';
import 'avatar_models.dart';

/// Qué parte del avatar se ve.
enum AvatarFraming {
  /// Del pecho hacia arriba (perfil).
  bust(2.0, 3.5, 3.5),

  /// De pies a cabeza (recorrido inicial).
  full(1.02, 3.3, 5.3),

  /// Asomado desde abajo, con sitio para el brazo levantado (widget
  /// cuadrado).
  peek(2.02, 4.2, 3.15);

  const AvatarFraming(this.center, this.width, this.height);

  /// Altura del modelo que va en el centro, y cuánto se ve alrededor.
  final double center;
  final double width;
  final double height;
}

/// Postura del avatar. Los ángulos van en radianes; todo en cero, de frente.
final class AvatarPose {
  const AvatarPose({
    this.yaw = defaultYaw,
    this.headYaw = 0.1,
    this.headPitch = 0,
    this.headRoll = 0,
    this.leftArm = 0,
    this.rightArm = 0,
    this.lift = 0,
    this.squash = 0,
    this.blink = 0,
  });

  static const defaultYaw = -0.3;

  /// La misma postura con el cuerpo girado [angle] más.
  AvatarPose turned(double angle) => AvatarPose(
    yaw: yaw + angle,
    headYaw: headYaw,
    headPitch: headPitch,
    headRoll: headRoll,
    leftArm: leftArm,
    rightArm: rightArm,
    lift: lift,
    squash: squash,
    blink: blink,
  );

  /// Giro del cuerpo; con positivo mira hacia la derecha de la pantalla.
  final double yaw;

  /// Giro, cabeceo (positivo, hacia abajo) e inclinación de la cabeza, sobre
  /// los del cuerpo.
  final double headYaw;
  final double headPitch;
  final double headRoll;

  /// Cuánto se levantan los brazos hacia los lados (el izquierdo del
  /// personaje se ve a la derecha).
  final double leftArm;
  final double rightArm;

  /// Salto: altura de los pies sobre el piso.
  final double lift;

  /// Aplastamiento: 0,1 = 10 % más bajo y un poco más ancho.
  final double squash;

  /// 0 = ojos abiertos, 1 = cerrados.
  final double blink;
}

/// Un avatar en 3D (D65), dibujado con `Canvas.drawVertices`: sin motor 3D
/// ni dependencias. Carga su modelo la primera vez.
class Avatar3d extends StatefulWidget {
  const Avatar3d({
    required this.config,
    this.framing = AvatarFraming.bust,
    this.pose = const AvatarPose(),
    super.key,
  });

  final AvatarConfig config;
  final AvatarFraming framing;
  final AvatarPose pose;

  @override
  State<Avatar3d> createState() => _Avatar3dState();
}

class _Avatar3dState extends State<Avatar3d> {
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(Avatar3d old) {
    super.didUpdateWidget(old);
    if (old.config.style != widget.config.style) _load();
  }

  void _load() {
    if (AvatarModels.peek(widget.config.style) != null) return;
    unawaited(
      AvatarModels.load(widget.config.style).then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final model = AvatarModels.peek(widget.config.style);
    return CustomPaint(
      size: Size.infinite,
      painter: model == null
          ? null
          : AvatarPainter(model, widget.config, widget.framing, widget.pose),
    );
  }
}

/// Triángulos de color plano, de lejos a cerca: x e y de cada esquina, el
/// color de cada una y las tres esquinas de cada triángulo.
typedef AvatarMesh = ({
  Float32List positions,
  Int32List colors,
  Uint16List indices,
});

/// Dibuja el modelo de atrás hacia adelante (algoritmo del pintor).
class AvatarPainter extends CustomPainter {
  const AvatarPainter(
    this.model,
    this.config,
    this.framing,
    this.pose, {
    this.pitch = defaultPitch,
  });

  static const defaultPitch = 0.11;

  final AvatarModel model;
  final AvatarConfig config;
  final AvatarFraming framing;
  final AvatarPose pose;

  /// Desde qué tan arriba se mira, en radianes.
  final double pitch;

  @override
  void paint(Canvas canvas, Size size) =>
      _Render(model, config, framing, pose, pitch, size).paint(canvas);

  /// Los triángulos que dibuja, en píxeles de un cuadro de [size].
  AvatarMesh mesh(Size size) =>
      _Render(model, config, framing, pose, pitch, size).mesh();

  @override
  bool shouldRepaint(AvatarPainter old) =>
      old.model != model ||
      old.config != config ||
      old.framing != framing ||
      old.pose != pose ||
      old.pitch != pitch;
}

/// Matriz de giro de 3 × 3, por filas.
typedef _Turn = List<double>;

_Turn _aroundX(double a) {
  final c = math.cos(a), s = math.sin(a);
  return [1, 0, 0, 0, c, -s, 0, s, c];
}

_Turn _aroundY(double a) {
  final c = math.cos(a), s = math.sin(a);
  return [c, 0, s, 0, 1, 0, -s, 0, c];
}

_Turn _aroundZ(double a) {
  final c = math.cos(a), s = math.sin(a);
  return [c, -s, 0, s, c, 0, 0, 0, 1];
}

_Turn _times(_Turn a, _Turn b) => [
  for (var r = 0; r < 3; r++)
    for (var c = 0; c < 3; c++)
      a[r * 3] * b[c] + a[r * 3 + 1] * b[c + 3] + a[r * 3 + 2] * b[c + 6],
];

/// Parte del modelo con su giro y su lugar: `giro × (p − pivote) + lugar`.
final class _Part {
  _Part(this.turn, this.pivot, this.place);

  final _Turn turn;
  final List<double> pivot;
  final List<double> place;

  /// Dónde queda [eye] visto desde la parte (el giro al revés).
  List<double> seenFrom(List<double> eye) {
    final d = [for (var k = 0; k < 3; k++) eye[k] - place[k]];
    return [
      for (var k = 0; k < 3; k++)
        turn[k] * d[0] + turn[k + 3] * d[1] + turn[k + 6] * d[2] + pivot[k],
    ];
  }
}

final class _Render {
  _Render(
    this.model,
    AvatarConfig config,
    this.framing,
    this.pose,
    this.pitch,
    this.size,
  ) : _colors = _linearColors(model, config);

  final AvatarModel model;
  final AvatarFraming framing;
  final AvatarPose pose;
  final double pitch;
  final Size size;

  /// Distancia de la cámara.
  static const _distance = 14.0;

  /// Hacia la luz: de frente, desde arriba y un poco a la izquierda.
  static const _light = [-0.36, 0.60, 0.715];

  final List<List<double>> _colors;

  final _positions = <double>[];
  final _tints = <int>[];
  final _indices = <int>[];

  void paint(Canvas canvas) {
    final (:positions, :colors, :indices) = mesh();
    if (indices.isEmpty) return;
    final vertices = ui.Vertices.raw(
      VertexMode.triangles,
      positions,
      colors: colors,
      indices: indices,
    );
    // `dst`: manda el color de cada vértice.
    canvas.drawVertices(vertices, BlendMode.dst, Paint());
    vertices.dispose();
  }

  AvatarMesh mesh() {
    final scale = math.min(
      size.width / framing.width,
      size.height / framing.height,
    );
    if (scale <= 0) {
      return (
        positions: Float32List(0),
        colors: Int32List(0),
        indices: Uint16List(0),
      );
    }

    // El cuerpo gira sobre sí mismo; la cámara mira al centro del encuadre.
    final view = _times(_aroundX(pitch), _aroundY(pose.yaw));
    final target = framing.center;
    final body = _Part(view, [0, target, 0], [0, 0, 0]);
    const eye = [0.0, 0.0, _distance];

    // La cabeza, sobre el cuello.
    final neck = _apply(body, 0, AvatarModel.neck, 0);
    final head = _Part(
      _times(
        view,
        _times(
          _times(_aroundY(pose.headYaw), _aroundX(pose.headPitch)),
          _aroundZ(pose.headRoll),
        ),
      ),
      [0, 0, 0],
      neck,
    );

    final inBody = body.seenFrom(eye);
    final lights = _lights(body.turn);

    final arms = [
      if (pose.leftArm.abs() > 0.01) (model.leftArm, 1.0, pose.leftArm),
      if (pose.rightArm.abs() > 0.01) (model.rightArm, -1.0, pose.rightArm),
    ];
    void drawArm((AvatarNode?, double, double) arm) {
      final (tree, side, raise) = arm;
      final x = AvatarModel.shoulderX * side;
      final part = _Part(
        _times(view, _aroundZ(raise * side)),
        [x, AvatarModel.shoulderY, 0],
        // Un poco hacia afuera, para no entrar en el cabello.
        _apply(
          body,
          x + side * 0.06 * math.sin(raise.abs()),
          AvatarModel.shoulderY,
          0,
        ),
      );
      _walk(tree, part.seenFrom(eye), part, _lights(part.turn));
    }

    // Un brazo levantado va detrás de todo, o delante si la cámara está más
    // afuera que él.
    bool near((AvatarNode?, double, double) arm) =>
        inBody[0] * arm.$2 > AvatarModel.shoulderX;
    arms.where((a) => !near(a)).forEach(drawArm);
    _walk(
      model.body,
      inBody,
      body,
      lights,
      skipLeft: pose.leftArm.abs() > 0.01,
      skipRight: pose.rightArm.abs() > 0.01,
    );
    arms.where(near).forEach(drawArm);
    _walk(model.head, head.seenFrom(eye), head, _lights(head.turn));

    // A píxeles. El salto y el aplastamiento se hacen desde los pies.
    final floor = _project(_apply(body, 0, AvatarModel.bottom, 0)).dy;
    final wide = 1 + pose.squash * 0.5, high = 1 - pose.squash;
    final positions = Float32List(_positions.length);
    for (var i = 0; i < _positions.length; i += 2) {
      final x = _positions[i] * wide;
      final y = floor + (_positions[i + 1] - floor) * high - pose.lift;
      positions[i] = size.width / 2 + x * scale;
      positions[i + 1] = size.height / 2 + y * scale;
    }
    return (
      positions: positions,
      colors: Int32List.fromList(_tints),
      indices: Uint16List.fromList(_indices),
    );
  }

  static List<double> _apply(_Part p, double x, double y, double z) {
    final a = x - p.pivot[0], b = y - p.pivot[1], c = z - p.pivot[2];
    final t = p.turn;
    return [
      t[0] * a + t[1] * b + t[2] * c + p.place[0],
      t[3] * a + t[4] * b + t[5] * c + p.place[1],
      t[6] * a + t[7] * b + t[8] * c + p.place[2],
    ];
  }

  static Offset _project(List<double> v) {
    final k = _distance / (_distance - v[2]);
    return Offset(v[0] * k, -v[1] * k);
  }

  /// Luz sobre cada uno de los seis lados: cuánta y cuánto brillo.
  static List<(double, double)> _lights(_Turn turn) => [
    for (var side = 0; side < 6; side++)
      () {
        final sign = side.isOdd ? 1.0 : -1.0;
        final axis = side >> 1;
        final n = [for (var r = 0; r < 3; r++) turn[r * 3 + axis] * sign];
        final facing = math.max(
          0.0,
          n[0] * _light[0] + n[1] * _light[1] + n[2] * _light[2],
        );
        return (
          0.5 + 0.54 * facing + 0.09 * n[1],
          // Un velo claro: sin él, el cabello negro sería una mancha.
          0.016 + 0.036 * facing,
        );
      }(),
  ];

  static List<List<double>> _linearColors(
    AvatarModel model,
    AvatarConfig config,
  ) => [
    for (var i = 0; i < model.materials.length; i++)
      switch (AvatarPalette.colorOf(model.materials[i], config)) {
        final c? => [_toLinear(c.r), _toLinear(c.g), _toLinear(c.b)],
        null => model.colors[i],
      },
  ];

  static double _toLinear(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

  static int _toByte(double linear) {
    final v = linear.clamp(0.0, 1.0);
    final s = v <= 0.0031308 ? v * 12.92 : 1.055 * math.pow(v, 1 / 2.4) - 0.055;
    return (s * 255).round();
  }

  /// Recorre el árbol de lejos a cerca de [eye].
  void _walk(
    AvatarNode? root,
    List<double> eye,
    _Part part,
    List<(double, double)> lights, {
    bool skipLeft = false,
    bool skipRight = false,
  }) {
    final tints = <int, int>{};
    void visit(AvatarNode? node) {
      if (node == null) return;
      final above = eye[node.axis] >= node.position;
      visit(above ? node.below : node.above);
      for (final face in node.faces) {
        if ((skipLeft && face.kind == FaceKind.leftArm) ||
            (skipRight && face.kind == FaceKind.rightArm)) {
          continue;
        }
        final tint = tints[face.material * 6 + face.side] ??= _tint(
          _colors[face.material],
          lights[face.side],
        );
        _add(face, part, tint);
      }
      visit(above ? node.above : node.below);
    }

    visit(root);
  }

  static int _tint(List<double> color, (double, double) light) =>
      0xFF000000 |
      _toByte(color[0] * light.$1 + light.$2) << 16 |
      _toByte(color[1] * light.$1 + light.$2) << 8 |
      _toByte(color[2] * light.$1 + light.$2);

  /// Alturas entre las que cuelga el cabello largo y las de los ojos.
  static const _hairEnd = 0.6;
  static const _eyeLevel = 0.644;

  /// El cabello largo sigue a la cabeza: pegado a ella arriba, casi quieto
  /// abajo.
  (double, double, double) _hang(double x, double y, double z) {
    final pull =
        0.3 +
        0.7 * ((y - _hairEnd) / (AvatarModel.chin - _hairEnd)).clamp(0.0, 1.0);
    final (cr, sr) = _turnOf(pose.headRoll * pull);
    final (cp, sp) = _turnOf(pose.headPitch * pull);
    final (cy, sy) = _turnOf(pose.headYaw * pull);
    final dy = y - AvatarModel.neck;
    final x1 = x * cr - dy * sr, y1 = x * sr + dy * cr;
    final y2 = y1 * cp - z * sp, z2 = y1 * sp + z * cp;
    return (x1 * cy + z2 * sy, y2 + AvatarModel.neck, z2 * cy - x1 * sy);
  }

  static (double, double) _turnOf(double a) => (math.cos(a), math.sin(a));

  void _add(AvatarFace face, _Part part, int tint) {
    final start = _positions.length >> 1;
    final p = face.points;
    var area = 0.0;
    for (var i = 0; i < p.length; i += 3) {
      var x = p[i], y = p[i + 1], z = p[i + 2];
      switch (face.kind) {
        case FaceKind.eye when pose.blink > 0:
          y = _eyeLevel + (y - _eyeLevel) * (1 - 0.92 * pose.blink);
        case FaceKind.lowHair:
          (x, y, z) = _hang(x, y, z);
        default:
          break;
      }
      final o = _project(_apply(part, x, y, z));
      _positions
        ..add(o.dx)
        ..add(o.dy);
    }
    final count = p.length ~/ 3;
    for (var i = 0; i < count; i++) {
      final a = (start + i) * 2, b = (start + (i + 1) % count) * 2;
      area +=
          _positions[a] * _positions[b + 1] - _positions[b] * _positions[a + 1];
    }
    // De espaldas a la cámara (la y crece hacia abajo): no se ve.
    if (area >= 0) {
      _positions.length = start * 2;
      return;
    }
    for (var i = 0; i < count; i++) {
      _tints.add(tint);
    }
    for (var i = 1; i < count - 1; i++) {
      _indices
        ..add(start)
        ..add(start + i)
        ..add(start + i + 1);
    }
  }
}
