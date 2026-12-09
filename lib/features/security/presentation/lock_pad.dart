import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/palette.dart';

/// Círculos y teclado de la pantalla de bloqueo (D64), estilo iPhone. El de
/// Ajustes para crear o cambiar el PIN sigue siendo `PinPad`.
///
/// Igual que `PinPad` con longitud fija: teclado propio (el del sistema
/// podría guardar lo escrito) y el PIN se envía solo al completar [length]
/// dígitos.
class LockPad extends StatefulWidget {
  const LockPad({
    required this.length,
    required this.onSubmit,
    required this.keySize,
    this.enabled = true,
    this.message,
    this.biometrics,
    super.key,
  });

  final int length;

  /// Recibe el PIN escrito; devuelve si era el correcto.
  final Future<bool> Function(String pin) onSubmit;

  /// Diámetro de las teclas.
  final double keySize;
  final bool enabled;

  /// Va entre los círculos y el teclado.
  final Widget? message;

  /// Botón a la izquierda del 0 (huella o rostro).
  final Widget? biometrics;

  /// Separación entre teclas, según su tamaño.
  static double gapFor(double keySize) => keySize * 0.2;

  static const dotSize = 14.0;

  @override
  State<LockPad> createState() => _LockPadState();
}

class _LockPadState extends State<LockPad> with SingleTickerProviderStateMixin {
  late final _shake = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
  );

  String _pin = '';
  bool _busy = false;

  bool get _enabled => widget.enabled && !_busy;

  @override
  void dispose() {
    _shake.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    setState(() => _busy = true);
    var accepted = false;
    try {
      accepted = await widget.onSubmit(_pin);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pin = '';
        });
      }
    }
    if (!mounted || accepted) return;
    unawaited(HapticFeedback.heavyImpact());
    if (!MediaQuery.disableAnimationsOf(context)) _shake.forward(from: 0);
  }

  void _type(String digit) {
    if (!_enabled || _pin.length >= widget.length) return;
    // Escribir corta la sacudida: los círculos vuelven a contar desde cero.
    _shake.value = 0;
    unawaited(HapticFeedback.lightImpact());
    setState(() => _pin += digit);
    if (_pin.length == widget.length) unawaited(_submit());
  }

  void _delete() {
    if (!_enabled || _pin.isEmpty) return;
    unawaited(HapticFeedback.lightImpact());
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final size = widget.keySize;
    final gap = LockPad.gapFor(size);

    Widget key(String digit, [String? letters]) => _DigitKey(
      key: Key('pin-key-$digit'),
      digit: digit,
      letters: letters,
      size: size,
      dimmed: !widget.enabled,
      onTap: _enabled ? () => _type(digit) : null,
    );
    Widget row(Widget left, Widget middle, Widget right) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        left,
        SizedBox(width: gap * 1.5),
        middle,
        SizedBox(width: gap * 1.5),
        right,
      ],
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: '${_pin.length} de ${widget.length} dígitos',
          liveRegion: true,
          child: AnimatedBuilder(
            animation: _shake,
            builder: (context, _) {
              final t = _shake.value;
              // Mientras se sacuden siguen llenos; después se vacían.
              final filled = _shake.isAnimating ? widget.length : _pin.length;
              return Transform.translate(
                offset: Offset(math.sin(t * math.pi * 6) * 14 * (1 - t), 0),
                child: _Dots(length: widget.length, filled: filled),
              );
            },
          ),
        ),
        ?widget.message,
        row(key('1', ''), key('2', 'ABC'), key('3', 'DEF')),
        SizedBox(height: gap),
        row(key('4', 'GHI'), key('5', 'JKL'), key('6', 'MNO')),
        SizedBox(height: gap),
        row(key('7', 'PQRS'), key('8', 'TUV'), key('9', 'WXYZ')),
        SizedBox(height: gap),
        row(
          SizedBox.square(
            dimension: size,
            child: Center(child: widget.biometrics),
          ),
          key('0'),
          _DeleteKey(
            key: const Key('pin-delete'),
            size: size,
            onTap: _enabled && _pin.isNotEmpty ? _delete : null,
          ),
        ),
      ],
    );
  }
}

