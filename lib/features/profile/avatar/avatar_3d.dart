import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/avatar_palette.dart';
import '../../../domain/profile/avatar_config.dart';
import 'avatar_models.dart';
import 'avatar_rig.dart';

/// Qué parte del avatar se ve. Las alturas van desde los pies.
enum AvatarFraming {
  /// Del pecho hacia arriba (perfil).
  bust(3.38, 3.5, 3.5),

  /// De pies a cabeza (recorrido inicial).
  full(2.4, 3.3, 5.3),

  /// Asomado desde abajo, con sitio para el brazo levantado (widget
  /// cuadrado).
  peek(3.4, 4.2, 3.15),

  /// El trofeo solo, flotando y girando en "objeto_solo" (Inicio, D111).
  item(1.9, 0.9, 1.3);

  const AvatarFraming(this.center, this.width, this.height);

  /// Altura del modelo que va en el centro, y cuánto se ve alrededor.
  final double center;
  final double width;
  final double height;
}

/// Las animaciones del archivo de los avatares (D108), con su nombre en él y
/// su duración en segundos.
enum AvatarClip {
  idle('reposo', 2.4),
  walk('caminar', 1),
  wave('saludar', 2.6),
  cheer('celebrar', 2.2),
  objectFloat('objeto_flotar', 2.4),
  objectTake('objeto_tomar', 1.6),
  objectHold('objeto_sostener', 2.4),
  objectRightHand('objeto_mano_derecha', 2.4),
  objectLeftHand('objeto_mano_izquierda', 2.4),
  objectUse('objeto_usar', 2.4),
  objectShow('objeto_mostrar', 3),
  objectRaise('objeto_levantar', 2.4),
  objectAlone('objeto_solo', 4);

  const AvatarClip(this.file, this.seconds);

  final String file;
  final double seconds;

  Duration get duration => Duration(milliseconds: (seconds * 1000).round());
}

/// Lo que el avatar tiene en la mano, si algo.
enum AvatarItem {
  none(''),
  phone('_telefono'),
  trophy('_trofeo');

  const AvatarItem(this.suffix);

  /// Lo que se agrega al nombre de la variante del archivo.
  final String suffix;
}

/// Postura del avatar: un momento de una animación del archivo, más giros y
/// saltos que se le suman. Los ángulos van en radianes.
final class AvatarPose {
  const AvatarPose({
    this.clip = AvatarClip.idle,
    this.time = 0,
    this.yaw = defaultYaw,
    this.headYaw = 0.1,
    this.headPitch = 0,
    this.headRoll = 0,
    this.lift = 0,
    this.squash = 0,
    this.blink = 0,
    this.rightArm = 0,
  });

  static const defaultYaw = -0.3;

  /// La animación y su segundo.
  final AvatarClip clip;
  final double time;

  /// Giro del cuerpo; con positivo mira hacia la derecha de la pantalla.
  final double yaw;

  /// Giro, cabeceo (positivo, hacia abajo) e inclinación de la cabeza, sobre
  /// los de la animación.
  final double headYaw;
  final double headPitch;
  final double headRoll;

  /// Salto: altura de los pies sobre el piso.
  final double lift;

  /// Aplastamiento: 0,1 = 10 % más bajo y un poco más ancho.
  final double squash;

  /// 0 = ojos abiertos, 1 = cerrados.
  final double blink;

  /// Cuánto sube el brazo derecho hacia el lado, en radianes, en lugar de lo
  /// que haga en la animación (0: lo que diga la animación). Para saludar con
  /// la mano en alto: el saludo del archivo la deja a la altura del pecho.
  final double rightArm;

  /// La misma postura con el cuerpo girado [angle] más.
  AvatarPose turned(double angle) => copyWith(yaw: yaw + angle);

  AvatarPose copyWith({
    AvatarClip? clip,
    double? time,
    double? yaw,
    double? headYaw,
    double? headPitch,
    double? headRoll,
    double? lift,
    double? squash,
    double? blink,
    double? rightArm,
  }) => AvatarPose(
    clip: clip ?? this.clip,
    time: time ?? this.time,
    yaw: yaw ?? this.yaw,
    headYaw: headYaw ?? this.headYaw,
    headPitch: headPitch ?? this.headPitch,
    headRoll: headRoll ?? this.headRoll,
    lift: lift ?? this.lift,
    squash: squash ?? this.squash,
    blink: blink ?? this.blink,
    rightArm: rightArm ?? this.rightArm,
  );

  @override
  bool operator ==(Object other) =>
      other is AvatarPose &&
      other.clip == clip &&
      other.time == time &&
      other.yaw == yaw &&
      other.headYaw == headYaw &&
      other.headPitch == headPitch &&
      other.headRoll == headRoll &&
      other.lift == lift &&
      other.squash == squash &&
      other.blink == blink &&
      other.rightArm == rightArm;

