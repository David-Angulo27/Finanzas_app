import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../data/io/capture_bridge.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../capture_providers.dart';
import '../phone_brand.dart';

/// Muestra la guía al encender la captura, si este teléfono puede detenerla.
/// Es una ayuda: si algo falla, la captura ya quedó encendida.
Future<void> offerKeepAlive(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  try {
    final bridge = container.read(captureBridgeProvider);
    if (!bridge.isSupported) return;
    final care = await bridge.phoneCare();
    final starts =
        PhoneBrand.of(care?.maker ?? '').autoStart.isEmpty ||
        await bridge.canAutoStart() == true;
    if ((care?.batteryFree ?? false) && starts) return;
    if (context.mounted) await showKeepAlive(context);
  } on Object catch (e) {
    debugPrint('No se pudo mostrar la guía: ${e.runtimeType}');
  }
}

/// Guía para que el teléfono no detenga la captura con la app cerrada.
Future<void> showKeepAlive(BuildContext context) {
  // Lo pudo cambiar desde la última vez.
  ProviderScope.containerOf(
    context,
    listen: false,
  ).invalidate(phoneCareProvider);
  return Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => const KeepAlivePage(),
    ),
  );
}

class KeepAlivePage extends ConsumerStatefulWidget {
  const KeepAlivePage({super.key});

  @override
  ConsumerState<KeepAlivePage> createState() => _KeepAlivePageState();
}

class _KeepAlivePageState extends ConsumerState<KeepAlivePage> {
  /// El teléfono no tiene la pantalla de batería: quedan los pasos.
  bool _noBatteryScreen = false;

  Future<void> _open(Future<void> Function(CaptureBridge bridge) action) async {
    final bridge = ref.read(captureBridgeProvider);
    try {
      await ref.read(externalActivityProvider).run(() => action(bridge));
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
    if (mounted) ref.invalidate(capturePermissionProvider);
  }

  Future<void> _openBattery() => _open((bridge) async {
    final opened = await bridge.openBattery();
    if (mounted && !opened) setState(() => _noBatteryScreen = true);
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final care = ref.watch(phoneCareProvider).value;
    final brand = PhoneBrand.of(care?.maker ?? '');
    final autoStart = ref.watch(captureAutoStartProvider).value;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Que no se detenga')),
      body: SafeArea(
        // La lista pasa por detrás de la barra.
        top: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: PageListView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                children: [
                  Text(
                    'Para ahorrar batería, tu teléfono puede cerrar Hoymoni y '
                    'dejar pasar un movimiento. Con estos ajustes lo evitas. '
                    'Son opcionales.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  _Steps(
                    key: const Key('keep-alive-battery'),
                    title: 'Quitar la optimización de batería',
                    done: care?.batteryFree ?? false,
                    doneText:
                        'Listo: Hoymoni no tiene restricciones de batería',
                    // Con su pantalla a la mano no hace falta buscarla.
                    steps: _noBatteryScreen
                        ? brand.battery
                        : const [
                            'Toca "Abrir ajustes de batería", muestra todas las '
                                'aplicaciones y entra a Hoymoni.',
                            // Cambia con la versión de Android.
                            'Toca el texto "Permitir uso en segundo plano" y '
                                'elige "Sin restricciones". En otros teléfonos '
                                'dice "No optimizar".',
                          ],
                    note: _noBatteryScreen
                        ? 'Tu teléfono no tiene esa pantalla. Hazlo así:'
                        : null,
                    otherSteps: _noBatteryScreen ? const [] : brand.battery,
                    action: _noBatteryScreen
                        ? null
                        : 'Abrir ajustes de batería',
                    onAction: () => unawaited(_openBattery()),
                  ),
                  if (brand.autoStart.isNotEmpty)
                    _Steps(
                      key: const Key('keep-alive-auto-start'),
                      title: 'Permitir que arranque sola',
                      done: autoStart ?? false,
                      doneText: 'Listo: tu teléfono la deja arrancar sola',
                      steps: brand.autoStart,
                      action: brand.autoStartAction,
                      onAction: () =>
                          unawaited(_open((bridge) => bridge.openAutoStart())),
                    ),
                  const SizedBox(height: 20),
                  Text(
                    '${brand == PhoneBrand.other ? 'Pasos generales' : 'Pasos para ${brand.label}'}. '
                    'Los nombres pueden cambiar según la versión. Vuelve a esta '
                    'guía cuando quieras en Ajustes › Gastos por SMS y Google '
                    'Wallet.',
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
              child: FilledButton(
                key: const Key('keep-alive-done'),
                onPressed: () => Navigator.of(context).pop(),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(52),
                ),
                child: const Text('Entendido'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Un ajuste: sus pasos y el botón que abre la pantalla, o que ya está listo.
class _Steps extends StatelessWidget {
  const _Steps({
    required this.title,
    required this.done,
    required this.doneText,
    required this.steps,
    required this.onAction,
    this.action,
    this.note,
    this.otherSteps = const [],
    super.key,
  });

  final String title;
  final bool done;
  final String doneText;
  final List<String> steps;
  final String? note;

  /// El otro camino, por los ajustes de esta marca.
  final List<String> otherSteps;

  /// Nulo: no hay una pantalla que abrir.
  final String? action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ready = FinanceColors.of(context).income;
    List<Widget> numbered(List<String> steps) => [
      for (final (i, step) in steps.indexed)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text('${i + 1}. $step', style: theme.textTheme.bodyMedium),
        ),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.titleMedium),
          ),
          if (done)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Icon(Icons.check_circle_outline, color: ready, size: 20),
                  const SizedBox(width: 8),
                  Expanded(child: Text(doneText)),
                ],
              ),
            )
          else ...[
            if (note case final note?)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(note, style: theme.textTheme.bodyMedium),
              ),
            ...numbered(steps),
            if (action case final action?)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: OutlinedButton(onPressed: onAction, child: Text(action)),
              ),
            if (otherSteps.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                'O desde los ajustes del teléfono:',
                style: theme.textTheme.titleSmall,
              ),
              ...numbered(otherSteps),
            ],
          ],
        ],
      ),
    );
  }
}
