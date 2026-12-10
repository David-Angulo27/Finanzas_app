import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/capture_colors.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../domain/capture/capture_settings.dart';
import '../../../domain/capture/device_ai.dart';
import '../../../domain/capture/recurring_matcher.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/page_insets.dart';
import '../capture_ai.dart';
import '../capture_providers.dart';
import 'capture_debug_page.dart';
import 'capture_digits_page.dart';
import 'capture_widgets.dart';
import 'capture_words_page.dart';
import 'merchant_rules_page.dart';

/// Aviso obligatorio (D66): su nombre solo aparece como texto.
const googleWalletNotice =
    'Google Wallet es una marca de Google LLC. Esta app no está afiliada a '
    'Google.';

/// Enciende la captura. Si falta el permiso, primero explica para qué es.
Future<void> enableCapture(BuildContext context, WidgetRef ref) async {
  final profiles = ref.read(profileRepositoryProvider);
  final scheduler = ref.read(notificationSchedulerProvider);
  try {
    await ref.read(captureSettingsRepositoryProvider).setEnabled(enabled: true);
    final allowed = await ref.read(captureBridgeProvider).isAllowed();
    if (!allowed && context.mounted) await showCapturePermission(context);
    // Para avisar de cada movimiento.
    final profile = await profiles.get();
    if (profile.notificationsEnabled) await scheduler.requestPermission();
  } on Object catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
}

/// Configuración → Captura automática.
class AutoCapturePage extends ConsumerStatefulWidget {
  const AutoCapturePage({super.key});

  @override
  ConsumerState<AutoCapturePage> createState() => _AutoCapturePageState();
}