  @override
  int get hashCode => Object.hash(
    clip,
    time,
    yaw,
    headYaw,
    headPitch,
    headRoll,
    lift,
    squash,
    blink,
    rightArm,
  );
}

/// El avatar en 3D (D65, D108), dibujado con `Canvas.drawVertices`: sin motor
/// 3D ni dependencias. Es el único que hay en la app; carga el archivo la
/// primera vez.
class Avatar3d extends StatefulWidget {
  const Avatar3d({
    required this.config,
    this.framing = AvatarFraming.bust,
    this.pose = const AvatarPose(),
    this.item = AvatarItem.none,
    this.alone = false,
    super.key,
  });

  final AvatarConfig config;
  final AvatarFraming framing;
  final AvatarPose pose;
  final AvatarItem item;

  /// Solo [item], sin el avatar (el trofeo de Inicio, D111).
  final bool alone;

  @override
  State<Avatar3d> createState() => _Avatar3dState();
}

class _Avatar3dState extends State<Avatar3d> {
  @override
  void initState() {
    super.initState();
    if (AvatarModels.peek() != null) return;
    unawaited(
      AvatarModels.load().then((_) {
        if (mounted) setState(() {});
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rig = AvatarModels.peek();
    return CustomPaint(
      size: Size.infinite,
      painter: rig == null
          ? null
          : AvatarPainter(
              rig,
              widget.config,
              widget.framing,
              widget.pose,
              item: widget.item,
              alone: widget.alone,
            ),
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
    this.rig,
    this.config,
    this.framing,
    this.pose, {
    this.item = AvatarItem.none,
    this.alone = false,
    this.pitch = defaultPitch,
  });

  static const defaultPitch = 0.11;

  final AvatarRig rig;
  final AvatarConfig config;
  final AvatarFraming framing;
  final AvatarPose pose;
  final AvatarItem item;
  final bool alone;

  /// Desde qué tan arriba se mira, en radianes.
  final double pitch;

  @override
  void paint(Canvas canvas, Size size) => _Render(this, size).paint(canvas);

  /// Los triángulos que dibuja, en píxeles de un cuadro de [size].
  AvatarMesh mesh(Size size) => _Render(this, size).mesh();

  @override
  bool shouldRepaint(AvatarPainter old) =>
      old.rig != rig ||
      old.config != config ||
      old.framing != framing ||
      old.pose != pose ||
      old.item != item ||
      old.alone != alone ||
      old.pitch != pitch;
}

final class _Render {
  _Render(this.painter, this.size);

  final AvatarPainter painter;
  final Size size;

  AvatarRig get rig => painter.rig;
  AvatarPose get pose => painter.pose;

  /// Distancia de la cámara.
  static const _distance = 14.0;

  /// Hacia la luz: de frente, desde arriba y un poco a la izquierda.
  static const _light = [-0.36, 0.60, 0.715];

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
    final framing = painter.framing;
    final scale = math.min(
      size.width / framing.width,
      size.height / framing.height,
    );
    final variant = AvatarModels.variant(
      rig,
      painter.config.style,
      painter.item,
      alone: painter.alone,
    );
    if (scale <= 0 || variant < 0) {
      return (
        positions: Float32List(0),
        colors: Int32List(0),
        indices: Uint16List(0),
      );
    }

    final head = rig.node('cabeza');
    final arm = rig.node('brazo_R');
    final world = rig.pose(
      rig.clips[pose.clip.file],
      pose.time,
      turns: {
        if (head >= 0)
          head: (yaw: pose.headYaw, pitch: pose.headPitch, roll: pose.headRoll),
      },
      replaced: {
        if (arm >= 0 && pose.rightArm != 0)
          // Un poco hacia adelante: así el cabello largo no tapa la mano.
          arm: (yaw: 0, pitch: 0.9, roll: -pose.rightArm),
      },
    );

    // El cuerpo gira sobre sí mismo; la cámara mira al centro del encuadre.
    final view = Affines.times(
      Affines.times(_aroundX(painter.pitch), _aroundY(pose.yaw)),
      Affines.trs([0, -framing.center, 0], const [0, 0, 0, 1], const [1, 1, 1]),
    );
    // Las partes primero: al armarlas se agregan los colores de la sonrisa.
    final visible = rig.parts(variant);
    final colors = _linearColors();

    // De lejos a cerca: cada parte por su centro y, dentro de ella, por su
    // árbol.
    final parts = [
      for (final part in visible)
        () {
          final toCamera = Affines.times(view, world[part.node]);
          final c = part.center;
          final z =
              toCamera[8] * c[0] +
              toCamera[9] * c[1] +
              toCamera[10] * c[2] +
              toCamera[11];
          return (part: part, toCamera: toCamera, z: z);
        }(),
    ]..sort((a, b) => a.z.compareTo(b.z));
    for (final (:part, :toCamera, z: _) in parts) {
      final fromCamera = Affines.inverse(toCamera);
      final eye = [
        fromCamera[2] * _distance + fromCamera[3],
        fromCamera[6] * _distance + fromCamera[7],
        fromCamera[10] * _distance + fromCamera[11],
      ];
      _walk(part, part.tree, eye, toCamera, colors);
    }

    // A píxeles. El salto y el aplastamiento se hacen desde los pies.
    final floor = _project([view[3], view[7], view[11]]).dy;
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

  static Affine _aroundX(double a) {
    final c = math.cos(a), s = math.sin(a);
    return Float64List.fromList([1, 0, 0, 0, 0, c, -s, 0, 0, s, c, 0]);
  }

  static Affine _aroundY(double a) {
    final c = math.cos(a), s = math.sin(a);
    return Float64List.fromList([c, 0, s, 0, 0, 1, 0, 0, -s, 0, c, 0]);
  }

  static Offset _project(List<double> v) {
    final k = _distance / (_distance - v[2]);
    return Offset(v[0] * k, -v[1] * k);
  }

  List<List<double>> _linearColors() => [
    for (var i = 0; i < rig.materials.length; i++)
      switch (AvatarPalette.colorOf(rig.materials[i], painter.config)) {
        final c? => [_toLinear(c.r), _toLinear(c.g), _toLinear(c.b)],
        null => rig.colors[i],
      },
  ];

  static double _toLinear(double v) =>
      v <= 0.04045 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();

  static int _toByte(double linear) {
    final v = linear.clamp(0.0, 1.0);
    final s = v <= 0.0031308 ? v * 12.92 : 1.055 * math.pow(v, 1 / 2.4) - 0.055;
    return (s * 255).round();
  }

  /// Recorre el árbol de lejos a cerca de [eye] (en el espacio de la parte).
  void _walk(
    RigPart part,
    RigNode? node,
    List<double> eye,
    Affine toCamera,
    List<List<double>> colors,
  ) {
    if (node == null) return;
    final n = node.normal;
    final front = n[0] * eye[0] + n[1] * eye[1] + n[2] * eye[2] >= node.offset;
    _walk(part, front ? node.back : node.front, eye, toCamera, colors);
    for (final face in node.faces) {
      _add(part, face, toCamera, colors);
    }
    _walk(part, front ? node.front : node.back, eye, toCamera, colors);
  }

  void _add(RigPart part, RigFace face, Affine m, List<List<double>> colors) {
    final start = _positions.length >> 1;
    final p = face.points;
    final count = p.length ~/ 3;
    final eyeLevel = part.eyeLevel;
    final squint = face.kind == RigFaceKind.eye && eyeLevel != null
        ? 1 - 0.92 * pose.blink
        : 1.0;
    for (var i = 0; i < p.length; i += 3) {
      final x = p[i], z = p[i + 2];
      var y = p[i + 1];
      if (squint != 1) y = eyeLevel! + (y - eyeLevel) * squint;
      final o = _project([
        m[0] * x + m[1] * y + m[2] * z + m[3],
        m[4] * x + m[5] * y + m[6] * z + m[7],
        m[8] * x + m[9] * y + m[10] * z + m[11],
      ]);
      _positions
        ..add(o.dx)
        ..add(o.dy);
    }
    var area = 0.0;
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
    final tint = _tint(colors[face.material], _lightOn(face.normal, m));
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

  /// Cuánta luz recibe una cara y cuánto brillo, según hacia dónde mira.
  static (double, double) _lightOn(Float64List normal, Affine m) {
    var x = m[0] * normal[0] + m[1] * normal[1] + m[2] * normal[2];
    var y = m[4] * normal[0] + m[5] * normal[1] + m[6] * normal[2];
    var z = m[8] * normal[0] + m[9] * normal[1] + m[10] * normal[2];
    final length = math.sqrt(x * x + y * y + z * z);
    if (length > 0) {
      x /= length;
      y /= length;
      z /= length;
    }
    final facing = math.max(0.0, x * _light[0] + y * _light[1] + z * _light[2]);
    return (
      0.5 + 0.54 * facing + 0.09 * y,
      // Un velo claro: sin él, el cabello negro sería una mancha.
      0.016 + 0.036 * facing,
    );
  }

  static int _tint(List<double> color, (double, double) light) =>
      0xFF000000 |
      _toByte(color[0] * light.$1 + light.$2) << 16 |
      _toByte(color[1] * light.$1 + light.$2) << 8 |
      _toByte(color[2] * light.$1 + light.$2);
}
