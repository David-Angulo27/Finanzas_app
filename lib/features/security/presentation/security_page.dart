import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_lock.dart';
import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/frozen_theme.dart';
import '../../../domain/security/security.dart';
import '../../../shared/widgets/dialogs.dart';
import 'pin_pad.dart';

/// Ajustes › Seguridad: PIN, huella, bloqueo al salir y ocultar contenido.
class SecurityPage extends ConsumerStatefulWidget {
  const SecurityPage({super.key});

  @override
  ConsumerState<SecurityPage> createState() => _SecurityPageState();
}

class _SecurityPageState extends ConsumerState<SecurityPage> {
  bool _hasBiometrics = false;

  @override
  void initState() {
    super.initState();
    unawaited(() async {
      final available = await ref.read(biometricAuthProvider).isAvailable();
      if (mounted) setState(() => _hasBiometrics = available);
    }());
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      await ref.read(appLockProvider.notifier).reload();
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _enablePin() => _run(() async {
    final pin = await createPin(context);
    if (pin == null || !mounted) return;
    await ref.read(securityRepositoryProvider).setPin(pin);
    if (_hasBiometrics && mounted) {
      final useBiometrics = await confirmAction(
        context,
        title: '¿Usar también huella o rostro?',
        message:
            'Podrás desbloquear la app con tu huella o tu rostro; el PIN '
            'sigue sirviendo siempre.',
        confirmLabel: 'Usar',
      );
      if (useBiometrics) await _confirmBiometrics();
    }
    if (mounted) _snack('Bloqueo con PIN activado.');
  });

  Future<void> _disablePin() => _run(() async {
    if (!await checkCurrentPin(context)) return;
    await ref.read(securityRepositoryProvider).removePin();
    if (mounted) _snack('Bloqueo desactivado.');
  });

  Future<void> _changePin() => _run(() async {
    if (!await checkCurrentPin(context) || !mounted) return;
    final pin = await createPin(context);
    if (pin == null) return;
    await ref.read(securityRepositoryProvider).setPin(pin);
    if (mounted) _snack('PIN cambiado.');
  });

  /// Activa la huella solo si la persona se identifica una vez.
  Future<void> _confirmBiometrics() async {
    final ok = await ref
        .read(externalActivityProvider)
        .run(
          () => ref
              .read(biometricAuthProvider)
              .authenticate('Confirma tu huella o tu rostro'),
        );
    if (ok) {
      await ref.read(securityRepositoryProvider).setBiometrics(enabled: true);
    }
  }

  void _snack(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appLockProvider.select((s) => s.settings));
    final repo = ref.read(securityRepositoryProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Seguridad')),
      body: ListView(
        children: [
          SwitchListTile(
            key: const Key('security-pin'),
            secondary: const Icon(Icons.pin_outlined),
            title: const Text('Bloquear con PIN'),
            subtitle: const Text(
              'Pide un PIN de 4 a 6 dígitos al abrir la app',
            ),
            value: settings.pinEnabled,
            onChanged: (v) => unawaited(v ? _enablePin() : _disablePin()),
          ),
          ListTile(
            leading: const Icon(Icons.password_outlined),
            title: const Text('Cambiar PIN'),
            enabled: settings.pinEnabled,
            onTap: () => unawaited(_changePin()),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.fingerprint),
            title: const Text('Desbloquear con huella o rostro'),
            subtitle: Text(
              _hasBiometrics
                  ? 'Además del PIN'
                  : 'No hay huella ni rostro configurados en el teléfono',
            ),
            value: settings.biometricsEnabled,
            onChanged: settings.pinEnabled && _hasBiometrics
                ? (v) => unawaited(
                    _run(
                      () => v
                          ? _confirmBiometrics()
                          : repo.setBiometrics(enabled: false),
                    ),
                  )
                : null,
          ),
          ListTile(
            leading: const Icon(Icons.timer_outlined),
            title: const Text('Pedir el PIN al volver'),
            enabled: settings.pinEnabled,
            trailing: DropdownButton<AutoLock>(
              borderRadius: BorderRadius.circular(AppRadii.field),
              value: settings.autoLock,
              underline: const SizedBox.shrink(),
              items: [
                for (final a in AutoLock.values)
                  DropdownMenuItem(value: a, child: Text(a.label)),
              ],
              onChanged: settings.pinEnabled
                  ? (a) {
                      if (a != null) unawaited(_run(() => repo.setAutoLock(a)));
                    }
                  : null,
            ),
          ),
          SwitchListTile(
            key: const Key('security-hide'),
            secondary: const Icon(Icons.visibility_off_outlined),
            title: const Text('Ocultar en apps recientes'),
            subtitle: const Text(
              'La vista previa de la app sale en blanco y no se pueden tomar '
              'capturas de pantalla.',
            ),
            isThreeLine: true,
            value: settings.hideContent,
            onChanged: (v) =>
                unawaited(_run(() => repo.setHideContent(enabled: v))),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'El PIN y estos ajustes se guardan solo en este teléfono, '
              'cifrados por Android, y no viajan en las copias de seguridad. '
              'El PIN no se puede recuperar: si lo olvidas y no usas huella, '
              'tendrás que borrar los datos de la app y restaurar una copia.\n\n'
              'La app nunca guarda números completos de tarjetas ni claves '
              'bancarias, y no se conecta con tus bancos.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// Pide un PIN nuevo dos veces. Devuelve el PIN o `null` si se cancela.
Future<String?> createPin(BuildContext context) => Navigator.of(context).push(
  FrozenRoute<String>(
    builder: (_) => const _AboveIsland(child: _CreatePinPage()),
  ),
);

/// Pide el PIN actual. `true` si es correcto (cuenta como intento: los
/// fallos se suman a los del desbloqueo).
Future<bool> checkCurrentPin(BuildContext context) async =>
    await Navigator.of(context).push(
      FrozenRoute<bool>(
        builder: (_) => const _AboveIsland(child: _CheckPinPage()),
      ),
    ) ??
    false;

/// Los teclados de PIN conservan su lugar de siempre: encima de la barra de
/// navegación, no por debajo de la isla.
class _AboveIsland extends StatelessWidget {
  const _AboveIsland({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final system = MediaQueryData.fromView(View.of(context)).viewPadding.bottom;
    // Fuera de las pestañas (recorrido inicial) no hay isla.
    if (MediaQuery.paddingOf(context).bottom <= system) return child;
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(top: false, child: child),
    );
  }
}

class _CreatePinPage extends StatefulWidget {
  const _CreatePinPage();

  @override
  State<_CreatePinPage> createState() => _CreatePinPageState();
}

class _CreatePinPageState extends State<_CreatePinPage> {
  String? _first;
  String? _error;

  Future<void> _submit(String pin) async {
    final first = _first;
    if (first == null) {
      final error = PinRules.validate(pin);
      setState(() {
        _error = error;
        if (error == null) _first = pin;
      });
      return;
    }
    if (pin == first) {
      Navigator.of(context).pop(pin);
      return;
    }
    setState(() {
      _first = null;
      _error = 'Los PIN no coinciden. Empieza de nuevo.';
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final confirming = _first != null;
    return Scaffold(
      appBar: AppBar(title: const Text('PIN')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Text(
                confirming ? 'Repite el PIN' : 'Crea un PIN de 4 a 6 dígitos',
                key: const Key('pin-title'),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 4),
              Text(
                confirming ? ' ' : 'Evita números repetidos o consecutivos.',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 24),
              PinPad(
                key: ValueKey(confirming),
                length: _first?.length,
                onSubmit: _submit,
              ),
              const SizedBox(height: 16),
              Text(
                _error ?? '',
                key: const Key('pin-error'),
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CheckPinPage extends ConsumerStatefulWidget {
  const _CheckPinPage();

  @override
  ConsumerState<_CheckPinPage> createState() => _CheckPinPageState();
}

class _CheckPinPageState extends ConsumerState<_CheckPinPage> {
  String? _error;

  Future<void> _submit(String pin) async {
    final result = await ref.read(appLockProvider.notifier).submitPin(pin);
    if (!mounted) return;
    switch (result) {
      case PinAccepted():
        Navigator.of(context).pop(true);
      case PinRejected():
        setState(() => _error = 'PIN incorrecto.');
      case PinMustWait(:final remaining):
        setState(
          () => _error =
              'Demasiados intentos. Espera ${remaining.inSeconds + 1} s.',
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final length = ref.watch(
      appLockProvider.select((s) => s.settings.pinLength),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('PIN actual')),
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            children: [
              Text('Ingresa tu PIN actual', style: theme.textTheme.titleMedium),
              const SizedBox(height: 24),
              PinPad(length: length, onSubmit: _submit),
              const SizedBox(height: 16),
              Text(
                _error ?? '',
                key: const Key('pin-error'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
