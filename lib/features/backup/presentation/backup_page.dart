import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/data_restore.dart';
import '../../../app/di.dart';
import '../../../core/date_labels.dart';
import '../../../data/backup/backup_cipher.dart';
import '../../../data/backup/backup_restorer.dart';
import '../../../domain/attachments/attachment.dart';
import '../../../domain/backup/backup.dart';
import '../../../shared/widgets/dialogs.dart';

/// Ajustes › Copias de seguridad: crear, restaurar y deshacer una
/// restauración (§36).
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
    final options = await showModalBottomSheet<_CreateOptions>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _CreateBackupSheet(),
    );
    if (options == null || !mounted) return;
    await _busyWhile('Creando la copia…', () async {
      final dir = await ref.read(appPathsProvider).exportDirectory();
      final file = await ref
          .read(backupServiceProvider)
          .createBackup(dir, password: options.password);
      await ref
          .read(securityRepositoryProvider)
          .setLastBackupAt(ref.read(clockProvider).now());
      await _refresh();
      await ref.read(backupExchangeProvider).share(file);
    });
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

  Future<void> _review(File file) async {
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
      await restoreBackup(container, inspection);
    } else {
      await restorer.discard(inspection);
    }
  }

  Future<String?> _askPassword(String? error) => showDialog<String>(
    context: context,
    builder: (_) => _PasswordDialog(error: error),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final last = _lastBackup;
    final busy = _busy;

    return Scaffold(
      appBar: AppBar(title: const Text('Copias de seguridad')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (busy != null) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text(
              'Una copia guarda en un solo archivo todos tus datos y los '
              'comprobantes. Guárdala fuera del teléfono (Drive, correo, '
              'computador): si lo pierdes o lo cambias, es la única forma de '
              'recuperar tus datos.',
              style: theme.textTheme.bodyMedium,
            ),
          ),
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
              label: const Text('Crear copia y compartir'),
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
              label: const Text('Restaurar una copia'),
            ),
          ),
          if (_safetyCopies.isNotEmpty) ...[
            const SizedBox(height: 16),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Text(
                'Copias automáticas',
                style: theme.textTheme.titleSmall,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                'Se crean solas antes de cada restauración, para poder '
                'deshacerla. Se guardan las últimas '
                '${BackupRules.safetyCopiesKept}, solo en este teléfono.',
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

typedef _CreateOptions = ({String? password});

class _CreateBackupSheet extends StatefulWidget {
  const _CreateBackupSheet();

  @override
  State<_CreateBackupSheet> createState() => _CreateBackupSheetState();
}

class _CreateBackupSheetState extends State<_CreateBackupSheet> {
  bool _protect = false;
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
    if (!_protect) {
      Navigator.of(context).pop<_CreateOptions>((password: null));
      return;
    }
    final error = BackupRules.validatePassword(_password.text, _confirm.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.of(context).pop<_CreateOptions>((password: _password.text));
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
            Text('Crear copia', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('backup-protect'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Proteger con contraseña'),
              subtitle: const Text(
                'Recomendado si la guardas en la nube o la envías por correo.',
              ),
              value: _protect,
              onChanged: (v) => setState(() {
                _protect = v;
                _error = null;
              }),
            ),
            if (_protect) ...[
              TextField(
                key: const Key('backup-password'),
                controller: _password,
                obscureText: true,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Contraseña'),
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
              ),
              const SizedBox(height: 8),
              Text(
                'Si olvidas la contraseña, la copia no se podrá abrir. Nadie '
                'puede recuperarla, ni siquiera la app.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
            const SizedBox(height: 16),
            FilledButton(
              key: const Key('backup-create-confirm'),
              onPressed: _submit,
              child: const Text('Crear copia'),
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
    title: const Text('Copia protegida'),
    content: TextField(
      key: const Key('backup-open-password'),
      controller: _controller,
      autofocus: true,
      obscureText: true,
      enableSuggestions: false,
      autocorrect: false,
      decoration: InputDecoration(
        labelText: 'Contraseña de la copia',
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

  static const confirmWord = 'RESTAURAR';

  Future<void> _confirm(BuildContext context) async {
    final ok = await showDialog<bool>(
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
      appBar: AppBar(title: const Text('Revisar copia')),
      body: ListView(
        padding: const EdgeInsets.all(16),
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
                      _cell(context, '${inspection.counts[key] ?? 0}'),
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
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(false),
                child: const Text('Cancelar'),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('review-restore'),
                style: FilledButton.styleFrom(
                  backgroundColor: theme.colorScheme.error,
                  foregroundColor: theme.colorScheme.onError,
                ),
                onPressed: inspection.canRestore
                    ? () => unawaited(_confirm(context))
                    : null,
                child: const Text('Restaurar'),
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

/// Confirmación fuerte: hay que escribir la palabra para restaurar.
class _ConfirmRestoreDialog extends StatefulWidget {
  const _ConfirmRestoreDialog();

  @override
  State<_ConfirmRestoreDialog> createState() => _ConfirmRestoreDialogState();
}

class _ConfirmRestoreDialogState extends State<_ConfirmRestoreDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _matches =>
      _controller.text.trim().toUpperCase() == BackupReviewPage.confirmWord;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('¿Reemplazar todos tus datos?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Escribe ${BackupReviewPage.confirmWord} para confirmar.'),
          const SizedBox(height: 8),
          TextField(
            key: const Key('restore-confirm-word'),
            controller: _controller,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          key: const Key('restore-confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: _matches ? () => Navigator.of(context).pop(true) : null,
          child: const Text('Restaurar'),
        ),
      ],
    );
  }
}
