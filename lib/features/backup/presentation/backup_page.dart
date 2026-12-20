import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/data_restore.dart';
import '../../../app/di.dart';
import '../../../app/drive_backup.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../data/backup/backup_cipher.dart';
import '../../../data/backup/backup_restorer.dart';
import '../../../data/backup/backup_service.dart';
import '../../../domain/attachments/attachment.dart';
import '../../../domain/backup/backup.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import 'drive_backup_section.dart';

/// Ajustes › Copias de seguridad: crear una copia cifrada y guardarla en
/// Google Drive u otro lugar, restaurarla y deshacer una restauración (§36,
/// D56). Las copias siempre llevan contraseña.
class BackupPage extends ConsumerStatefulWidget {
  const BackupPage({super.key});

  @override
  ConsumerState<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends ConsumerState<BackupPage> {
  DateTime? _lastBackup;
  List<File> _safetyCopies = const [];
  String? _busy;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final last = await ref.read(securityRepositoryProvider).lastBackupAt();
    final copies = await ref.read(backupServiceProvider).safetyCopies();
    if (!mounted) return;
    setState(() {
      _lastBackup = last;
      _safetyCopies = copies;
    });
  }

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

  Future<void> _create() async {
    final choice = await showSoftSheet<_BackupChoice>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _CreateBackupSheet(),
    );
    if (choice == null || !mounted) return;
    CreatedBackup? created;
    await _busyWhile('Cifrando tu copia…', () async {
      // Solo queda la última copia creada en la carpeta temporal.
      final dir = await ref.read(appPathsProvider).exportDirectory();
      if (dir.existsSync()) await dir.delete(recursive: true);
      created = await ref
          .read(backupServiceProvider)
          .createBackup(
            dir,
            password: choice.password,
            place: choice.includeAttachments
                ? AttachmentsPlace.inside
                : AttachmentsPlace.nowhere,
          );
      await ref
          .read(securityRepositoryProvider)
          .setLastBackupAt(ref.read(clockProvider).now());
      // Quita el recordatorio de Inicio.
      ref.invalidate(backupReminderDatesProvider);
      await _refresh();
    });
    final backup = created;
    if (backup == null || !mounted) return;
    await showSoftSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _BackupReadySheet(backup: backup),
    );
  }

  Future<void> _pickAndReview() async {
    File? picked;
    try {
      picked = await ref.read(backupExchangeProvider).pick();
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
      return;
    }
    if (picked == null || !mounted) return;
    await _review(picked);
    // Es una copia temporal del archivo elegido.
    if (picked.existsSync()) await picked.delete();
  }

  /// [driveEmail]: la cuenta de la que se bajó, si es de Google Drive.
  Future<void> _review(File file, {String? driveEmail}) async {
    final restorer = ref.read(backupRestorerProvider);
    String? password;
    String? passwordError;
    BackupInspection inspection;
    while (true) {
      try {
        setState(() => _busy = 'Revisando la copia…');
        inspection = await restorer.inspect(file, password: password);
        break;
      } on BackupPasswordRequired {
        passwordError = null;
      } on Object catch (e) {
        if (password == null) {
          if (mounted) showErrorSnack(context, e);
          return;
        }
        passwordError = errorMessage(e);
      } finally {
        if (mounted) setState(() => _busy = null);
      }
      if (!mounted) return;
      password = await _askPassword(passwordError);
      if (password == null) return;
    }
    if (!mounted) return;
    final current = await ref.read(backupServiceProvider).currentCounts();
    if (!mounted) return;
    final restore = await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) =>
            BackupReviewPage(inspection: inspection, current: current),
      ),
    );
    if (restore ?? false) {
      if (!mounted) return;
      final container = ProviderScope.containerOf(context, listen: false);
      setState(() => _busy = 'Guardando tus datos actuales…');
      await restoreBackup(container, inspection, driveEmail: driveEmail);
    } else {
      await restorer.discard(inspection);
    }
  }

  Future<String?> _askPassword(String? error) => showSoftDialog<String>(
    context: context,
    builder: (_) => _PasswordDialog(error: error),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last = _lastBackup;
    final busy = _busy;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Copias de seguridad')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.only(bottom: 24)),
        children: [
          if (busy != null) const LinearProgressIndicator(),
          const _ProtectedCard(),
          ListTile(
            leading: const Icon(Icons.history),
            title: const Text('Última copia creada'),
            subtitle: Text(
              last == null
                  ? 'Aún no has creado ninguna en este teléfono'
                  : DateLabels.dateTime(last),
              key: const Key('backup-last'),
            ),
          ),
          if (busy != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(busy, style: theme.textTheme.bodySmall),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: FilledButton.icon(
              key: const Key('backup-create'),
              onPressed: busy == null ? () => unawaited(_create()) : null,
              icon: const Icon(Icons.backup_outlined),
              label: const Text('Crear copia de seguridad'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: OutlinedButton.icon(
              key: const Key('backup-restore'),
              onPressed: busy == null
                  ? () => unawaited(_pickAndReview())
                  : null,
              icon: const Icon(Icons.settings_backup_restore),
              label: const Text('Restaurar copia'),
            ),
          ),
          const _PendingDownload(),
          DriveBackupSection(
            onReview: (file, email) => _review(file, driveEmail: email),
          ),
          if (_safetyCopies.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                'Copias antes de restaurar',
                style: theme.textTheme.titleSmall,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Se crean solas antes de cada restauración, para poder '
                'deshacerla. Se guardan las últimas '
                '${BackupRules.safetyCopiesKept}, solo en este teléfono; la '
                'más reciente, con los comprobantes.',
                style: theme.textTheme.bodySmall,
              ),
            ),
            for (final copy in _safetyCopies)
              ListTile(
                leading: const Icon(Icons.restore),
                title: Text(_safetyLabel(copy)),
                subtitle: Text(AttachmentRules.sizeLabel(copy.lengthSync())),
                trailing: TextButton(
                  onPressed: busy == null
                      ? () => unawaited(_review(copy))
                      : null,
                  child: const Text('Revisar'),
                ),
              ),
          ],
        ],
      ),
    );
  }

  /// "Antes de restaurar · 30 nov 2026, 15:20" a partir del nombre.
  static String _safetyLabel(File file) {
    final match = RegExp(r'(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})')
        .firstMatch(p.basename(file.path));
    if (match == null) return p.basename(file.path);
    final t = DateTime(
      int.parse(match[1]!),
      int.parse(match[2]!),
      int.parse(match[3]!),
      int.parse(match[4]!),
      int.parse(match[5]!),
    );
    return 'Antes de restaurar · ${DateLabels.dateTime(t)}';
  }
}

