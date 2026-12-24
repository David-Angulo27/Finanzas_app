import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_lock.dart';
import '../../../app/avatar_moments.dart';
import '../../../app/di.dart';
import '../../../app/home_entrance.dart';
import '../../../app/router.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/capture_colors.dart';
import '../../../domain/profile/avatar_config.dart';
import '../../capture/capture_providers.dart';
import '../../profile/avatar/avatar_3d.dart';
import '../../profile/avatar/avatar_motion.dart';

/// El saludo del inicio. Con movimientos detectados por revisar, el avatar se
/// asoma por detrás de la tarjeta de abajo, saluda y lo dice en un globo que
/// lleva a la bandeja (D81). Sin nada por revisar, las primeras veces presenta
/// "Movimientos detectados" del mismo modo (D97). Nunca muestra importes.
class HomeGreeting extends ConsumerStatefulWidget {
  const HomeGreeting({super.key});

  @override
  ConsumerState<HomeGreeting> createState() => _HomeGreetingState();
}

class _HomeGreetingState extends ConsumerState<HomeGreeting>
    with TickerProviderStateMixin {
  /// Se abre el espacio, sube el avatar y, al final, saluda.
  late final _room = AnimationController(
    vsync: this,
    duration: AppMotion.duration,
  );
  late final _rise = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 450),
    reverseDuration: AppMotion.exit,
  );
  late final _wave = AnimationController(
    vsync: this,
    duration: AvatarMove.wave.duration,
  );

  static const _size = 92.0;

  /// Los que anuncia el globo; se conserva mientras el avatar se esconde.
  int _count = 0;

  /// El globo presenta la bandeja en vez de contar (D97). También se conserva
  /// mientras el avatar se esconde.
  bool _intro = false;

  @override
  void dispose() {
    _room.dispose();
    _rise.dispose();
    _wave.dispose();
    super.dispose();
  }

  /// Se ve el inicio: sin bloqueo, sin la presentación de marca encima y sin
  /// otra pestaña o pantalla delante.
  bool _visible() =>
      ref.read(appLockProvider).status == LockStatus.unlocked &&
      !ref.read(introShowingProvider) &&
      TickerMode.valuesOf(context).enabled;

  void _sync() {
    if (!mounted) return;
    final pending = {
      for (final i in ref.read(captureInboxProvider)) i.transaction.id,
    };
    final animate = _visible() && !MediaQuery.disableAnimationsOf(context);
    final session = ref.read(homeIntroSessionProvider);
    if (pending.isEmpty) {
      final prefs = ref.read(capturePreferencesProvider).value;
      if (!session.over &&
          prefs != null &&
          !prefs.knowsInbox &&
          (session.shown || prefs.showsHomeIntro)) {
        _introduce(session, animate: animate);
        return;
      }
      if (_room.value == 0 || _room.status == AnimationStatus.reverse) return;
      unawaited(_hide(animate: animate));
      return;
    }
    // Hay movimientos: el globo los cuenta, y eso ya presenta la bandeja. La
    // presentación termina por esta vez.
    session.over = true;
    if (_intro) setState(() => _intro = false);
    final announced = ref.read(announcedCapturesProvider);
    if (announced.containsAll(pending)) {
      // Ya saludó: solo está ahí. Si se estaba escondiendo (al deshacer),
      // vuelve a subir.
      if (_room.status == AnimationStatus.reverse ||
          _rise.status == AnimationStatus.reverse) {
        unawaited(_room.forward());
        unawaited(_rise.forward());
      } else if (!_room.isAnimating && !_rise.isAnimating) {
        _room.value = _rise.value = 1;
      }
      return;
    }
    if (!_visible()) {
      // El espacio queda listo: al abrir, la tarjeta del saldo no se mueve.
      _room.value = 1;
      return;
    }
    announced.addAll(pending);
    unawaited(_greet(animate: animate));
  }

  /// Presenta la bandeja (D97): solo con el inicio a la vista, y cuenta una
  /// vez por sesión.
  void _introduce(HomeIntroSession session, {required bool animate}) {
    if (!_visible()) return;
    if (!_intro) setState(() => _intro = true);
    if (session.shown) {
      if (!_room.isAnimating && !_rise.isAnimating && _rise.value == 0) {
        unawaited(_greet(animate: animate));
      }
      return;
    }
    session.shown = true;
    unawaited(ref.read(captureSettingsRepositoryProvider).countHomeIntro());
    unawaited(_greet(animate: animate));
  }

  /// La tocó o la cerró: no vuelve a salir.
  void _endIntro() {
    ref.read(homeIntroSessionProvider).over = true;
    unawaited(ref.read(captureSettingsRepositoryProvider).finishHomeIntro());
  }

  void _closeIntro() {
    _endIntro();
    unawaited(
      _hide(animate: _visible() && !MediaQuery.disableAnimationsOf(context)),
    );
  }

  Future<void> _greet({required bool animate}) async {
    if (!animate) {
      _room.value = _rise.value = 1;
      return;
    }
    await _room.forward();
    if (!mounted) return;
    await _rise.forward();
    if (!mounted) return;
    await _wave.forward(from: 0);
  }

  Future<void> _hide({required bool animate}) async {
    _wave.value = 0;
    if (!animate) {
      _room.value = _rise.value = 0;
      return;
    }
    await _rise.reverse();
    if (!mounted) return;
    await _room.reverse();
  }

  void _open() {
    if (_intro) _endIntro();
    context.go(Routes.detected);
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(captureInboxProvider);
    ref
      ..watch(appLockProvider.select((s) => s.status))
      ..watch(introShowingProvider)
      ..watch(
        capturePreferencesProvider.select(
          (p) => (p.value?.showsHomeIntro, p.value?.knowsInbox),
        ),
      );
    // En iPhone ninguna app lee los SMS: allí se pega el mensaje.
    final readsSms = ref.watch(captureBridgeProvider).isSupported;
    TickerMode.valuesOf(context);
    if (items.isNotEmpty) _count = items.length;
    WidgetsBinding.instance.addPostFrameCallback((_) => _sync());

    final theme = Theme.of(context);
    final name = ref.watch(profileProvider.select((p) => p.value?.displayName));
    final avatar = AvatarConfig.parse(
      ref.watch(profileProvider.select((p) => p.value?.avatarKey)),
    );
    final hello = Text(
      name == null ? 'Hola' : 'Hola, $name',
      style: theme.textTheme.titleMedium?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
    return AnimatedBuilder(
      animation: Listenable.merge([_room, _rise]),
      builder: (context, _) {
        final room = AppMotion.curve.transform(_room.value);
        final rise = Curves.easeOutBack.transform(_rise.value);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    hello,
                    if (room > 0)
                      ClipRect(
                        child: Align(
                          alignment: Alignment.topLeft,
                          heightFactor: room,
                          child: Opacity(
                            opacity: _rise.value,
                            child: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: _intro
                                  ? _Bubble(
                                      readsSms
                                          ? 'En Movimientos detectados verás '
                                                'los pagos que llegan por SMS '
                                                'de tu banco. Tú los revisas y '
                                                'confirmas.'
                                          : 'Pega el mensaje de tu banco en '
                                                'Movimientos detectados y lo '
                                                'dejo listo para que lo '
                                                'confirmes.',
                                      onTap: _open,
                                      onClose: _closeIntro,
                                    )
                                  : _Bubble(
                                      _count == 1
                                          ? 'Tienes 1 movimiento por revisar'
                                          : 'Tienes $_count movimientos por '
                                                'revisar',
                                      onTap: _open,
                                    ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            if (room > 0)
              // El globo ya dice lo mismo y lleva al mismo sitio.
              ExcludeSemantics(
                child: GestureDetector(
                  key: const Key('home-avatar-peek'),
                  behavior: HitTestBehavior.opaque,
                  onTap: _open,
                  child: Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: ClipRect(
                      clipper: const _BehindCard(),
                      child: SizedBox(
                        width: _size,
                        height: _size * room,
                        child: OverflowBox(
                          alignment: Alignment.bottomCenter,
                          maxHeight: _size,
                          child: Transform.translate(
                            offset: Offset(0, _size * (1 - rise)),
                            child: RepaintBoundary(
                              child: AnimatedBuilder(
                                animation: _wave,
                                builder: (context, _) => Avatar3d(
                                  config: avatar,
                                  pose: _waving(avatar, _wave.value),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Saluda mirando hacia el globo. Con el cabello largo, el cuerpo gira un
/// poco hacia el otro lado: así el brazo queda delante y el cabello no tapa
/// la mano (D108).
AvatarPose _waving(AvatarConfig avatar, double t) {
  final pose = AvatarMove.wave.at(t, look: -0.6);
  return switch (avatar.style) {
    AvatarStyle.femaleStraight || AvatarStyle.femaleCurly => pose.copyWith(
      yaw: pose.yaw + 0.5,
      headYaw: pose.headYaw - 0.3,
    ),
    AvatarStyle.maleStraight || AvatarStyle.maleCurly => pose,
  };
}

/// Corta solo por abajo, donde empieza la tarjeta: al saltar, la cabeza y la
/// mano pueden salirse por arriba.
class _BehindCard extends CustomClipper<Rect> {
  const _BehindCard();

  @override
  Rect getClip(Size size) =>
      Rect.fromLTRB(-16, -48, size.width + 16, size.height);

  @override
  bool shouldReclip(_BehindCard old) => false;
}

/// Globo de diálogo con la punta hacia el avatar, del color de la captura.
class _Bubble extends StatelessWidget {
  const _Bubble(this.text, {required this.onTap, this.onClose});

  final String text;
  final VoidCallback onTap;

  /// Con él, una "×" para cerrarlo (la presentación de D97).
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final colors = CaptureColors.of(context);
    return Material(
      color: colors.surface,
      clipBehavior: Clip.antiAlias,
      shape: _BubbleShape(BorderSide(color: colors.border, width: 1.5)),
      child: InkWell(
        key: const Key('home-detected-bubble'),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              14,
              6,
              12 + _BubbleShape.tail,
              6,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    widthFactor: 1,
                    heightFactor: 1,
                    child: Text(
                      text,
                      style: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(color: colors.textStrong),
                    ),
                  ),
                ),
                if (onClose case final close?)
                  IconButton(
                    key: const Key('home-intro-close'),
                    tooltip: 'Cerrar la presentación',
                    color: colors.textStrong,
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: close,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BubbleShape extends ShapeBorder {
  const _BubbleShape(this.side);

  final BorderSide side;

  /// Cuánto sale la punta.
  static const tail = 8.0;

  @override
  EdgeInsetsGeometry get dimensions => EdgeInsets.zero;

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final body = Rect.fromLTRB(
      rect.left,
      rect.top,
      rect.right - tail,
      rect.bottom,
    );
    final y = body.center.dy;
    return Path.combine(
      PathOperation.union,
      Path()..addRRect(
        RRect.fromRectAndRadius(body, const Radius.circular(AppRadii.field)),
      ),
      Path()
        ..moveTo(body.right - 2, y - 7)
        ..lineTo(rect.right, y)
        ..lineTo(body.right - 2, y + 7)
        ..close(),
    );
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect.deflate(side.width), textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) =>
      canvas.drawPath(
        getOuterPath(rect.deflate(side.width / 2)),
        side.toPaint()..strokeJoin = StrokeJoin.round,
      );

  @override
  ShapeBorder scale(double t) => _BubbleShape(side.scale(t));
}
