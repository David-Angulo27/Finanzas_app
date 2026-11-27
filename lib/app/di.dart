import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/clock.dart';
import '../data/database/app_database.dart';
import '../data/repositories/drift_profile_repository.dart';
import '../domain/profile/user_profile.dart';

/// Proveedores de infraestructura. Las pruebas los sustituyen con
/// `ProviderScope(overrides: [...])` (por ejemplo, una base de datos en memoria).

final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase.open();
  ref.onDispose(db.close);
  return db;
});

final clockProvider = Provider<Clock>((ref) => const SystemClock());

final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => DriftProfileRepository(ref.watch(databaseProvider)),
);

/// Perfil observado en vivo: cualquier cambio en la base de datos se refleja
/// automáticamente en todas las pantallas.
final profileProvider = StreamProvider<UserProfile>(
  (ref) => ref.watch(profileRepositoryProvider).watch(),
);
