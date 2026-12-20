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
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../permissions/permission_flow.dart';
import '../../permissions/permission_texts.dart';
import '../../permissions/presentation/disclosure_page.dart';
import '../capture_ai.dart';
import '../capture_providers.dart';
import 'capture_actions.dart';
import 'capture_debug_page.dart';
import 'capture_digits_page.dart';
import 'capture_widgets.dart';
import 'capture_words_page.dart';
import 'keep_alive_page.dart';
import 'merchant_rules_page.dart';

/// Aviso obligatorio (D66): su nombre solo aparece como texto.
const googleWalletNotice =
    'Google Wallet es una marca de Google LLC. Esta app no está afiliada a '
    'Google.';

/// Enciende la captura: primero los SMS del banco, después los avisos de
/// Google Wallet. Cada cosa se explica y se acepta por separado (D76); con una
/// basta para encenderla.
Future<void> enableCapture(BuildContext context, WidgetRef ref) async {
  final settings = ref.read(captureSettingsRepositoryProvider);
  final bridge = ref.read(captureBridgeProvider);
  try {
    final prefs = await ref.read(capturePreferencesProvider.future);
    // Lo que ya había aceptado, y solo apagó, no se vuelve a explicar.
    var sms = prefs.smsEnabled && await bridge.canReceiveSms();
    if (!sms && context.mounted) sms = await requestSmsAccess(context);
    final wants = prefs.walletEnabled || prefs.bankApps.isNotEmpty;
    var notices = wants && await bridge.isAllowed();
    // Si apagó Google Wallet a propósito, no se insiste.
    if (!notices && (wants || !sms) && context.mounted) {
      notices = await requestCaptureAccess(context);
      await settings.setWalletEnabled(
        enabled: notices && (prefs.walletEnabled || prefs.bankApps.isEmpty),
      );
    }
    await settings.setSmsEnabled(enabled: sms);
    if (!sms && !notices) return;
    await settings.setEnabled(enabled: true);
    // Para avisar de cada movimiento.
    if (context.mounted) await offerNotifications(context);
    if (context.mounted) await offerKeepAlive(context);
  } on Object catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
}

/// Enciende solo los SMS del banco.
Future<void> enableSms(BuildContext context, WidgetRef ref) => _enableOne(
  context,
  ref,
  ask: requestSmsAccess,
  save: (settings, isOn) async {
    // Encender la captura no debe encender también lo que nunca se aceptó.
    if (!isOn) await settings.setWalletEnabled(enabled: false);
    await settings.setSmsEnabled(enabled: true);
  },
);

/// Enciende solo los avisos de Google Wallet.
Future<void> enableWallet(BuildContext context, WidgetRef ref) => _enableOne(
  context,
  ref,
  ask: requestCaptureAccess,
  save: (settings, isOn) async {
    if (!isOn) await settings.setSmsEnabled(enabled: false);
    await settings.setWalletEnabled(enabled: true);
  },
);

Future<void> _enableOne(
  BuildContext context,
  WidgetRef ref, {
  required Future<bool> Function(BuildContext context) ask,
  required Future<void> Function(CaptureSettingsRepository settings, bool isOn)
  save,
}) async {
  final settings = ref.read(captureSettingsRepositoryProvider);
  try {
    final prefs = await ref.read(capturePreferencesProvider.future);
    if (!context.mounted || !await ask(context)) return;
    await save(settings, prefs.isEnabled);
    await settings.setEnabled(enabled: true);
    if (context.mounted) await offerNotifications(context);
    // Solo al encender la captura, no al sumarle otra fuente.
    if (!prefs.isEnabled && context.mounted) await offerKeepAlive(context);
  } on Object catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
}

