import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/capture_colors.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../domain/profile/avatar_config.dart';
import '../../onboarding/presentation/onboarding_art.dart';
import '../../onboarding/presentation/onboarding_hero.dart';
import '../../onboarding/presentation/onboarding_widgets.dart';
import '../capture_providers.dart';
import 'auto_capture_page.dart';
import 'capture_widgets.dart';

/// La captura automática ya escucha: está encendida y con permiso.
final captureReadyProvider = Provider<bool>(
  (ref) =>
      (ref.watch(capturePreferencesProvider).value?.isEnabled ?? false) &&
      (ref.watch(capturePermissionProvider).value ?? false),
);

/// Presentación de la captura automática (D66): un paso del recorrido inicial
/// y, para quien ya usaba la app, una novedad que se ve una sola vez.
class CaptureIntroStep extends ConsumerWidget {
  const CaptureIntroStep({this.isNews = false, super.key});

  /// Su lugar en el recorrido.
  static const step = 7;

  /// Con la etiqueta "Nuevo".
  final bool isNews;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final supported = ref.watch(captureBridgeProvider).isSupported;
    return OnboardingStep(
      step: step,
      art: const CaptureArt(),
      children: [
        if (isNews)
          const Padding(
            padding: EdgeInsets.only(bottom: 12),
            child: Center(child: _CaptureTheme(child: CaptureBadge('Nuevo'))),
          ),
        if (supported) ...const [
          StepTitle('Tus gastos se registran solos, tú decides'),
          StepText(
            'Conecta los SMS de tu banco y Google Wallet: detectamos cada '
            'pago al instante y lo dejamos en tu bandeja para que lo '
            'confirmes.',
          ),
        ] else ...const [
          // En iOS ninguna app puede leer los mensajes de otra.
          StepTitle('Tus gastos casi se registran solos'),
          StepText(
            'Pega el mensaje de tu banco y lo dejamos listo en tu bandeja '
            'para que lo confirmes.',
          ),
        ],
        const StepText(
          'Nada se descuenta sin tu aprobación, y los mensajes se leen solo en '
          'tu teléfono.',
        ),
      ],
    );
  }
}

/// "Activar ahora" y "Más tarde".
class CaptureIntroActions extends StatelessWidget {
  const CaptureIntroActions({
    required this.onActivate,
    required this.onLater,
    super.key,
  });

  /// Nulo mientras se activa.
  final VoidCallback? onActivate;
  final VoidCallback? onLater;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _CaptureTheme(
        child: SizedBox(
          height: 52,
          child: CaptureButton(
            key: const Key('capture-intro-activate'),
            label: 'Activar ahora',
            onPressed: onActivate,
          ),
        ),
      ),
      const SizedBox(height: 10),
      OutlinedButton(
        key: const Key('capture-intro-later'),
        onPressed: onLater,
        style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
        child: const Text('Más tarde'),
      ),
    ],
  );
}

/// Sobre el fondo violeta del recorrido, siempre los tonos claros.
class _CaptureTheme extends StatelessWidget {
  const _CaptureTheme({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        extensions: [
          for (final e in theme.extensions.values)
            if (e is! CaptureColors) e,
          CaptureColors.dark,
        ],
      ),
      child: child,
    );
  }
}

/// Un mensaje y una billetera con ondas de pago, que terminan en un visto
/// bueno. Dibujados en la app: sin logos de nadie.
class CaptureArt extends StatelessWidget {
  const CaptureArt({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = CaptureColors.of(context);
    Widget line(double width) => Container(
      width: width,
      height: 8,
      margin: const EdgeInsets.only(top: 8),
      decoration: ShapeDecoration(
        color: colors.border,
        shape: const StadiumBorder(),
      ),
    );
    return StepArt(
      label:
          'Un mensaje del banco y una billetera con ondas de pago, con un '
          'visto bueno',
      width: 214,
      child: SizedBox(
        height: 216,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            const Positioned(right: 0, top: 0, child: Sparks(mirror: true)),
            // El mensaje.
            Positioned(
              left: 6,
              top: 6,
              child: Container(
                width: 164,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerLowest,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(22),
                    topRight: Radius.circular(22),
                    bottomRight: Radius.circular(22),
                    bottomLeft: Radius.circular(4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.sms_outlined,
                          size: 22,
                          color: colors.accent,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              r'$45.900',
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: colors.textStrong,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    line(124),
                    line(80),
                  ],
                ),
              ),
            ),
            // La billetera.
            Positioned(
              right: 10,
              bottom: 4,
              child: Badge3d(
                size: 106,
                circle: false,
                color: colors.surface,
                child: ContactlessWalletIcon(size: 68, color: colors.accent),
              ),
            ),
            Positioned(
              right: -2,
              bottom: -4,
              child: Badge3d(
                size: 46,
                color: FinanceColors.of(context).income,
                child: Icon(
                  Icons.check_rounded,
                  size: 32,
                  color: theme.colorScheme.surfaceContainerLowest,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// La novedad, para quien ya había pasado el recorrido inicial.
Future<void> showCaptureNews(BuildContext context) =>
    Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => const CaptureNewsPage(),
      ),
    );

class CaptureNewsPage extends ConsumerStatefulWidget {
  const CaptureNewsPage({super.key});

  @override
  ConsumerState<CaptureNewsPage> createState() => _CaptureNewsPageState();
}

class _CaptureNewsPageState extends ConsumerState<CaptureNewsPage> {
  final _page = ValueNotifier<double>(CaptureIntroStep.step.toDouble());
  final _hero = GlobalKey<OnboardingHeroState>();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _hero.currentState?.react(HeroMove.wave),
    );
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  Future<void> _activate() async {
    setState(() => _busy = true);
    await enableCapture(context, ref);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    // Ya la tenía encendida: no hay nada que activar.
    final ready = !_busy && ref.watch(captureReadyProvider);
    void close() => Navigator.of(context).pop();
    return OnboardingScene(
      page: _page,
      heroKey: _hero,
      avatar: AvatarConfig.parse(
        ref.watch(profileProvider.select((p) => p.value?.avatarKey)),
      ),
      footer: Padding(
        padding: const EdgeInsets.fromLTRB(24, 12, 24, 12),
        child: ready
            ? FilledButton(
                key: const Key('capture-intro-ok'),
                onPressed: close,
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                child: const Text('Entendido'),
              )
            : CaptureIntroActions(
                onActivate: _busy ? null : () => unawaited(_activate()),
                onLater: _busy ? null : close,
              ),
      ),
      child: const CaptureIntroStep(isNews: true),
    );
  }
}
