import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/drive_backup.dart';
import '../../../app/sheets_export.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../domain/attachments/attachment.dart';
import '../../../domain/backup/backup.dart';
import '../../../domain/backup/drive_backup.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../permissions/permission_texts.dart';
import '../../permissions/presentation/disclosure_page.dart';
import 'backup_page.dart';

/// Ajustes › Copias de seguridad: las copias automáticas en el Drive de la
/// persona (D77). Apagadas de fábrica.
class DriveBackupSection extends ConsumerStatefulWidget {
  const DriveBackupSection({required this.onReview, super.key});

  /// Revisa y restaura una copia ya descargada, con el mismo paso a paso de
  /// las demás. Con la cuenta de la que se bajó.
  final Future<void> Function(File file, String email) onReview;

  @override
  ConsumerState<DriveBackupSection> createState() => _DriveBackupSectionState();
}

class _DriveBackupSectionState extends ConsumerState<DriveBackupSection> {
  String? _busy;

  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // La tarea en segundo plano guarda su resultado desde otro motor: al abrir
    // y al volver a la app se relee, si aquí no hay nada en curso.
    _lifecycle = AppLifecycleListener(onResume: _reload);
    scheduleMicrotask(_reload);
  }

  void _reload() {
    if (mounted && _busy == null) ref.invalidate(driveBackupProvider);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  DriveBackupController get _drive => ref.read(driveBackupProvider.notifier);

  Future<void> _busyWhile(String label, Future<void> Function() action) async {
    setState(() => _busy = label);
    try {
      await action();
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  void _say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<String?> _askPassword({required bool isNew}) => showSoftSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _DrivePasswordSheet(isNew: isNew),
  );

  Future<void> _activate() async {
    if (!await showDisclosure(context, PermissionTexts.driveBackup) ||
        !mounted) {
      return;
    }
    final password = await _askPassword(isNew: true);
    if (password == null || !mounted) return;
    await _busyWhile('Conectando con Google Drive…', () async {
      final email = await _drive.authorize();
      await _drive.activate(email: email, password: password);
    });
    if (mounted && (ref.read(driveBackupProvider).value?.isEnabled ?? false)) {
      await _runNow();
    }
  }

  Future<void> _runNow() =>
      _busyWhile('Cifrando y subiendo tu copia…', () async {
        final problem = await _drive.runNow(
          onProgress: (done, total) {
            if (mounted) {
              setState(() => _busy = 'Subiendo comprobantes: $done de $total…');
            }
          },
        );
        if (!mounted) return;
        final pending = ref.read(driveBackupProvider).value?.pendingAttachments;
        _say(
          problem?.message ??
              ((pending ?? 0) > 0
                  ? 'Tus datos ya están en tu Google Drive, pero faltan '
                        'comprobantes.'
                  : 'Tu copia cifrada ya está en tu Google Drive.'),
        );
      });

  Future<void> _changePassword(DriveBackupState state) async {
    final password = await _askPassword(isNew: false);
    if (password == null || !mounted) return;
    await _busyWhile('Guardando…', () async {
      await _drive.activate(
        email: state.email!,
        password: password,
        frequency: state.frequency,
        wifiOnly: state.wifiOnly,
        includeAttachments: state.includeAttachments,
      );
    });
    if (mounted) await _runNow();
  }

  Future<void> _deactivate() async {
    final deleteCopies = await showSoftDialog<bool>(
      context: context,
      builder: (_) => const _DeactivateDialog(),
    );
    if (deleteCopies == null || !mounted) return;
    await _busyWhile('Desactivando…', () async {
      // Si la hoja de Google Sheets sigue conectada, el acceso se queda (D87).
      final sheets = ref.read(sheetsExportProvider).value?.isEnabled ?? false;
      final revoked = await _drive.deactivate(deleteCopies: deleteCopies);
      if (!mounted) return;
      _say(
        sheets
            ? 'Copias automáticas desactivadas. El acceso de Google sigue '
                  'para tu hoja de Google Sheets.'
            : revoked
            ? 'Copias automáticas desactivadas.'
            : 'Copias desactivadas. No se pudo quitar el acceso a tu Drive '
                  'ahora: puedes hacerlo en tu cuenta de Google.',
      );
    });
  }

  Future<void> _openCopies(DriveBackupState state) async {
    var email = state.email;
    if (!state.isEnabled) {
      if (!await showDisclosure(context, PermissionTexts.driveRestore) ||
          !mounted) {
        return;
      }
      await _busyWhile('Conectando con Google Drive…', () async {
        email = await _drive.authorize();
      });
    }
    if (email == null || !mounted) return;
    final file = await Navigator.of(context).push(
      MaterialPageRoute<File>(builder: (_) => DriveCopiesPage(email: email!)),
    );
    if (file == null || !mounted) return;
    await widget.onReview(file, email!);
    if (file.existsSync()) await file.delete();
  }

  @override
  Widget build(BuildContext context) {
    if (!ref.watch(driveAccessProvider).isSupported) {
      return const SizedBox.shrink();
    }
    final state = ref.watch(driveBackupProvider).value;
    if (state == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final busy = _busy;
    final free = busy == null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 16),
        const Divider(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: Text(
            'Copias automáticas en Google Drive',
            style: theme.textTheme.titleSmall,
          ),
        ),
        if (busy != null) ...[
          const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Text(busy, style: theme.textTheme.bodySmall),
          ),
        ],
        if (state.isEnabled) ..._enabled(state, free) else ..._off(state, free),
      ],
    );
  }

  List<Widget> _off(DriveBackupState state, bool free) => [
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Text(
        'Están apagadas. Si las activas, Hoymoni guarda sola una copia cifrada '
        'en tu propio Drive.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: FilledButton.tonalIcon(
        key: const Key('drive-activate'),
        onPressed: free ? () => unawaited(_activate()) : null,
        icon: const Icon(Icons.add_to_drive_outlined),
        label: const Text('Activar copias automáticas'),
      ),
    ),
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: TextButton(
        key: const Key('drive-restore'),
        onPressed: free ? () => unawaited(_openCopies(state)) : null,
        child: const Text('Restaurar una copia de Google Drive'),
      ),
    ),
  ];

  List<Widget> _enabled(DriveBackupState state, bool free) {
    final last = state.lastSuccessAt;
    final warning = FinanceColors.of(context).warning;
    return [
      if (state.needsAttention)
        ListTile(
          key: const Key('drive-attention'),
          leading: Icon(Icons.warning_amber_rounded, color: warning),
          title: Text(
            'Las copias no se están guardando',
            style: TextStyle(color: warning),
          ),
          subtitle: Text((state.lastProblem ?? DriveProblem.failed).message),
        ),
      ListTile(
        leading: const Icon(Icons.cloud_done_outlined),
        title: const Text('Última copia correcta'),
        subtitle: Text(
          last == null ? 'Todavía ninguna' : DateLabels.dateTime(last),
          key: const Key('drive-last'),
        ),
      ),
      if (state.email case final email?)
        ListTile(
          leading: const Icon(Icons.account_circle_outlined),
          title: const Text('Se guardan en el Drive de'),
          subtitle: Text(email),
        ),
      ListTile(
        leading: const Icon(Icons.pie_chart_outline),
        title: Text(
          state.usedBytes == null
              ? 'Usan el espacio de tu cuenta de Google'
              : 'Ocupan ${AttachmentRules.sizeLabel(state.usedBytes!)} en '
                    'Google Drive',
          key: const Key('drive-used'),
        ),
        subtitle: const Text(
          'Cuenta en el espacio de tu cuenta de Google, el mismo de Gmail y '
          'Google Fotos.',
        ),
      ),
      if (state.pendingAttachments > 0)
        ListTile(
          key: const Key('drive-pending'),
          leading: Icon(Icons.cloud_queue, color: warning),
          title: Text(
            state.pendingAttachments == 1
                ? 'Falta 1 comprobante por subir'
                : 'Faltan ${state.pendingAttachments} comprobantes por subir',
          ),
          subtitle: Text(
            state.attachmentsProblem?.message ??
                'Tus datos ya están guardados. Lo que falta se sube en la '
                    'próxima copia.',
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: SegmentedButton<DriveFrequency>(
          key: const Key('drive-frequency'),
          segments: [
            for (final f in DriveFrequency.values)
              ButtonSegment(value: f, label: Text(f.label)),
          ],
          selected: {state.frequency},
          onSelectionChanged: free
              ? (v) => unawaited(
                  _busyWhile(
                    'Guardando…',
                    () => _drive.change(frequency: v.single),
                  ),
                )
              : null,
        ),
      ),
      SwitchListTile(
        key: const Key('drive-wifi'),
        title: const Text('Solo con Wi-Fi'),
        subtitle: const Text('Para no gastar tus datos móviles'),
        value: state.wifiOnly,
        onChanged: free
            ? (v) => unawaited(
                _busyWhile('Guardando…', () => _drive.change(wifiOnly: v)),
              )
            : null,
      ),
      IncludeAttachmentsSwitch(
        key: const Key('drive-attachments'),
        value: state.includeAttachments,
        onChanged: free
            ? (v) => unawaited(
                _busyWhile(
                  'Guardando…',
                  () => _drive.change(includeAttachments: v),
                ),
              )
            : null,
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: FilledButton.tonalIcon(
          key: const Key('drive-now'),
          onPressed: free ? () => unawaited(_runNow()) : null,
          icon: const Icon(Icons.cloud_upload_outlined),
          label: const Text('Hacer una copia ahora'),
        ),
      ),
      ListTile(
        key: const Key('drive-copies'),
        enabled: free,
        leading: const Icon(Icons.restore),
        title: const Text('Ver y restaurar mis copias de Drive'),
        subtitle: const Text(
          'Se guardan las últimas ${DriveBackupRules.copiesKept}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => unawaited(_openCopies(state)),
      ),
      ListTile(
        key: const Key('drive-password'),
        enabled: free,
        leading: const Icon(Icons.password),
        title: const Text('Cambiar la contraseña de las copias'),
        subtitle: const Text('Las que ya están en Drive conservan la anterior'),
        onTap: () => unawaited(_changePassword(state)),
      ),
      ListTile(
        key: const Key('drive-off'),
        enabled: free,
        leading: const Icon(Icons.cloud_off_outlined),
        title: const Text('Desactivar las copias automáticas'),
        onTap: () => unawaited(_deactivate()),
      ),
    ];
  }
}

/// La contraseña con la que se cifran las copias de Drive. La devuelve; nunca
/// se guarda, solo la clave que sale de ella.
class _DrivePasswordSheet extends StatefulWidget {
  const _DrivePasswordSheet({required this.isNew});

  final bool isNew;

  @override
  State<_DrivePasswordSheet> createState() => _DrivePasswordSheetState();
}

class _DrivePasswordSheetState extends State<_DrivePasswordSheet> {
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _submit() {
    final error = BackupRules.validatePassword(_password.text, _confirm.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop(_password.text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.isNew ? 'Crea tu contraseña de copia' : 'Nueva contraseña',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            const Text(
              'Sin esta contraseña no podrás restaurar tus copias en otro '
              'teléfono, y nosotros no podemos recuperarla. Anótala en un '
              'lugar seguro.',
            ),
            const SizedBox(height: 16),
            TextField(
              key: const Key('drive-password-field'),
              controller: _password,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Contraseña de las copias',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('drive-password-confirm'),
              controller: _confirm,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: InputDecoration(
                labelText: 'Repite la contraseña',
                errorText: _error,
              ),
              onSubmitted: (_) => _submit(),
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('drive-password-save'),
              onPressed: _submit,
              child: const Text('Continuar'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Devuelve si también se borran las copias, o `null` si se cancela.
class _DeactivateDialog extends StatefulWidget {
  const _DeactivateDialog();

  @override
  State<_DeactivateDialog> createState() => _DeactivateDialogState();
}

class _DeactivateDialogState extends State<_DeactivateDialog> {
  bool _delete = false;

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('¿Desactivar las copias automáticas?'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Hoymoni deja de guardar copias y se quita su acceso a tu Drive. '
            'Tus datos del teléfono siguen igual.',
          ),
          const SizedBox(height: 8),
          CheckboxListTile(
            key: const Key('drive-off-delete'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: const Text('Borrar también mis copias de Drive'),
            value: _delete,
            onChanged: (v) => setState(() => _delete = v ?? false),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        key: const Key('drive-off-confirm'),
        onPressed: () => Navigator.of(context).pop(_delete),
        child: const Text('Desactivar'),
      ),
    ],
  );
}

/// Las copias guardadas en Drive. Devuelve la que se eligió restaurar, ya
/// descargada y todavía cifrada.
class DriveCopiesPage extends ConsumerStatefulWidget {
  const DriveCopiesPage({required this.email, super.key});

  final String email;

  @override
  ConsumerState<DriveCopiesPage> createState() => _DriveCopiesPageState();
}

class _DriveCopiesPageState extends ConsumerState<DriveCopiesPage> {
  List<DriveCopy>? _copies;
  String? _error;
  bool _busy = true;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() => _run(() async {
    final copies = await ref
        .read(driveBackupServiceProvider)
        .copies(widget.email);
    if (mounted) setState(() => _copies = copies);
  });

  Future<void> _restore(DriveCopy copy) => _run(() async {
    final file = await ref
        .read(driveBackupServiceProvider)
        .download(widget.email, copy);
    if (mounted) Navigator.of(context).pop(file);
  });

  Future<void> _delete(List<DriveCopy> copies) async {
    final ok = await showSoftDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          copies.length == 1
              ? '¿Borrar esta copia?'
              : '¿Borrar todas las copias de Drive?',
        ),
        content: const Text(
          'Se borra de tu Google Drive y no se puede recuperar. Tus datos del '
          'teléfono siguen igual.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            key: const Key('drive-delete-confirm'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Borrar'),
          ),
        ],
      ),
    );
    if (!(ok ?? false) || !mounted) return;
    await _run(
      () => ref
          .read(driveBackupServiceProvider)
          .deleteCopies(widget.email, copies),
    );
    if (mounted && _error == null) await _load();
  }

  Future<void> _removeAccess() async {
    await _run(() => ref.read(driveAccessProvider).revoke(widget.email));
    if (mounted && _error == null) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final copies = _copies;
    final enabled = ref.watch(driveBackupProvider).value?.isEnabled ?? false;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Copias en Google Drive')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.only(bottom: 24)),
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_error case final error?)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          if (copies != null && copies.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Text(
                'No hay copias de Hoymoni en este Google Drive.',
                textAlign: TextAlign.center,
              ),
            ),
          for (final copy in copies ?? const <DriveCopy>[])
            ListTile(
              key: ValueKey(copy.id),
              leading: const Icon(Icons.lock_outline),
              title: Text(DateLabels.dateTime(copy.createdAt)),
              subtitle: Text(AttachmentRules.sizeLabel(copy.size)),
              trailing: IconButton(
                tooltip: 'Borrar',
                icon: const Icon(Icons.delete_outline),
                onPressed: _busy ? null : () => unawaited(_delete([copy])),
              ),
              onTap: _busy ? null : () => unawaited(_restore(copy)),
            ),
          if (copies != null && copies.isNotEmpty) ...[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: Text(
                'Toca una para revisarla. Antes de restaurar verás qué trae, y '
                'te pediremos su contraseña.',
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextButton(
                key: const Key('drive-delete-all'),
                onPressed: _busy ? null : () => unawaited(_delete(copies)),
                child: const Text('Borrar todas las copias'),
              ),
            ),
          ],
          if (!enabled)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextButton(
                key: const Key('drive-remove-access'),
                onPressed: _busy ? null : () => unawaited(_removeAccess()),
                child: const Text('Quitar el acceso de Hoymoni a mi Drive'),
              ),
            ),
        ],
      ),
    );
  }
}
