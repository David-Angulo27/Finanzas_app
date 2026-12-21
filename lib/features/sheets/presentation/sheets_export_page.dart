import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/drive_backup.dart';
import '../../../app/sheets_export.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../core/date_labels.dart';
import '../../../domain/sheets/sheets_export.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../permissions/permission_texts.dart';
import '../../permissions/presentation/disclosure_page.dart';

/// Ajustes › Google Sheets (D87): exportar los movimientos a una hoja en el
/// Drive de la persona. Apagada de fábrica.
class SheetsExportPage extends ConsumerStatefulWidget {
  const SheetsExportPage({super.key});

  @override
  ConsumerState<SheetsExportPage> createState() => _SheetsExportPageState();
}

class _SheetsExportPageState extends ConsumerState<SheetsExportPage> {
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
    if (mounted && _busy == null) ref.invalidate(sheetsExportProvider);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  SheetsExportController get _sheets => ref.read(sheetsExportProvider.notifier);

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

  String _done(SheetsProblem? problem) =>
      problem?.message ?? 'Tu hoja "Hoymoni" ya está al día.';

  Future<void> _enable() async {
    // Nada se pide ni se envía antes de aceptar el aviso.
    if (!await showDisclosure(context, PermissionTexts.sheetsExport) ||
        !mounted) {
      return;
    }
    await _busyWhile('Creando tu hoja en Google Drive…', () async {
      final problem = await _sheets.enable();
      if (mounted) _say(_done(problem));
    });
  }

  Future<void> _exportNow() => _busyWhile('Actualizando tu hoja…', () async {
    final problem = await _sheets.exportNow();
    if (mounted) _say(_done(problem));
  });

  Future<void> _recreate() async {
    final ok = await confirmAction(
      context,
      title: 'Crear una hoja nueva',
      message:
          'Se crea otra hoja "Hoymoni" en tu Google Drive con todos tus '
          'movimientos. Si la anterior sigue en la papelera, no se toca.',
      confirmLabel: 'Crear hoja',
    );
    if (!ok || !mounted) return;
    await _busyWhile('Creando una hoja nueva…', () async {
      final problem = await _sheets.recreate();
      if (mounted) _say(_done(problem));
    });
  }

  Future<void> _open(SheetsExportState state) async {
    final url = state.url;
    if (url == null) return;
    if (!await ref.read(externalLinksProvider).sheet(url) && mounted) {
      _say(
        'No hay una app para abrir la hoja. Instala Google Sheets o un '
        'navegador.',
      );
    }
  }