class _AutoCapturePageState extends ConsumerState<AutoCapturePage> {
  CaptureSettingsRepository get _repo =>
      ref.read(captureSettingsRepositoryProvider);

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _addApp(Set<String> current) async {
    final app = await showSoftDialog<String>(
      context: context,
      builder: (_) => const _AddAppDialog(),
    );
    if (app == null) return;
    await _run(() => _repo.setSmsApps({...current, app}));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = CaptureColors.of(context);
    final prefs = ref.watch(capturePreferencesProvider).value;
    final supported = ref.watch(captureBridgeProvider).isSupported;
    final allowed = ref.watch(capturePermissionProvider).value;
    if (prefs == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final on = prefs.isEnabled;
    return Scaffold(
      appBar: AppBar(title: const Text('Captura automática')),
      body: ListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 32)),
        children: [
          CaptureContainer(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      ContactlessWalletIcon(size: 32, color: colors.accent),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Tus pagos llegan solos a tu bandeja',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: colors.textStrong,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    supported
                        ? 'La app lee los avisos de tu banco y de Google '
                              'Wallet, y deja cada movimiento en "Movimientos '
                              'detectados". Nada se registra sin que lo '
                              'confirmes.'
                        : 'En este teléfono ninguna app puede leer los '
                              'mensajes ni las notificaciones de otras. Usa '
                              '"Pegar mensaje" en Movimientos detectados.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.textSoft,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (supported) ...[
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('capture-enabled'),
              title: const Text('Detectar movimientos'),
              value: on,
              onChanged: (v) => unawaited(
                v
                    ? enableCapture(context, ref)
                    : _run(() => _repo.setEnabled(enabled: false)),
              ),
            ),
            if (on && allowed == false)
              const _MissingPermission()
            else if (ref.watch(captureBlockProvider).value case final block?)
              _Blocked(block),
            const Divider(),
            SwitchListTile(
              secondary: const ContactlessWalletIcon(),
              title: const Text('Google Wallet'),
              subtitle: const Text('Los pagos que haces con el teléfono'),
              value: prefs.walletEnabled,
              onChanged: on
                  ? (v) => unawaited(
                      _run(() => _repo.setWalletEnabled(enabled: v)),
                    )
                  : null,
            ),
            SwitchListTile(
              secondary: const Icon(Icons.sms_outlined),
              title: const Text('SMS'),
              subtitle: const Text('Los mensajes de tu banco'),
              value: prefs.smsEnabled,
              onChanged: on
                  ? (v) =>
                        unawaited(_run(() => _repo.setSmsEnabled(enabled: v)))
                  : null,
            ),
            if (ref.watch(canReadSmsProvider).value ?? false)
              SwitchListTile(
                secondary: const Icon(Icons.mark_email_read_outlined),
                title: const Text('Leer los SMS directamente'),
                subtitle: const Text('Sin pasar por las notificaciones'),
                value: prefs.directSms,
                onChanged: on && prefs.smsEnabled
                    ? (v) => unawaited(
                        _run(() async {
                          await _repo.setDirectSms(enabled: v);
                          if (v) await ref.read(captureBridgeProvider).askSms();
                        }),
                      )
                    : null,
              ),
            if (on && prefs.smsEnabled) ...[
              const Divider(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: Text(
                  'Apps de mensajes que se escuchan',
                  style: theme.textTheme.titleSmall,
                ),
              ),
              for (final app in {
                ...ListenedApps.smsNames.keys,
                ...prefs.smsApps,
              })
                CheckboxListTile(
                  title: Text(ListenedApps.smsNames[app] ?? app),
                  value: prefs.smsApps.contains(app),
                  onChanged: (v) => unawaited(
                    _run(
                      () => _repo.setSmsApps({
                        for (final a in prefs.smsApps)
                          if (a != app) a,
                        if (v ?? false) app,
                      }),
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => unawaited(_addApp(prefs.smsApps)),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Agregar otra app'),
                  ),
                ),
              ),
            ],
            const Divider(),
            ListTile(
              leading: const Icon(Icons.privacy_tip_outlined),
              title: const Text('Qué se lee y qué no'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => unawaited(showCapturePermission(context)),
            ),
          ],
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text('Cómo los reconoce', style: theme.textTheme.titleSmall),
          ),
          _PageTile(
            icon: Icons.pin_outlined,
            title: 'Últimos 4 dígitos',
            subtitle: 'De qué cuenta o tarjeta salió',
            page: (_) => const CaptureDigitsPage(),
          ),
          _PageTile(
            icon: Icons.storefront_outlined,
            title: 'Comercios que recuerda',
            subtitle: 'Su categoría y su cuenta',
            page: (_) => const MerchantRulesPage(),
          ),
          _PageTile(
            icon: Icons.text_fields,
            title: 'Formatos y palabras clave',
            subtitle: 'Cómo lee los mensajes',
            page: (_) => const CaptureWordsPage(),
          ),
          const _DeviceAiTile(),
          if (!kReleaseMode)
            _PageTile(
              icon: Icons.bug_report_outlined,
              title: 'Diagnóstico',
              subtitle: 'Solo en compilaciones de desarrollo',
              page: (_) => const CaptureDebugPage(),
            ),
          ListTile(
            leading: const Icon(Icons.notifications_outlined),
            title: const Text('Notificaciones'),
            subtitle: const Text('Cuándo te avisa'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.notifications),
          ),
          const Divider(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Text(
              'Reconocer tus recurrentes',
              style: theme.textTheme.titleSmall,
            ),
          ),
          _ToleranceTile(
            key: const Key('tolerance-percent'),
            title: 'Diferencia de importe',
            subtitle: 'Cuánto puede variar el cobro',
            value: prefs.tolerance.percent,
            options: const [0, 5, 10, 15, 20],
            label: (v) => '$v %',
            onChanged: (v) => unawaited(
              _run(
                () => _repo.setTolerance(
                  RecurringTolerance(percent: v, days: prefs.tolerance.days),
                ),
              ),
            ),
          ),
          _ToleranceTile(
            key: const Key('tolerance-days'),
            title: 'Diferencia de días',
            subtitle: 'Antes o después de lo programado',
            value: prefs.tolerance.days,
            options: const [0, 1, 3, 5, 7, 10],
            label: (v) => v == 1 ? '1 día' : '$v días',
            onChanged: (v) => unawaited(
              _run(
                () => _repo.setTolerance(
                  RecurringTolerance(percent: prefs.tolerance.percent, days: v),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Text(googleWalletNotice, style: theme.textTheme.bodySmall),
          ),
        ],
      ),
    );
  }
}

/// La IA del teléfono. No aparece en los que no la tienen.
class _DeviceAiTile extends ConsumerWidget {
  const _DeviceAiTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(deviceAiStatusProvider).value;
    if (status == null || status == DeviceAiStatus.unavailable) {
      return const SizedBox.shrink();
    }
    final canDownload = status == DeviceAiStatus.downloadable;
    return ListTile(
      leading: const Icon(Icons.memory),
      title: const Text('Inteligencia del teléfono'),
      subtitle: Text(switch (status) {
        DeviceAiStatus.ready =>
          'Ayuda con los mensajes difíciles, sin sacarlos del teléfono',
        DeviceAiStatus.downloading => 'Se está descargando',
        _ => 'Toca para descargarla: pesa bastante, mejor con wifi',
      }),
      trailing: canDownload ? const Icon(Icons.download_outlined) : null,
      onTap: canDownload
          ? () async {
              await ref.read(deviceAiProvider).download();
              ref.invalidate(deviceAiStatusProvider);
            }
          : null,
    );
  }
}