/// "Tus datos están protegidos": qué hace la copia y qué se necesita para
/// restaurarla, sin términos técnicos.
class _ProtectedCard extends StatelessWidget {
  const _ProtectedCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.bodyMedium?.copyWith(
      color: scheme.onPrimaryContainer,
    );
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      color: scheme.primaryContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.verified_user_outlined,
                  color: scheme.onPrimaryContainer,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tus datos están protegidos',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: scheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Hoymoni crea una copia de seguridad cifrada de tus datos. '
              'Puedes guardarla en Google Drive o en otro lugar seguro.',
              style: style,
            ),
            const SizedBox(height: 12),
            Text.rich(
              const TextSpan(
                children: [
                  TextSpan(
                    text: 'Importante: ',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(
                    text:
                        'Necesitarás la contraseña de esta copia para '
                        'restaurarla. Si la pierdes, no podremos descifrarla.',
                  ),
                ],
              ),
              style: style,
            ),
          ],
        ),
      ),
    );
  }
}

/// Los comprobantes de una copia restaurada que siguen bajando de Drive.
class _PendingDownload extends ConsumerWidget {
  const _PendingDownload();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (:left, :isRunning, :problem) = ref.watch(driveRestoreProvider);
    if (left == 0) return const SizedBox.shrink();
    final controller = ref.read(driveRestoreProvider.notifier);
    return Card(
      key: const Key('restore-pending'),
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              left == 1
                  ? 'Falta 1 comprobante por descargar de Google Drive'
                  : 'Faltan $left comprobantes por descargar de Google Drive',
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            if (isRunning)
              const LinearProgressIndicator()
            else if (problem != null)
              Text(problem),
            OverflowBar(
              alignment: MainAxisAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  onPressed: () => unawaited(_cancel(context, controller)),
                  child: const Text('No descargarlos'),
                ),
                if (!isRunning)
                  TextButton(
                    key: const Key('restore-pending-retry'),
                    onPressed: () => unawaited(controller.resume(ask: true)),
                    child: const Text('Intentar otra vez'),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _cancel(
    BuildContext context,
    DriveRestoreController controller,
  ) async {
    final ok = await confirmAction(
      context,
      title: '¿Dejar de descargarlos?',
      message:
          'Los movimientos quedan sin esos comprobantes. Para tenerlos, habría '
          'que restaurar la copia otra vez.',
      confirmLabel: 'No descargarlos',
      destructive: true,
    );
    if (ok) await controller.cancel();
  }
}

/// "Incluir comprobantes", con lo que pesaría la copia de cada manera (D84).
class IncludeAttachmentsSwitch extends ConsumerWidget {
  const IncludeAttachmentsSwitch({
    required this.value,
    required this.onChanged,
    this.padding,
    super.key,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sizes = ref.watch(backupSizesProvider).value;
    return SwitchListTile(
      contentPadding: padding,
      title: const Text('Incluir comprobantes'),
      subtitle: Text(
        sizes == null
            ? 'Las fotos y los archivos de tus movimientos'
            : 'Con ellos, unos '
                  '${AttachmentRules.sizeLabel(sizes.data + sizes.attachments)}; '
                  'sin ellos, unos ${AttachmentRules.sizeLabel(sizes.data)}',
      ),
      value: value,
      onChanged: onChanged,
    );
  }
}

typedef _BackupChoice = ({String password, bool includeAttachments});

/// Qué incluye la copia y su contraseña (obligatoria). La contraseña solo
/// pasa a la función que cifra: no se guarda.
class _CreateBackupSheet extends StatefulWidget {
  const _CreateBackupSheet();

  @override
  State<_CreateBackupSheet> createState() => _CreateBackupSheetState();
}

class _CreateBackupSheetState extends State<_CreateBackupSheet> {
  bool _attachments = true;
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  String? _error;

  static const _included = [
    'Cuentas, efectivo, tarjetas y préstamos',
    'Ingresos, gastos y transferencias',
    'Categorías, presupuestos y recurrentes',
    'Personas, deudas y gastos compartidos',
  ];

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
    Navigator.of(context)
        .pop((password: _password.text, includeAttachments: _attachments));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Crear copia de seguridad', style: theme.textTheme.titleLarge),
            const SizedBox(height: 12),
            Text('Incluye', style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            for (final item in _included)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Icon(
                      Icons.check,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(child: Text(item)),
                  ],
                ),
              ),
            const SizedBox(height: 4),
            Text(
              'No incluye tu PIN, la huella ni tu cuenta de Google.',
              style: theme.textTheme.bodySmall?.copyWith(color: muted),
            ),
            const SizedBox(height: 8),
            IncludeAttachmentsSwitch(
              key: const Key('backup-attachments'),
              padding: EdgeInsets.zero,
              value: _attachments,
              onChanged: (v) => setState(() => _attachments = v),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('backup-password'),
              controller: _password,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Contraseña de la copia',
              ),
            ),
            const SizedBox(height: 8),
            TextField(
              key: const Key('backup-password-confirm'),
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
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 18, color: muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Esta contraseña protege tu copia de seguridad. Si la '
                    'olvidas, no podremos recuperar el contenido de la copia. '
                    'Es distinta de tu cuenta de Google y no se guarda en '
                    'ningún lado.',
                    style: theme.textTheme.bodySmall?.copyWith(color: muted),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('backup-create-confirm'),
              onPressed: _submit,
              child: const Text('Crear copia cifrada'),
            ),
          ],
        ),
      ),
    );
  }
}