/// Pide el permiso que le falta a lo que está encendido.
Future<void> fixMissing(BuildContext context, Set<CaptureNeed> missing) async {
  if (missing.contains(CaptureNeed.sms)) await requestSmsAccess(context);
  if (missing.contains(CaptureNeed.notifications) && context.mounted) {
    await requestCaptureAccess(context);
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

  /// Elige las apps de bancos. La primera vez se explica qué se lee.
  Future<void> _setBanks(Set<String> apps) => _run(() async {
    if (apps.isNotEmpty && !await ref.read(captureBridgeProvider).isAllowed()) {
      if (!mounted || !await requestCaptureAccess(context)) return;
    }
    await _repo.setBankApps(apps);
  });

  Future<void> _addApp(Set<String> current) async {
    final messaging = await ref.read(captureBridgeProvider).messagingApps();
    if (!mounted) return;
    final app = await showSoftDialog<String>(
      context: context,
      builder: (_) => _AddAppDialog(messaging),
    );
    if (app == null) return;
    await _setBanks({...current, app});
  }

  Future<void> _setWallet(bool enabled) => _run(() async {
    if (!enabled || await ref.read(captureBridgeProvider).isAllowed()) {
      await _repo.setWalletEnabled(enabled: enabled);
    } else if (mounted) {
      await enableWallet(context, ref);
    }
  });

  bool _importing = false;

  /// "Importar mis mensajes bancarios de los últimos 90 días".
  Future<void> _import() async {
    if (_importing || !await requestSmsImport(context) || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _importing = true);
    await _run(() async {
      final since = ref.read(clockProvider).now().subtract(importWindow);
      final messages = await ref
          .read(captureBridgeProvider)
          .bankMessages(since);
      final (:added, :alreadyThere, ignored: _) = await ref
          .read(captureIntakeProvider)
          .importMessages(messages);
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            added > 0
                ? 'Encontramos ${added == 1 ? '1 movimiento' : '$added movimientos'}. '
                      '${added == 1 ? 'Revísalo' : 'Revísalos'} en Movimientos '
                      'detectados.'
                : alreadyThere > 0
                ? 'No hay nada nuevo: lo que encontramos ya estaba.'
                : 'No encontramos movimientos en tus mensajes.',
          ),
          duration: const Duration(seconds: 6),
        ),
      );
    });
    if (mounted) setState(() => _importing = false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = CaptureColors.of(context);
    final prefs = ref.watch(capturePreferencesProvider).value;
    final supported = ref.watch(captureBridgeProvider).isSupported;
    final missing = ref.watch(captureMissingProvider);
    if (prefs == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final on = prefs.isEnabled;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Captura automática')),
      body: PageListView(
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
                        ? 'La app lee los SMS de tu banco y los avisos de '
                              'Google Wallet, y deja cada movimiento en '
                              '"Movimientos detectados". Nada se registra sin '
                              'que lo confirmes.'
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
            if (missing.isNotEmpty)
              _MissingPermission(missing)
            else if (ref.watch(captureBlockProvider).value case final block?)
              _Blocked(block),
            const Divider(),
            SwitchListTile(
              key: const Key('capture-sms'),
              secondary: const Icon(Icons.sms_outlined),
              title: const Text('SMS de tu banco'),
              subtitle: const Text('Se leen al llegar, en tu teléfono'),
              value: on && prefs.smsEnabled,
              onChanged: on
                  ? (v) => unawaited(
                      v
                          ? enableSms(context, ref)
                          : _run(() => _repo.setSmsEnabled(enabled: false)),
                    )
                  : null,
            ),
            SwitchListTile(
              key: const Key('capture-wallet'),
              secondary: const ContactlessWalletIcon(),
              title: const Text('Google Wallet'),
              subtitle: const Text('Los pagos que haces con el teléfono'),
              value: on && prefs.walletEnabled,
              onChanged: on ? (v) => unawaited(_setWallet(v)) : null,
            ),
            if (on)
              _BankApps(prefs.bankApps, onChanged: _setBanks, onAdd: _addApp),
            const Divider(),
            const _ChatMessages(),
            ListTile(
              key: const Key('capture-keep-alive'),
              leading: const Icon(Icons.battery_saver_outlined),
              title: const Text('Que tu teléfono no la detenga'),
              subtitle: const Text('Batería e inicio automático, paso a paso'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => unawaited(showKeepAlive(context)),
            ),
            const Divider(),
            ListTile(
              key: const Key('capture-import'),
              enabled: !_importing,
              leading: const Icon(Icons.history),
              title: const Text('Importar mis mensajes bancarios'),
              subtitle: Text(
                _importing
                    ? 'Leyendo tus mensajes…'
                    : 'Los de los últimos 90 días',
              ),
              trailing: _importing
                  ? const SizedBox.square(
                      dimension: 20,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.chevron_right),
              onTap: () => unawaited(_import()),
            ),
            for (final (title, text) in const [
              ('Qué se lee de los SMS', PermissionTexts.smsAccess),
              (
                'Qué se lee de las notificaciones',
                PermissionTexts.captureAccess,
              ),
            ])
              ListTile(
                leading: const Icon(Icons.privacy_tip_outlined),
                title: Text(title),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => unawaited(showDisclosureInfo(context, text)),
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

/// Las apps de bancos cuyos avisos se leen: las que están instaladas y las que
/// agregó el usuario. Ninguna marcada de fábrica.
class _BankApps extends ConsumerWidget {
  const _BankApps(this.chosen, {required this.onChanged, required this.onAdd});

  final Set<String> chosen;
  final Future<void> Function(Set<String> apps) onChanged;
  final Future<void> Function(Set<String> apps) onAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final installed = ref.watch(installedBanksProvider).value ?? const {};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Text(
            'Bancos que avisan desde su app',
            style: Theme.of(context).textTheme.titleSmall,
          ),
        ),
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 2, 16, 0),
          child: Text(
            'Si tu banco no te manda SMS, sino una notificación de su propia '
            'app, márcalo aquí y Hoymoni leerá esa notificación. Los que te '
            'avisan por SMS ya están cubiertos: no tienes que marcarlos.',
          ),
        ),
        for (final app in {...installed, ...chosen})
          CheckboxListTile(
            title: Text(ListenedApps.banks[app] ?? app),
            value: chosen.contains(app),
            onChanged: (v) => unawaited(
              onChanged({
                for (final a in chosen)
                  if (a != app) a,
                if (v ?? false) app,
              }),
            ),
          ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: TextButton.icon(
            onPressed: () => unawaited(onAdd(chosen)),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('Agregar otra app'),
          ),
        ),
      ],
    );
  }
}

