import 'dart:ui' show ImageFilter, lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_typography.dart';

/// Barra superior de vidrio (D80): arriba del todo es transparente; al
/// desplazarse, el contenido pasa por detrás, difuminado. Va en un `Scaffold`
/// con `extendBodyBehindAppBar: true` y una `PageListView` como contenido.
class GlassAppBar extends StatefulWidget implements PreferredSizeWidget {
  const GlassAppBar({
    this.title,
    this.actions,
    this.titleSpacing,
    this.large = false,
    this.header,
    this.scrollDepth = 0,
    super.key,
  });

  final Widget? title;
  final List<Widget>? actions;
  final double? titleSpacing;

  /// Título grande: las cinco pestañas.
  final bool large;

  /// Lo que queda fijo bajo el título (buscador, filtros), sobre el mismo
  /// vidrio. Ocupa el alto que necesite.
  final Widget? header;

  /// A qué profundidad está la lista que se desplaza (1 si va dentro de otra
  /// zona desplazable, como la tabla de Datos).
  final int scrollDepth;

  /// Con [header], el alto real lo decide su contenido: esto es solo el tope.
  static const _maxHeight = 640.0;

  @override
  Size get preferredSize =>
      Size.fromHeight(header == null ? kToolbarHeight : _maxHeight);

  @override
  State<GlassAppBar> createState() => _GlassAppBarState();
}

class _GlassAppBarState extends State<GlassAppBar> {
  ScrollNotificationObserverState? _observer;
  bool _scrolled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _observer?.removeListener(_onScroll);
    _observer = ScrollNotificationObserver.maybeOf(context)
      ?..addListener(_onScroll);
  }

  @override
  void dispose() {
    _observer?.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll(ScrollNotification notification) {
    if (notification is! ScrollUpdateNotification ||
        notification.depth != widget.scrollDepth ||
        notification.metrics.axis != Axis.vertical) {
      return;
    }
    final scrolled = notification.metrics.extentBefore > 0.5;
    if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final top = MediaQuery.paddingOf(context).top;
    final bar = SizedBox(
      height: kToolbarHeight + top,
      child: AppBar(
        title: switch (widget.title) {
          Text(:final data?) => _FittedTitle(data),
          final other => other,
        },
        actions: widget.actions,
        titleSpacing: widget.titleSpacing,
        // Transparente, pero con el tono del fondo: de él sale el color de
        // los íconos de la barra de estado.
        backgroundColor: theme.colorScheme.surface.withValues(alpha: 0),
        notificationPredicate: (_) => false,
        titleTextStyle: theme.appBarTheme.titleTextStyle?.copyWith(
          fontSize: widget.large
              ? AppTypography.largeTitle
              : AppTypography.pageTitle,
        ),
      ),
    );
    // Lo que pasa por detrás no se toca a través del vidrio.
    return Listener(
      behavior: HitTestBehavior.opaque,
      child: Stack(
        children: [
          Positioned.fill(child: Glass(visible: _scrolled)),
          if (widget.header case final header?)
            Material(
              type: MaterialType.transparency,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [bar, header],
              ),
            )
          else
            bar,
        ],
      ),
    );
  }
}

/// Un título que no cabe se achica un poco antes de cortarse.
class _FittedTitle extends StatelessWidget {
  const _FittedTitle(this.text);

  final String text;

  static const _smallest = 0.78;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final style = DefaultTextStyle.of(context).style;
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final fit = (constraints.maxWidth - 1) / painter.width;
      painter.dispose();
      return Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: fit >= 1
            ? null
            : TextStyle(
                fontSize: style.fontSize! * fit.clamp(_smallest, 1.0),
                letterSpacing:
                    (style.letterSpacing ?? 0) * fit.clamp(_smallest, 1.0),
              ),
      );
    },
  );
}

/// Fondo de vidrio que aparece y se va poco a poco, con una línea muy fina
/// abajo. Sin nada detrás no difumina (no cuesta nada).
class Glass extends StatelessWidget {
  const Glass({required this.visible, this.color, super.key});

  final bool visible;

  /// Tono del vidrio; por defecto, el del fondo de la pantalla.
  final Color? color;

  static const _blur = 18.0;
  static const _alpha = 0.84;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: visible ? 1 : 0),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : const Duration(milliseconds: 240),
      curve: Curves.easeOut,
      builder: (context, t, _) {
        if (t == 0) return const SizedBox.expand();
        final blur = lerpDouble(0, _blur, t)!;
        return ClipRect(
          // Comparte lo de detrás con la isla si hay un BackdropGroup encima;
          // sin él, funciona igual que un BackdropFilter normal.
          child: BackdropFilter.grouped(
            filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: (color ?? scheme.surface).withValues(alpha: _alpha * t),
                border: Border(
                  bottom: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.7 * t),
                    width: 0.5,
                  ),
                ),
              ),
              child: const SizedBox.expand(),
            ),
          ),
        );
      },
    );
  }
}
