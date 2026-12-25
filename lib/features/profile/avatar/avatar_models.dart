import 'package:flutter/services.dart';

import '../../../domain/profile/avatar_config.dart';
import 'avatar_3d.dart';
import 'avatar_rig.dart';

/// El archivo de los avatares (D108): los cuatro, el teléfono, el trofeo y las
/// animaciones en uno solo. Se lee del paquete la primera vez que se necesita
/// y queda en memoria.
abstract final class AvatarModels {
  static const asset = 'assets/avatars/avatares_compartidos.glb';

  static AvatarRig? _ready;
  static Future<AvatarRig>? _loading;

  /// El nombre de cada avatar en el archivo.
  static String name(AvatarStyle style) => switch (style) {
    AvatarStyle.maleStraight => 'avatar_1_chico_liso',
    AvatarStyle.femaleStraight => 'avatar_2_chica_lisa',
    AvatarStyle.maleCurly => 'avatar_3_chico_crespo',
    AvatarStyle.femaleCurly => 'avatar_4_chica_crespa',
  };

  /// La variante del archivo para [style] con [item]; −1 si no está. Con
  /// [alone], el objeto sin el avatar ("solo_trofeo", D111).
  static int variant(
    AvatarRig rig,
    AvatarStyle style,
    AvatarItem item, {
    bool alone = false,
  }) => rig.variants.indexOf(
    alone ? 'solo${item.suffix}' : '${name(style)}${item.suffix}',
  );

  /// El archivo, si ya está listo.
  static AvatarRig? peek() => _ready;

  static Future<AvatarRig> load() async {
    if (_ready case final ready?) return ready;
    return _loading ??= () async {
      final data = await rootBundle.load(asset);
      return _ready = AvatarRig.parse(Uint8List.sublistView(data));
    }();
  }

  /// Deja listo el archivo y las partes de [style], para que no se note al
  /// mostrarlo.
  static Future<void> warmUp([AvatarStyle? style]) async {
    final rig = await load();
    for (final s in style == null ? AvatarStyle.values : [style]) {
      final v = variant(rig, s, AvatarItem.none);
      if (v >= 0) rig.parts(v);
    }
  }
}