/// La copia ya está cifrada en el teléfono: guardarla en Google Drive o en
/// otro lugar. El archivo es de la persona; Hoymoni no guarda una copia.
class _BackupReadySheet extends ConsumerStatefulWidget {
  const _BackupReadySheet({required this.backup});

  final CreatedBackup backup;

  @override
  ConsumerState<_BackupReadySheet> createState() => _BackupReadySheetState();
}

class _BackupReadySheetState extends ConsumerState<_BackupReadySheet> {
  bool _busy = false;
  String? _status;
  String? _error;

  Future<void> _save(Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final status = await action();
      if (mounted && status != null) setState(() => _status = status);
    } on Object catch (e) {
      if (mounted) setState(() => _error = errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final exchange = ref.read(backupExchangeProvider);
    final file = widget.backup.file;
    final missing = BackupRules.missingAttachmentsNotice(
      widget.backup.missingAttachments,
    );
    final status = _status;
    final error = _error;
    return SafeArea(
      // Con letra grande y el aviso de comprobantes puede no caber.
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.check_circle, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Tu copia está lista',
                    style: theme.textTheme.titleLarge,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              '${p.basename(file.path)} · '
              '${AttachmentRules.sizeLabel(file.lengthSync())}',
              key: const Key('backup-ready-file'),
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 4),
            Text(
              'Está cifrada con tu contraseña. Guárdala fuera del teléfono: '
              'si lo pierdes o lo cambias, con ella recuperas tus datos.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (missing != null) ...[
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.warning_amber_outlined,
                    size: 20,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      missing,
                      key: const Key('backup-missing-attachments'),
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                ],
              ),
            ],
            if (status != null) ...[
              const SizedBox(height: 12),
              Text(
                status,
                key: const Key('backup-save-status'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
            if (error != null) ...[
              const SizedBox(height: 12),
              Text(
                error,
                key: const Key('backup-save-error'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const Key('backup-save-drive'),
              onPressed: _busy
                  ? null
                  : () => _save(() async {
                      await exchange.saveToDrive(file);
                      return 'Si tocaste "Guardar" en Google Drive, tu copia '
                          'ya está allí.';
                    }),
              icon: const Icon(Icons.cloud_upload_outlined),
              label: const Text('Guardar en Google Drive'),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              key: const Key('backup-save-elsewhere'),
              onPressed: _busy
                  ? null
                  : () => _save(() async {
                      final saved = await exchange.saveElsewhere(file);
                      return saved ? 'Copia guardada.' : null;
                    }),
              icon: const Icon(Icons.save_alt),
              label: const Text('Guardar en otro lugar'),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('backup-ready-done'),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Listo'),
            ),
          ],
        ),
      ),
    );
  }
}

