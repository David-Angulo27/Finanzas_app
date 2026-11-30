import 'package:material_ui/material_ui.dart';

import '../../../domain/security/security.dart';

/// Entrada de PIN: puntos y teclado numérico propio (no abre el teclado del
/// sistema, que podría guardar lo escrito).
///
/// Con [length] el PIN se envía solo al completar esos dígitos (desbloqueo);
/// sin él admite de [PinRules.minLength] a [PinRules.maxLength] y se envía
/// con "Continuar" (crear un PIN).
class PinPad extends StatefulWidget {
  const PinPad({
    required this.onSubmit,
    this.length,
    this.enabled = true,
    this.extraAction,
    super.key,
  });

  final int? length;

  /// Recibe el PIN escrito. Al terminar, la entrada se limpia.
  final Future<void> Function(String pin) onSubmit;
  final bool enabled;

  /// Botón opcional a la izquierda del 0 (por ejemplo, huella).
  final Widget? extraAction;

  @override
  State<PinPad> createState() => _PinPadState();
}

class _PinPadState extends State<PinPad> {
  String _pin = '';
  bool _busy = false;

  int get _max => widget.length ?? PinRules.maxLength;
  bool get _enabled => widget.enabled && !_busy;

  Future<void> _submit() async {
    setState(() => _busy = true);
    try {
      await widget.onSubmit(_pin);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _pin = '';
        });
      }
    }
  }

  void _type(String digit) {
    if (!_enabled || _pin.length >= _max) return;
    setState(() => _pin += digit);
    if (widget.length != null && _pin.length == widget.length) {
      _submit();
    }
  }

  void _delete() {
    if (!_enabled || _pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dots =
        widget.length ??
        (_pin.length < PinRules.minLength ? PinRules.minLength : _pin.length);
    final canContinue =
        widget.length == null && _pin.length >= PinRules.minLength && _enabled;

    Widget key(String digit) => _PadButton(
      key: Key('pin-key-$digit'),
      onPressed: _enabled ? () => _type(digit) : null,
      semanticsLabel: digit,
      child: Text(digit, style: Theme.of(context).textTheme.headlineSmall),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: '${_pin.length} de ${widget.length ?? 'hasta $_max'} dígitos',
          liveRegion: true,
          child: SizedBox(
            height: 24,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var i = 0; i < dots; i++)
                  Container(
                    width: 14,
                    height: 14,
                    margin: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: i < _pin.length ? scheme.primary : null,
                      border: Border.all(color: scheme.primary, width: 2),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 24),
        for (final row in const [
          ['1', '2', '3'],
          ['4', '5', '6'],
          ['7', '8', '9'],
        ])
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [for (final d in row) key(d)],
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox.square(
              dimension: _PadButton.size + 16,
              child: Center(child: widget.extraAction),
            ),
            key('0'),
            _PadButton(
              key: const Key('pin-delete'),
              onPressed: _enabled && _pin.isNotEmpty ? _delete : null,
              semanticsLabel: 'Borrar',
              child: const Icon(Icons.backspace_outlined),
            ),
          ],
        ),
        if (widget.length == null) ...[
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('pin-continue'),
            onPressed: canContinue ? _submit : null,
            child: const Text('Continuar'),
          ),
        ],
      ],
    );
  }
}

class _PadButton extends StatelessWidget {
  const _PadButton({
    required this.onPressed,
    required this.semanticsLabel,
    required this.child,
    super.key,
  });

  static const size = 72.0;

  final VoidCallback? onPressed;
  final String semanticsLabel;
  final Widget child;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(8),
    child: Semantics(
      button: true,
      label: semanticsLabel,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: size,
        child: TextButton(
          style: TextButton.styleFrom(shape: const CircleBorder()),
          onPressed: onPressed,
          child: child,
        ),
      ),
    ),
  );
}