/// Un círculo por dígito: vacíos con borde gris, llenos al escribir.
class _Dots extends StatelessWidget {
  const _Dots({required this.length, required this.filled});

  final int length;
  final int filled;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: i < filled ? 1 : 0),
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 140),
            curve: Curves.easeOut,
            builder: (context, t, _) => Transform.scale(
              // Crece un poco al llenarse y vuelve a su tamaño.
              scale: 1 + 0.25 * math.sin(math.pi * t),
              child: Container(
                width: LockPad.dotSize,
                height: LockPad.dotSize,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: AppPalette.white.withValues(alpha: 0.92 * t),
                  border: Border.all(
                    color: AppPalette.white.withValues(alpha: 0.5 + 0.42 * t),
                    width: 1.4,
                  ),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _DigitKey extends StatelessWidget {
  const _DigitKey({
    required this.digit,
    required this.letters,
    required this.size,
    required this.dimmed,
    required this.onTap,
    super.key,
  });

  final String digit;

  /// Letras debajo del número. Vacío: solo se guarda su lugar (el 1);
  /// `null`: el número va centrado (el 0).
  final String? letters;
  final double size;

  /// Apagada: hay que esperar por intentos fallidos. Mientras solo se
  /// comprueba el PIN no se apaga, para que el teclado no parpadee.
  final bool dimmed;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => _PressableCircle(
    size: size,
    label: digit,
    dimmed: dimmed,
    onTap: onTap,
    // Con letra grande del sistema se reduce para caber en el círculo.
    child: Padding(
      padding: const EdgeInsets.all(6),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              digit,
              style: TextStyle(
                color: AppPalette.white,
                fontSize: size * 0.42,
                height: 1.1,
              ),
            ),
            if (letters case final letters?)
              Text(
                letters,
                style: TextStyle(
                  color: AppPalette.white,
                  fontSize: size * 0.13,
                  height: 1.1,
                  letterSpacing: 2,
                  fontWeight: FontWeight.w700,
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

/// Círculo gris translúcido que se ilumina mientras se presiona.
class _PressableCircle extends StatefulWidget {
  const _PressableCircle({
    required this.size,
    required this.label,
    required this.dimmed,
    required this.onTap,
    required this.child,
  });

  final double size;
  final String label;
  final bool dimmed;
  final VoidCallback? onTap;
  final Widget child;

  @override
  State<_PressableCircle> createState() => _PressableCircleState();
}

class _PressableCircleState extends State<_PressableCircle> {
  bool _pressed = false;

  void _set(bool pressed) => setState(() => _pressed = pressed);

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.label,
      onTap: widget.onTap,
      excludeSemantics: true,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: enabled ? (_) => _set(true) : null,
        onTapUp: (_) => _set(false),
        onTapCancel: () => _set(false),
        onTap: widget.onTap,
        child: AnimatedContainer(
          // Se enciende al instante y se apaga despacio, como en iPhone.
          duration: Duration(milliseconds: _pressed ? 40 : 260),
          width: widget.size,
          height: widget.size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppPalette.white.withValues(alpha: _pressed ? 0.42 : 0.15),
          ),
          child: AnimatedOpacity(
            duration: const Duration(milliseconds: 120),
            opacity: widget.dimmed ? 0.4 : 1,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _DeleteKey extends StatelessWidget {
  const _DeleteKey({required this.size, required this.onTap, super.key});

  final double size;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: TextButton(
      style: TextButton.styleFrom(
        shape: const CircleBorder(),
        padding: EdgeInsets.zero,
        foregroundColor: AppPalette.white,
        disabledForegroundColor: AppPalette.white.withValues(alpha: 0.4),
      ),
      onPressed: onTap,
      child: const FittedBox(
        fit: BoxFit.scaleDown,
        child: Text('Borrar', style: TextStyle(fontSize: 16)),
      ),
    ),
  );
}