class _PasswordDialog extends StatefulWidget {
  const _PasswordDialog({this.error});

  final String? error;

  @override
  State<_PasswordDialog> createState() => _PasswordDialogState();
}

class _PasswordDialogState extends State<_PasswordDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Contraseña de la copia'),
    content: TextField(
      key: const Key('backup-open-password'),
      controller: _controller,
      autofocus: true,
      obscureText: true,
      enableSuggestions: false,
      autocorrect: false,
      decoration: InputDecoration(
        labelText: 'Contraseña',
        helperText: 'La que pusiste al crear la copia.',
        errorText: widget.error,
        errorMaxLines: 3,
      ),
      onSubmitted: (v) => Navigator.of(context).pop(v),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(_controller.text),
        child: const Text('Abrir'),
      ),
    ],
  );
}

/// Qué trae la copia frente a lo que hay ahora, problemas encontrados y la
/// confirmación para restaurar. Devuelve `true` si se confirma.
class BackupReviewPage extends StatelessWidget {
  const BackupReviewPage({
    required this.inspection,
    required this.current,
    super.key,
  });

  final BackupInspection inspection;
  final Map<String, int> current;

  Future<void> _confirm(BuildContext context) async {
    final ok = await showSoftDialog<bool>(
      context: context,
      builder: (_) => const _ConfirmRestoreDialog(),
    );
    if ((ok ?? false) && context.mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final created = inspection.createdAt;
    final blocking = inspection.problems.where((p) => p.blocking).toList();
    final warnings = inspection.problems.where((p) => !p.blocking).toList();

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Revisar copia')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.all(16)),
        children: [
          Row(
            children: [
              Icon(
                inspection.canRestore
                    ? Icons.verified_outlined
                    : Icons.error_outline,
                color: inspection.canRestore
                    ? theme.colorScheme.primary
                    : theme.colorScheme.error,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  inspection.canRestore
                      ? 'La copia está completa y se puede restaurar.'
                      : 'Esta copia no se puede restaurar.',
                  key: const Key('review-status'),
                  style: theme.textTheme.titleMedium,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            [
              if (created != null)
                'Copia del ${DateLabels.dateTime(created)}'
              else
                'Copia de una versión anterior de la app (sin fecha)',
              if (inspection.encrypted) 'protegida con contraseña',
            ].join(' · '),
            style: theme.textTheme.bodyMedium,
          ),
          for (final problem in [...blocking, ...warnings])
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    problem.blocking
                        ? Icons.block
                        : Icons.warning_amber_outlined,
                    size: 20,
                    color: problem.blocking
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 8),
                  Expanded(child: Text(problem.message)),
                ],
              ),
            ),
          for (final (icon, text) in [
            if (inspection.kept > 0)
              (
                Icons.smartphone_outlined,
                '${AttachmentRules.countLabel(inspection.kept)} no '
                    '${inspection.kept == 1 ? 'viene' : 'vienen'} en la copia, '
                    'pero ${inspection.kept == 1 ? 'está' : 'están'} en este '
                    'teléfono: se ${inspection.kept == 1 ? 'conserva' : 'conservan'}.',
              ),
            if (inspection.inDrive.isNotEmpty)
              (
                Icons.cloud_download_outlined,
                '${AttachmentRules.countLabel(inspection.inDrive.length)} se '
                    '${inspection.inDrive.length == 1 ? 'descargará' : 'descargarán'} '
                    'de tu Google Drive después de los datos (${AttachmentRules.sizeLabel(inspection.inDrive.fold(0, (s, e) => s + e.size))}).',
              ),
          ])
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 20, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(child: Text(text)),
                ],
              ),
            ),
          if (inspection.counts.isNotEmpty) ...[
            const SizedBox(height: 16),
            Table(
              columnWidths: const {
                0: FlexColumnWidth(2),
                1: FlexColumnWidth(),
                2: FlexColumnWidth(),
              },
              children: [
                TableRow(
                  children: [
                    const SizedBox.shrink(),
                    _cell(context, 'En la copia', header: true),
                    _cell(context, 'Ahora', header: true),
                  ],
                ),
                for (final MapEntry(:key, value: label)
                    in BackupCounts.labels.entries)
                  TableRow(
                    children: [
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        child: Text(label),
                      ),
                      // Una copia anterior puede no traer este conteo.
                      _cell(context, '${inspection.counts[key] ?? '—'}'),
                      _cell(context, '${current[key] ?? 0}'),
                    ],
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          if (inspection.canRestore)
            Card(
              color: theme.colorScheme.errorContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  'Restaurar reemplaza TODOS los datos actuales de la app '
                  'por los de esta copia. Antes se guardará una copia '
                  'automática de tus datos actuales, para que puedas '
                  'deshacerlo. El PIN y los ajustes de seguridad no cambian.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onErrorContainer,
                  ),
                ),
              ),
            ),
          const SizedBox(height: 16),
          // Si no caben (letra grande), los botones pasan a otra línea.
          OverflowBar(
            alignment: MainAxisAlignment.end,
            spacing: 8,
            overflowAlignment: OverflowBarAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                key: const Key('review-restore'),
                style: FilledButton.styleFrom(
                  backgroundColor: theme.colorScheme.error,
                  foregroundColor: theme.colorScheme.onError,
                ),
                onPressed: inspection.canRestore
                    ? () => unawaited(_confirm(context))
                    : null,
                child: const Text('Restaurar copia'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static Widget _cell(
    BuildContext context,
    String text, {
    bool header = false,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Text(
      text,
      textAlign: TextAlign.end,
      style: header ? Theme.of(context).textTheme.labelMedium : null,
    ),
  );
}

/// Confirmación explícita antes de reemplazar los datos. Hasta aquí la copia
/// se revisó aparte: los datos actuales no se han tocado.
class _ConfirmRestoreDialog extends StatelessWidget {
  const _ConfirmRestoreDialog();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('Vas a restaurar una copia de seguridad'),
      content: const Text(
        'Los datos actuales de Hoymoni serán reemplazados por los datos '
        'contenidos en esta copia.\n\nAntes se guardará una copia automática '
        'de tus datos actuales, por si quieres deshacerlo.',
      ),
      actions: [
        TextButton(
          key: const Key('restore-cancel'),
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('restore-confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Restaurar copia'),
        ),
      ],
    );
  }
}