class _PageTile extends StatelessWidget {
  const _PageTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.page,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final WidgetBuilder page;

  @override
  Widget build(BuildContext context) => ListTile(
    leading: Icon(icon),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: const Icon(Icons.chevron_right),
    onTap: () => unawaited(
      Navigator.of(context).push(MaterialPageRoute<void>(builder: page)),
    ),
  );
}

class _ToleranceTile extends StatelessWidget {
  const _ToleranceTile({
    required this.title,
    required this.subtitle,
    required this.value,
    required this.options,
    required this.label,
    required this.onChanged,
    super.key,
  });

  final String title;
  final String subtitle;
  final int value;
  final List<int> options;
  final String Function(int value) label;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: DropdownButton<int>(
      value: value,
      underline: const SizedBox.shrink(),
      borderRadius: BorderRadius.circular(AppRadii.field),
      items: [
        for (final v in {...options, value}.toList()..sort())
          DropdownMenuItem(value: v, child: Text(label(v))),
      ],
      onChanged: (v) {
        if (v != null) onChanged(v);
      },
    ),
  );
}

/// El permiso falta o se quitó desde los ajustes del teléfono.
class _MissingPermission extends StatelessWidget {
  const _MissingPermission();

  @override
  Widget build(BuildContext context) {
    final color = FinanceColors.of(context).warning;
    return ListTile(
      key: const Key('capture-missing-permission'),
      leading: Icon(Icons.warning_amber_rounded, color: color),
      title: Text('Falta el permiso', style: TextStyle(color: color)),
      subtitle: const Text(
        'Sin acceso a las notificaciones no se detecta nada.',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => unawaited(showCapturePermission(context)),
    );
  }
}

/// Qué decir de [CaptureBlock] y qué botón ofrecer.
extension CaptureBlockTexts on CaptureBlock {
  String get message => switch (this) {
    CaptureBlock.autoStart =>
      'Tu teléfono puede detener la detección. Busca Hoymoni en '
          '"Autoinicio" y actívalo.',
    CaptureBlock.disconnected =>
      'Tu teléfono detuvo la detección. Quítale a Hoymoni el acceso a '
          'notificaciones y vuelve a dárselo.',
  };

  String get action => switch (this) {
    CaptureBlock.autoStart => 'Abrir Autoinicio',
    CaptureBlock.disconnected => 'Abrir el acceso',
  };
}

/// Abre la pantalla del teléfono donde se arregla [block], y al volver mira
/// si ya quedó.
Future<void> fixCaptureBlock(
  BuildContext context,
  WidgetRef ref,
  CaptureBlock block,
) async {
  final bridge = ref.read(captureBridgeProvider);
  try {
    await ref
        .read(externalActivityProvider)
        .run(
          block == CaptureBlock.autoStart
              ? bridge.openAutoStart
              : bridge.openPermission,
        );
    if (context.mounted) ref.invalidate(capturePermissionProvider);
  } on Object catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
}

/// El teléfono detiene la captura aunque tenga permiso.
class _Blocked extends ConsumerWidget {
  const _Blocked(this.block);

  final CaptureBlock block;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final color = FinanceColors.of(context).warning;
    return ListTile(
      key: const Key('capture-blocked'),
      leading: Icon(Icons.warning_amber_rounded, color: color),
      title: Text(block.action, style: TextStyle(color: color)),
      subtitle: Text(block.message),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => unawaited(fixCaptureBlock(context, ref, block)),
    );
  }
}

class _AddAppDialog extends StatefulWidget {
  const _AddAppDialog();

  @override
  State<_AddAppDialog> createState() => _AddAppDialogState();
}

class _AddAppDialogState extends State<_AddAppDialog> {
  final _id = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _id.dispose();
    super.dispose();
  }

  void _add() {
    final id = _id.text.trim();
    if (!ListenedApps.isValid(id)) {
      setState(() => _error = 'No parece el nombre interno de una app.');
      return;
    }
    Navigator.of(context).pop(id);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Agregar otra app'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text(
            'Escribe su nombre interno. Es lo que sale después de "id=" en '
            'el enlace de la app en Play Store.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _id,
            autofocus: true,
            autocorrect: false,
            inputFormatters: [FilteringTextInputFormatter.deny(' ')],
            decoration: InputDecoration(
              labelText: 'Nombre interno',
              hintText: 'com.ejemplo.mensajes',
              errorText: _error,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(onPressed: _add, child: const Text('Agregar')),
    ],
  );
}

