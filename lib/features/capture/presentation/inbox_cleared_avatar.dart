import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../domain/profile/avatar_config.dart';
import '../../profile/avatar/avatar_3d.dart';
import '../../profile/avatar/avatar_motion.dart';

/// El avatar celebra, una vez, que la bandeja quedó vacía, y se queda de pie
/// junto al texto (D81).
class InboxClearedAvatar extends ConsumerStatefulWidget {
  const InboxClearedAvatar({super.key});

  @override
  ConsumerState<InboxClearedAvatar> createState() => _InboxClearedAvatarState();
}

class _InboxClearedAvatarState extends ConsumerState<InboxClearedAvatar>
    with SingleTickerProviderStateMixin {
  late final _play = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2300),
  );

  /// Espera a que se cierre la hoja de confirmar, aparece y celebra.
  static const _enter = Interval(0.12, 0.3, curve: Curves.easeOutBack);
  static const _cheer = Interval(0.34, 1);
  bool _started = false;

  static const _height = 112.0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Con otra pantalla encima no se vería: espera a que se quite.
    if (_started || !TickerMode.valuesOf(context).enabled) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _play.value = 1;
    } else {
      unawaited(_play.forward());
    }
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final avatar = AvatarConfig.parse(
      ref.watch(profileProvider.select((p) => p.value?.avatarKey)),
    );
    return ExcludeSemantics(
      child: RepaintBoundary(
        child: SizedBox(
          width: _height * 0.7,
          height: _height,
          child: AnimatedBuilder(
            animation: _play,
            builder: (context, _) => Transform.scale(
              scale: _enter.transform(_play.value),
              alignment: Alignment.bottomCenter,
              child: Avatar3d(
                config: avatar,
                framing: AvatarFraming.full,
                pose: AvatarMove.cheer.at(
                  _cheer.transform(_play.value),
                  look: -0.5,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
