import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../domain/achievements/achievement.dart';
import '../../../domain/profile/avatar_config.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../profile/avatar/avatar_3d.dart';
import '../achievement_providers.dart';

/// Los 8 logros (D109): los ganados con su fecha y sus veces, y los que
/// faltan, con qué los gana. Nunca muestra importes.
class AchievementsPage extends ConsumerWidget {
  const AchievementsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final records = {
      for (final r
          in ref.watch(achievementsProvider).value ??
              const <AchievementRecord>[])
        r.achievement: r,
    };
    final profile = ref.watch(profileProvider).value;
    final earned = records.values.where((r) => r.isEarned).length;
    final total = Achievement.values.length;
    final theme = Theme.of(context);
    final cards = [
      for (final a in Achievement.values)
        _AchievementCard(achievement: a, record: records[a]),
    ];
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Logros')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 32)),
        children: [
          Row(
            children: [
              ExcludeSemantics(
                child: RepaintBoundary(
                  child: SizedBox(
                    width: 84,
                    height: 120,
                    child: Avatar3d(
                      config: AvatarConfig.parse(profile?.avatarKey),
                      framing: AvatarFraming.full,
                      item: AvatarItem.trophy,
                      pose: const AvatarPose(
                        clip: AvatarClip.objectHold,
                        time: 0.6,
                        yaw: 0.25,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '$earned de $total',
                      key: const Key('achievements-earned'),
                      style: theme.textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Celebran hábitos que cuidan tu dinero, sin rachas '
                      'ni presión.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(AppRadii.pill),
                      child: LinearProgressIndicator(
                        value: earned / total,
                        minHeight: 8,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          for (var i = 0; i < cards.length; i += 2) ...[
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: cards[i]),
                  const SizedBox(width: 12),
                  Expanded(
                    child: i + 1 < cards.length
                        ? cards[i + 1]
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 12),
          if (profile != null)
            Card(
              child: SwitchListTile(
                key: const Key('achievements-celebrate'),
                secondary: const Icon(Icons.celebration_outlined),
                title: const Text('Celebrar en Inicio'),
                subtitle: const Text(
                  'Tu avatar te avisa una vez, con el trofeo, al ganar un '
                  'logro',
                ),
                value: profile.celebrateAchievements,
                onChanged: (on) => unawaited(
                  ref
                      .read(profileRepositoryProvider)
                      .setCelebrateAchievements(enabled: on),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AchievementCard extends StatelessWidget {
  const _AchievementCard({required this.achievement, required this.record});

  final Achievement achievement;
  final AchievementRecord? record;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final r = record;
    final earned = r?.isEarned ?? false;
    final status = switch (r) {
      AchievementRecord(isEarned: false) || null => 'Aún no',
      AchievementRecord(:final earnedAt?) => DateLabels.full(
        LocalDate.fromDateTime(earnedAt.toLocal()),
      ),
      _ => 'Ya lo tenías',
    };
    return Semantics(
      container: true,
      label:
          '${achievement.title}. ${achievement.description} '
          '${earned ? 'Ganado' : 'Aún no ganado'}'
          '${(r?.count ?? 0) > 1 ? ', ${r!.count} veces' : ''}.',
      excludeSemantics: true,
      child: Card(
        key: Key('achievement-${achievement.name}'),
        margin: EdgeInsets.zero,
        color: earned ? scheme.primaryContainer : null,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Opacity(
                    opacity: earned ? 1 : 0.35,
                    child: EmojiIcon(achievement.emoji, size: 36),
                  ),
                  const Spacer(),
                  if ((r?.count ?? 0) > 1)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        borderRadius: BorderRadius.circular(AppRadii.pill),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        child: Text(
                          '×${r!.count}',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.onPrimary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                achievement.title,
                style: theme.textTheme.titleSmall?.copyWith(
                  color: earned ? scheme.onPrimaryContainer : null,
                ),
              ),
              const SizedBox(height: 4),
              Expanded(
                child: Text(
                  achievement.description,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: earned
                        ? scheme.onPrimaryContainer
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                status,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: earned
                      ? scheme.onPrimaryContainer
                      : scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