/// Lo que no se puede detectar, y qué hacer con eso. Las apps de mensajes no se
/// leen nunca (D76).
class _ChatMessages extends StatelessWidget {
  const _ChatMessages();

  @override
  Widget build(BuildContext context) => Column(
    key: const Key('capture-chat-messages'),
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Text(
          '¿Tu banco te escribe por chat o WhatsApp?',
          style: Theme.of(context).textTheme.titleSmall,
        ),
      ),
      const Padding(
        padding: EdgeInsets.fromLTRB(16, 2, 16, 0),
        child: Text(
          'Algunos bancos mandan sus mensajes por chat (RCS) o por WhatsApp, y '
          'no por SMS. Esos no se pueden detectar automáticamente: compártelos '
          'con Hoymoni desde esa app, o cópialos y pégalos aquí.',
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: TextButton.icon(
          onPressed: () => unawaited(showPasteMessage(context)),
          icon: const Icon(Icons.content_paste, size: 18),
          label: const Text('Pegar un mensaje'),
        ),
      ),
    ],
  );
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
  const _MissingPermission(this.missing);

  final Set<CaptureNeed> missing;

  @override
  Widget build(BuildContext context) {
    final color = FinanceColors.of(context).warning;
    return ListTile(
      key: const Key('capture-missing-permission'),
      leading: Icon(Icons.warning_amber_rounded, color: color),
      title: Text('Falta el permiso', style: TextStyle(color: color)),
      subtitle: Text(
        missing.contains(CaptureNeed.sms)
            ? 'Sin el permiso de SMS no se detectan los mensajes de tu banco. '
                  'Toca para darlo.'
            : 'Sin acceso a las notificaciones no se detecta lo de Google '
                  'Wallet ni lo de las apps de tus bancos. Toca para darlo.',
      ),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => unawaited(fixMissing(context, missing)),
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
  const _AddAppDialog(this.messaging);

  /// Las de mensajes de este teléfono: no se pueden agregar.
  final Set<String> messaging;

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
    if (widget.messaging.contains(id) || ListenedApps.isMessaging(id)) {
      setState(
        () => _error =
            'Es una app de mensajes. Para los SMS de tu banco, activa "SMS de '
            'tu banco".',
      );
      return;
    }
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
            'Solo la de un banco o una billetera. Escribe su nombre interno: es '
            'lo que sale después de "id=" en el enlace de la app en Play Store.',
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _id,
            autofocus: true,
            autocorrect: false,
            inputFormatters: [FilteringTextInputFormatter.deny(' ')],
            decoration: InputDecoration(
              labelText: 'Nombre interno',
              hintText: 'com.ejemplo.banco',
              errorText: _error,
              errorMaxLines: 3,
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

/// Entrada en Ajustes, en violeta.
class CaptureSettingsTile extends ConsumerWidget {
  const CaptureSettingsTile({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = CaptureColors.of(context);
    final on = ref.watch(capturePreferencesProvider).value?.isEnabled ?? false;
    final missing = ref.watch(captureMissingProvider).isNotEmpty;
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