/// Explica para qué es el permiso antes de pedirlo.
Future<void> showCapturePermission(BuildContext context) => Navigator.of(
  context,
  rootNavigator: true,
).push(MaterialPageRoute<void>(builder: (_) => const CapturePermissionPage()));

class CapturePermissionPage extends ConsumerStatefulWidget {
  const CapturePermissionPage({super.key});

  @override
  ConsumerState<CapturePermissionPage> createState() =>
      _CapturePermissionPageState();
}

class _CapturePermissionPageState extends ConsumerState<CapturePermissionPage> {
  bool _tried = false;

  Future<void> _open() async {
    try {
      await ref
          .read(externalActivityProvider)
          .run(ref.read(captureBridgeProvider).openPermission);
      ref.invalidate(capturePermissionProvider);
      final allowed = await ref.read(captureBridgeProvider).isAllowed();
      if (!mounted) return;
      if (allowed) return Navigator.of(context).pop();
      setState(() => _tried = true);
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = CaptureColors.of(context);
    final allowed = ref.watch(capturePermissionProvider).value ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('Acceso a notificaciones')),
      body: ListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 32)),
        children: [
          Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 16),
              child: ContactlessWalletIcon(size: 72, color: colors.accent),
            ),
          ),
          Text(
            'Para detectar tus pagos, Android le pide a Hoymoni acceso a las '
            'notificaciones.',
            style: theme.textTheme.bodyLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          const _Point(
            icon: Icons.check_circle_outline,
            title: 'Qué se lee',
            text:
                'Solo los avisos de Google Wallet y de tus apps de mensajes. '
                'Tú eliges cuáles.',
          ),
          const _Point(
            icon: Icons.block,
            title: 'Qué no se lee',
            text:
                'El contenido de las demás apps. Los códigos, las claves y '
                'los mensajes personales se ignoran y no se guardan.',
          ),
          const _Point(
            icon: Icons.phonelink_lock_outlined,
            title: 'Todo queda en tu teléfono',
            text:
                'Solo se guardan el valor, el comercio, la fecha y los '
                'últimos 4 dígitos. El mensaje nunca se guarda ni se envía.',
          ),
          const SizedBox(height: 8),
          if (allowed)
            const _Point(
              icon: Icons.done_all,
              title: 'Ya diste el permiso',
              text:
                  'Puedes quitarlo cuando quieras en los ajustes del '
                  'teléfono.',
            )
          else
            CaptureButton(
              label: 'Dar acceso',
              onPressed: () => unawaited(_open()),
            ),
          if (_tried && !allowed) ...[
            const SizedBox(height: 16),
            Text(
              '¿No te deja activarlo? Si dice "Ajuste restringido": abre los '
              'ajustes del teléfono, Aplicaciones, Hoymoni, toca los tres '
              'puntos y elige "Permitir ajustes restringidos". Luego vuelve a '
              'intentarlo.',
              style: theme.textTheme.bodyMedium,
            ),
          ],
          const SizedBox(height: 16),
          Text(
            'En teléfonos Xiaomi, activa también "Autoinicio" (o "Inicio '
            'automático") para Hoymoni; si no, el teléfono puede detener la '
            'detección.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Text(googleWalletNotice, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}

class _Point extends StatelessWidget {
  const _Point({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: CaptureColors.of(context).accent),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                Text(text, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Entrada en Ajustes, en violeta.
class CaptureSettingsTile extends ConsumerWidget {
  const CaptureSettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = CaptureColors.of(context);
    final on = ref.watch(capturePreferencesProvider).value?.isEnabled ?? false;
    final missing = on && ref.watch(capturePermissionProvider).value == false;
    final block = ref.watch(captureBlockProvider).value;
    final problem = missing
        ? 'Falta el permiso'
        : switch (block) {
            CaptureBlock.autoStart => 'Tu teléfono puede detenerla',
            CaptureBlock.disconnected => 'Detenida por tu teléfono',
            null => null,
          };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: CaptureContainer(
        child: ListTile(
          key: const Key('capture-settings'),
          leading: ContactlessWalletIcon(color: colors.accent),
          title: Text(
            'Gastos por SMS y Google Wallet',
            style: TextStyle(color: colors.textStrong),
          ),
          subtitle: problem != null
              ? Text(
                  problem,
                  style: TextStyle(color: FinanceColors.of(context).warning),
                )
              : Text(
                  on ? 'Encendida' : 'Apagada',
                  style: TextStyle(color: colors.textSoft),
                ),
          trailing: Icon(Icons.chevron_right, color: colors.accent),
          onTap: () => context.go(Routes.capture),
        ),
      ),
    );
  }
}