  Future<void> _disconnect() async {
    final backups = ref.read(driveBackupProvider).value?.isEnabled ?? false;
    final ok = await confirmAction(
      context,
      title: 'Desconectar Google Sheets',
      message: [
        'Hoymoni deja de actualizar la hoja y olvida cuál es. La hoja y la '
            'carpeta "Hoymoni" se quedan en tu Google Drive hasta que las '
            'borres.',
        if (backups)
          'El acceso a tu cuenta de Google no se quita, porque lo usan '
              'también tus copias automáticas en Drive.',
      ].join('\n\n'),
      confirmLabel: 'Desconectar',
    );
    if (!ok || !mounted) return;
    await _busyWhile('Desconectando…', () async {
      final result = await _sheets.disconnect();
      if (!mounted) return;
      _say(switch (result) {
        SheetsDisconnect.revoked =>
          'Google Sheets desconectado. La hoja sigue en tu Drive.',
        SheetsDisconnect.shared =>
          'Google Sheets desconectado. El acceso de Google sigue para tus '
              'copias automáticas.',
        SheetsDisconnect.notRevoked =>
          'Google Sheets desconectado. No se pudo quitar el acceso ahora: '
              'puedes hacerlo en myaccount.google.com/permissions.',
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final supported = ref.watch(sheetsAccessProvider).isSupported;
    final state = ref.watch(sheetsExportProvider).value;
    final theme = Theme.of(context);
    final busy = _busy;
    final free = busy == null;
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Google Sheets')),
      body: PageListView(
        padding: pageInsets(context, EdgeInsets.zero),
        children: [
          if (busy != null) ...[
            const LinearProgressIndicator(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Text(busy, style: theme.textTheme.bodySmall),
            ),
          ],
          if (!supported)
            const _Note(
              'La exportación a Google Sheets todavía no está disponible en '
              'este teléfono.',
            )
          else if (state == null)
            const SizedBox.shrink()
          else if (state.isEnabled)
            ..._enabled(state, free)
          else
            ..._off(free),
        ],
      ),
    );
  }

  List<Widget> _off(bool free) => [
    const _Note(
      'Pasa tus movimientos a una hoja de cálculo "Hoymoni" en tu propio '
      'Google Drive, con un resumen por mes y por categoría. Se actualiza '
      'cuando quieras y una vez por semana.',
    ),
    Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: FilledButton.tonalIcon(
        key: const Key('sheets-enable'),
        onPressed: free ? () => unawaited(_enable()) : null,
        icon: const Icon(Icons.table_chart_outlined),
        label: const Text('Exportar a Google Sheets'),
      ),
    ),
  ];

  List<Widget> _enabled(SheetsExportState state, bool free) {
    final warning = FinanceColors.of(context).warning;
    final last = state.lastExportAt;
    return [
      if (state.needsAttention || state.isMissing)
        ListTile(
          key: const Key('sheets-attention'),
          leading: Icon(Icons.warning_amber_rounded, color: warning),
          title: Text(
            state.isMissing
                ? 'No encontramos tu hoja'
                : 'La hoja no se está actualizando',
            style: TextStyle(color: warning),
          ),
          subtitle: Text((state.lastProblem ?? SheetsProblem.failed).message),
        ),
      if (state.isMissing)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: FilledButton.tonalIcon(
            key: const Key('sheets-recreate'),
            onPressed: free ? () => unawaited(_recreate()) : null,
            icon: const Icon(Icons.note_add_outlined),
            label: const Text('Crear una hoja nueva'),
          ),
        ),
      ListTile(
        leading: const Icon(Icons.cloud_done_outlined),
        title: const Text('Última exportación'),
        subtitle: Text(
          last == null
              ? 'Todavía ninguna'
              : '${DateLabels.dateTime(last)} · ${_rows(state.lastRows)}',
          key: const Key('sheets-last'),
        ),
      ),
      if (state.email case final email?)
        ListTile(
          leading: const Icon(Icons.account_circle_outlined),
          title: const Text('En el Drive de'),
          subtitle: Text(email),
        ),
      if (!state.isMissing)
        ListTile(
          key: const Key('sheets-open'),
          enabled: free,
          leading: const Icon(Icons.open_in_new),
          title: const Text('Abrir la hoja'),
          subtitle: const Text('Carpeta "Hoymoni" de tu Google Drive'),
          onTap: () => unawaited(_open(state)),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: FilledButton.tonalIcon(
          key: const Key('sheets-now'),
          onPressed: free && !state.isMissing
              ? () => unawaited(_exportNow())
              : null,
          icon: const Icon(Icons.sync),
          label: const Text('Exportar ahora'),
        ),
      ),
      SwitchListTile(
        key: const Key('sheets-weekly'),
        title: const Text('Actualizar cada semana'),
        subtitle: const Text(
          'Con la app cerrada, el mismo día que tus copias en Drive si las '
          'tienes. Android elige la hora, con internet y batería suficiente.',
        ),
        isThreeLine: true,
        value: state.weekly,
        onChanged: free
            ? (v) => unawaited(
                _busyWhile('Guardando…', () => _sheets.setWeekly(weekly: v)),
              )
            : null,
      ),
      const _Note(
        'Las pestañas "Movimientos" y "Resumen" se vuelven a escribir en cada '
        'exportación. Para tus propios cálculos, crea otra pestaña: esa no se '
        'toca.',
      ),
      ListTile(
        key: const Key('sheets-off'),
        enabled: free,
        leading: const Icon(Icons.link_off),
        title: const Text('Desconectar Google Sheets'),
        subtitle: const Text('La hoja se queda en tu Drive'),
        onTap: () => unawaited(_disconnect()),
      ),
    ];
  }

  static String _rows(int? rows) => switch (rows) {
    null => '',
    1 => '1 movimiento',
    final n => '$n movimientos',
  };
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
    child: Text(text, style: Theme.of(context).textTheme.bodySmall),
  );
}
