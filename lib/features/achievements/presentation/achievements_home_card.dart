import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/router.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/onboarding_palette.dart';
import '../../../domain/achievements/achievement.dart';
import '../../../domain/profile/avatar_config.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../profile/avatar/avatar_3d.dart';
import '../achievement_providers.dart';
import 'achievement_try.dart';

/// Los logros en Inicio (D111): el trofeo en 3D, cuántos lleva y el siguiente
/// por descubrir, con "Probar". Al tocarla abre Logros, que sigue también en
/// Ajustes.
///
/// El trofeo es el del archivo de los avatares ("solo_trofeo"), sin imágenes
/// nuevas. Gira dos veces al aparecer y se queda quieto; al tocarlo gira otra
/// vez. Así no anima todo el tiempo junto al avatar del saludo.
class AchievementsHomeCard extends ConsumerStatefulWidget {
  const AchievementsHomeCard({super.key});

  @override
  ConsumerState<AchievementsHomeCard> createState() =>
      _AchievementsHomeCardState();
}

class _AchievementsHomeCardState extends ConsumerState<AchievementsHomeCard>
    with SingleTickerProviderStateMixin {
  late final _spin = AnimationController(
    vsync: this,
    duration: AvatarClip.objectAlone.duration,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _play());
  }

  @override
  void dispose() {
    _spin.dispose();
    super.dispose();
  }

  /// Dos vueltas: "objeto_solo" empieza y termina igual, así que se queda de
  /// frente.
  void _play() {
    if (!mounted || MediaQuery.disableAnimationsOf(context)) return;
    _spin
      ..value = 0
      ..repeat(count: 2);
  }

  @override
  Widget build(BuildContext context) {
    final records = ref.watch(achievementsProvider).value ?? const [];
    final earned = {
      for (final r in records)
        if (r.isEarned) r.achievement,
    };
    final total = Achievement.values.length;
    final next = AchievementTry.next(earned);
    final theme = Theme.of(context);
    const on = OnboardingPalette.on;
    final (top, bottom) = OnboardingPalette.indigo;
    return Semantics(
      container: true,
      button: true,
      label:
          'Logros: ${earned.length} de $total.'
          '${next == null ? ' Los tienes todos.' : ' Siguiente: ${next.title}.'}',
      child: Material(
        key: const Key('achievements-home-card'),
        color: bottom,
        borderRadius: BorderRadius.circular(AppRadii.card),
        clipBehavior: Clip.antiAlias,
        child: Ink(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [top, bottom],
            ),
          ),
          child: InkWell(
            onTap: () => context.go(Routes.achievements),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ExcludeSemantics(
                        child: GestureDetector(
                          key: const Key('achievements-home-trophy'),
                          behavior: HitTestBehavior.opaque,
                          onTap: _play,
                          child: SizedBox(
                            width: 88,
                            height: 112,
                            child: RepaintBoundary(
                              child: AnimatedBuilder(
                                animation: _spin,
                                builder: (context, _) => Avatar3d(
                                  config: AvatarConfig.defaults,
                                  framing: AvatarFraming.item,
                                  item: AvatarItem.trophy,
                                  alone: true,
                                  pose: AvatarPose(
                                    clip: AvatarClip.objectAlone,
                                    time:
                                        _spin.value *
                                        AvatarClip.objectAlone.seconds,
                                    yaw: 0,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ExcludeSemantics(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Logros',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: on,
                                ),
                              ),
                              Text(
                                '${earned.length} de $total',
                                key: const Key('achievements-home-count'),
                                style: theme.textTheme.headlineMedium?.copyWith(
                                  color: on,
                                ),
                              ),
                              const SizedBox(height: 8),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  AppRadii.pill,
                                ),
                                child: LinearProgressIndicator(
                                  value: earned.length / total,
                                  minHeight: 8,
                                  color: on,
                                  backgroundColor: OnboardingPalette.glass,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      const ExcludeSemantics(
                        child: Icon(Icons.chevron_right, color: on),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  _Next(next),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// El siguiente logro por descubrir, con su pista y "Probar".
class _Next extends StatelessWidget {
  const _Next(this.next);

  final Achievement? next;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    const on = OnboardingPalette.on;
    final a = next;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: OnboardingPalette.glass,
        borderRadius: BorderRadius.circular(AppRadii.field),
        border: Border.all(color: OnboardingPalette.glassLine),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: a == null
            ? Text(
                '¡Los tienes todos! Gracias por cuidar tu dinero con Hoymoni.',
                style: theme.textTheme.bodyMedium?.copyWith(color: on),
              )
            : Row(
                children: [
                  EmojiIcon(a.emoji, size: 32, dark: true),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ExcludeSemantics(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            a.group == AchievementGroup.discover
                                ? 'Por descubrir'
                                : 'Siguiente logro',
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: on,
                            ),
                          ),
                          Text(
                            a.title,
                            key: const Key('achievements-home-next'),
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: on,
                            ),
                          ),
                          Text(
                            AchievementTry.tip(a) ?? a.description,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: on,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (AchievementTry.canTry(a)) ...[
                    const SizedBox(width: 8),
                    FilledButton(
                      key: const Key('achievements-home-try'),
                      style: FilledButton.styleFrom(
                        backgroundColor: OnboardingPalette.chosen,
                        foregroundColor: OnboardingPalette.onChosen,
                      ),
                      onPressed: () => AchievementTry.open(context, a),
                      child: const Text('Probar'),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}
