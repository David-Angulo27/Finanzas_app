import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'lock_pad.dart';

/// Distribución común de las pantallas de PIN (D65): arriba [header], luego
/// los círculos, el mensaje y el teclado, y abajo [footer]. Las teclas se
/// achican en pantallas bajas o angostas; si aun así no cabe (letra muy
/// grande, apaisado), se puede deslizar.
class PinEntry extends StatelessWidget {
  const PinEntry({
    required this.header,
    required this.onSubmit,
    this.length,
    this.enabled = true,
    this.message,
    this.messageKey,
    this.biometrics,
    this.footer,
    super.key,
  });

  final Widget header;

  /// Ver [LockPad].
  final Future<bool> Function(String pin) onSubmit;
  final int? length;
  final bool enabled;

  /// Error o espera.
  final String? message;
  final Key? messageKey;
  final Widget? biometrics;
  final Widget? footer;

  /// 78 como en iPhone, o menos si no caben.
  static double _keySize(Size space) {
    // Teclas a lo ancho: 3 y dos espacios de 0,3; a lo alto: 4 y tres de 0,2.
    final byWidth = (space.width - 48) / 3.6;
    // 280: lo demás (moneda, textos, círculos, mensaje y botón de abajo).
    final byHeight = (space.height - 280) / 4.6;
    return math.max(52, math.min(78, math.min(byWidth, byHeight)));
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => SingleChildScrollView(
      // El resplandor del bloqueo llega hasta detrás de la barra de estado.
      clipBehavior: Clip.none,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: constraints.maxWidth,
          minHeight: constraints.maxHeight,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            Padding(padding: const EdgeInsets.only(bottom: 18), child: header),
            LockPad(
              length: length,
              keySize: _keySize(constraints.biggest),
              enabled: enabled,
              onSubmit: onSubmit,
              message: _Message(message, textKey: messageKey),
              biometrics: biometrics,
            ),
            ?footer,
          ],
        ),
      ),
    ),
  );
}

/// Guarda su lugar para que el teclado no salte al aparecer.
class _Message extends StatelessWidget {
  const _Message(this.message, {this.textKey});

  final String? message;
  final Key? textKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 56),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 8),
        child: Center(
          heightFactor: 1,
          child: Text(
            message ?? '',
            key: textKey,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.error,
            ),
          ),
        ),
      ),
    );
  }
}
