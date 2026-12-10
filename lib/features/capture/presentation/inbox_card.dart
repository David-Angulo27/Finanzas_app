import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/capture_colors.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../domain/capture/capture_inbox.dart';
import '../../../shared/widgets/money_text.dart';
import '../capture_providers.dart';
import 'capture_widgets.dart';

/// Bandeja "Movimientos detectados" en Inicio, aparte de "Por confirmar" (los
/// recurrentes).
class CaptureInboxCard extends ConsumerStatefulWidget {
  const CaptureInboxCard({super.key});

  @override
  ConsumerState<CaptureInboxCard> createState() => _CaptureInboxCardState();
}

class _CaptureInboxCardState extends ConsumerState<CaptureInboxCard> {
  bool _marked = false;

  /// Desde que se ve por primera vez cuentan los 7 días de "Nuevo".
  void _markSeen() {
    if (_marked) return;
    _marked = true;
    final repo = ref.read(captureSettingsRepositoryProvider);
    unawaited(repo.markInboxSeen(ref.read(clockProvider).now()));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = CaptureColors.of(context);
    final items = ref.watch(captureInboxProvider);
    final prefs = ref.watch(capturePreferencesProvider).value;
    if (prefs != null && prefs.inboxFirstSeenAt == null) _markSeen();
    final problem = switch (ref.watch(captureBlockProvider).value) {
      CaptureBlock.autoStart =>
        'Tu teléfono puede detener la detección. Toca para arreglarlo.',
      CaptureBlock.disconnected =>
        'Tu teléfono detuvo la detección. Toca para arreglarlo.',
      null => null,
    };
    final isNew = prefs?.showsNewLabel(ref.watch(clockProvider).now()) ?? false;

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: CaptureContainer(
        key: const Key('capture-inbox'),
        onTap: () => context.go(Routes.detected),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ContactlessWalletIcon(size: 28, color: colors.accent),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Movimientos detectados',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.textStrong,
                          ),
                        ),
                        Text(
                          problem ??
                              (items.isEmpty
                                  ? 'Nada por revisar. Puedes pegar un '
                                        'mensaje de tu banco.'
                                  : 'Revísalos: nada se registra sin ti.'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: problem == null
                                ? colors.textSoft
                                : FinanceColors.of(context).warning,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (items.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Semantics(
                      label: '${items.length} por revisar',
                      excludeSemantics: true,
                      child: CaptureBadge('${items.length}'),
                    ),
                  ] else if (isNew) ...[
                    const SizedBox(width: 8),
                    const CaptureBadge('Nuevo'),
                  ],
                ],
              ),
              for (final item in items.take(2)) ...[
                const SizedBox(height: 8),
                _Row(item),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.item);

  final InboxItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final t = item.transaction;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(AppRadii.field),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        // Con letra grande el importe baja de renglón.
        child: SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            children: [
              Text(
                t.merchant ?? t.type.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyLarge,
              ),
              if (t.amount case final amount?)
                MoneyText(amount, style: theme.textTheme.titleMedium)
              else
                Text('Sin importe', style: theme.textTheme.bodyMedium),
            ],
          ),
        ),
      ),
    );
  }
}
