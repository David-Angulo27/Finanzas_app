import 'package:flutter/services.dart';

import '../../../domain/profile/avatar_config.dart';
import 'avatar_model.dart';

/// Los modelos 3D ya preparados (D65). Cada uno se lee del paquete la primera
/// vez que se necesita y queda en memoria.
abstract final class AvatarModels {
  static final _ready = <AvatarStyle, AvatarModel>{};

  static String asset(AvatarStyle style) =>
      'assets/avatars/${switch (style) {
        AvatarStyle.maleStraight => 'avatar_1_chico_liso',
        AvatarStyle.femaleStraight => 'avatar_2_chica_lisa',
        AvatarStyle.maleCurly => 'avatar_3_chico_crespo',
        AvatarStyle.femaleCurly => 'avatar_4_chica_crespa',
      }}.glb';

  /// El modelo, si ya está listo.
  static AvatarModel? peek(AvatarStyle style) => _ready[style];

  static Future<AvatarModel> load(AvatarStyle style) async {
    final ready = _ready[style];
    if (ready != null) return ready;
    final data = await rootBundle.load(asset(style));
    return _ready[style] ??= AvatarModel.parse(Uint8List.sublistView(data));
  }

  /// Deja listos los cuatro, uno por uno, para que no se note al mostrarlos.
  static Future<void> loadAll() async {
    for (final style in AvatarStyle.values) {
      await load(style);
    }
  }
}
