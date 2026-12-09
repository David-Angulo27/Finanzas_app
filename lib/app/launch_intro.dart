import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../features/security/presentation/brand_intro.dart';
import 'account.dart';
import 'app_lock.dart';
import 'di.dart';
import 'home_entrance.dart';

/// Pone la animación de entrada (D64) encima de [child] una sola vez, al
/// abrir la app. Debajo, la app carga en paralelo y decide su destino de
/// siempre (recorrido inicial, cuenta, bloqueo o inicio).
class LaunchIntro extends ConsumerStatefulWidget {
  const LaunchIntro({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<LaunchIntro> createState() => _LaunchIntroState();
}

class _LaunchIntroState extends ConsumerState<LaunchIntro> {
  bool _showing = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _setCovering(covering: true);
    });
  }

  void _setCovering({required bool covering}) =>
      ref.read(introShowingProvider.notifier).set(showing: covering);

  /// El destino ya se puede pintar: se sabe cuál es y cargó (o falló: cada
  /// pantalla muestra su propio error).
  bool _ready() {
    if (ref.watch(databaseSuspendedProvider)) return true;
    final profile = ref.watch(profileProvider);
    if (profile.hasError) return true;
    if (!profile.hasValue) return false;
    final status = ref.watch(appLockProvider.select((s) => s.status));
    final accountLoaded = ref.watch(accountProvider.select((a) => a.loaded));
    if (status == LockStatus.loading || !accountLoaded) return false;
    if (status == LockStatus.locked) return true;
    return [
      ref.watch(accountBalancesProvider),
      ref.watch(transactionsProvider),
      ref.watch(totalsProvider),
    ].every((v) => v.hasValue || v.hasError);
  }

  @override
  Widget build(BuildContext context) => Stack(
    textDirection: TextDirection.ltr,
    fit: StackFit.expand,
    children: [
      widget.child,
      if (_showing)
        BrandIntro(
          ready: _ready(),
          onLeaving: () => _setCovering(covering: false),
          onFinished: () => setState(() => _showing = false),
        ),
    ],
  );
}
