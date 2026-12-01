import 'package:finanzas_app/domain/profile/avatar_config.dart';
import 'package:finanzas_app/features/profile/avatar/voxel_avatar.dart';
import 'package:finanzas_app/features/profile/avatar/voxel_model.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Set<(int, int, int)> cellsOf(AvatarStyle style, Set<VoxelPart> parts) => {
    for (final e in VoxelModel.of(style).cells.entries)
      if (parts.contains(e.value)) e.key,
  };

  // (La capucha no entra: el pelo largo la tapa por detrás, como debe.)
  test('un solo cuerpo: rostro y cordones iguales en los 4', () {
    const shared = {
      VoxelPart.iris,
      VoxelPart.eyeWhite,
      VoxelPart.mouth,
      VoxelPart.cord,
    };
    final base = cellsOf(AvatarStyle.maleStraight, shared);
    expect(base, isNotEmpty);
    for (final style in AvatarStyle.values) {
      expect(cellsOf(style, shared), base, reason: style.name);
    }
  });

  test('cada peinado tiene su propia forma de cabello', () {
    const hair = {VoxelPart.hair, VoxelPart.hairShade};
    final shapes = {
      for (final style in AvatarStyle.values) cellsOf(style, hair),
    };
    expect(shapes, hasLength(4));
  });

  // Medido: 650–900 caras (1.300–1.800 triángulos) en una sola llamada.
  test('presupuesto de rendimiento: menos de 1.000 caras por avatar', () {
    for (final style in AvatarStyle.values) {
      final config = AvatarConfig.defaults.copyWith(style: style);
      final mesh = VoxelMesh.of(config, yaw: VoxelAvatar.defaultYaw);
      expect(mesh.faceCount, lessThan(1000), reason: style.name);
      // Misma configuración y giro: se reutiliza, no se vuelve a armar.
      expect(VoxelMesh.of(config, yaw: VoxelAvatar.defaultYaw), same(mesh));
    }
  });
}
