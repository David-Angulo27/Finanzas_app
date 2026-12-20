import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../domain/capture/capture.dart';
import '../../../domain/capture/generic_extractor.dart';
import '../../../domain/capture/parser_template.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../capture_providers.dart';
import '../template_updater.dart';

/// Los pagos de tarjeta no salen de una sola palabra.
const _types = [
  DetectedType.expense,
  DetectedType.income,
  DetectedType.withdrawal,
];

/// Captura automática → Formatos y palabras clave: con qué se reconoce un
/// mensaje.
class CaptureWordsPage extends ConsumerWidget {
  const CaptureWordsPage({super.key});

  Future<void> _forget(
    BuildContext context,
    WidgetRef ref,
    ParserTemplate template,
  ) async {
    final repo = ref.read(captureSettingsRepositoryProvider);
    final ok = await confirmAction(
      context,
      title: '¿Olvidar este formato?',
      message:
          'Los próximos mensajes de ${template.issuer} como ese se leerán '
          'como antes. Lo que ya registraste no cambia.',
      confirmLabel: 'Olvidar',
      destructive: true,
    );
    if (!ok || !context.mounted) return;
    await _run(context, () => repo.deleteLearnedTemplate(template.id));
  }

  Future<void> _run(
    BuildContext context,
    Future<void> Function() action,
  ) async {
    try {
      await action();
    } on Object catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final repo = ref.read(captureSettingsRepositoryProvider);
    final own =
        ref.watch(captureKeywordsProvider).value ?? const <CaptureKeyword>[];
    final fromApp = {for (final k in CaptureKeyword.defaults) k.word};
    final all = {
      for (final k in CaptureKeyword.defaults) k.word: k,
      for (final k in own) k.word: k,
    }.values;
    final saved =
        ref.watch(savedTemplatesProvider).value ?? const <ParserTemplate>[];
    final learned = [
      for (final t in saved)
        if (t.origin == TemplateOrigin.learned) t,
    ];
    final templates = [
      for (final t in TemplateSet.merge([
        ...saved,
        ...?ref.watch(captureTemplatesProvider).value,
      ]))
        if (t.origin != TemplateOrigin.learned) t,
    ];
    final issuers = <String, int>{};
    for (final t in templates) {
      issuers[t.issuer] = (issuers[t.issuer] ?? 0) + 1;
    }

    /// Encendida es como viene: no hace falta guardarla.
    Future<void> turn(CaptureKeyword k, {required bool on}) => on
        ? repo.deleteKeyword(k.word)
        : repo.saveKeyword(CaptureKeyword(k.word, k.type, isActive: false));

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Formatos y palabras clave')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 32)),
        children: [
          Text('Palabras clave', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Cuando el mensaje no tiene un formato conocido, estas palabras '
            'dicen si es un gasto, un ingreso o un retiro. Toca una para '
            'apagarla.',
            style: theme.textTheme.bodyMedium,
          ),
          for (final type in _types) ...[
            const SizedBox(height: 16),
            Text(type.label, style: theme.textTheme.titleSmall),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final k in all.where((k) => k.type == type))
                  if (fromApp.contains(k.word))
                    FilterChip(
                      label: Text(k.word),
                      selected: k.isActive,
                      onSelected: (on) =>
                          unawaited(_run(context, () => turn(k, on: on))),
                    )
                  else
                    InputChip(
                      label: Text(k.word),
                      deleteButtonTooltipMessage: 'Quitar',
                      onDeleted: () => unawaited(
                        _run(context, () => repo.deleteKeyword(k.word)),
                      ),
                    ),
              ],
            ),
          ],
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              key: const Key('add-keyword'),
              onPressed: () => unawaited(
                _run(context, () async {
                  final word = await showSoftDialog<CaptureKeyword>(
                    context: context,
                    builder: (_) => const _KeywordDialog(),
                  );
                  if (word != null) await repo.saveKeyword(word);
                }),
              ),
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Agregar palabra'),
            ),
          ),
          const Divider(height: 32),
          Text('Formatos', style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            'Los mensajes que la app ya sabe leer. Son los más seguros.',
            style: theme.textTheme.bodyMedium,
          ),
          for (final MapEntry(key: issuer, value: count) in issuers.entries)
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(issuer),
              trailing: Text(count == 1 ? '1 formato' : '$count formatos'),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => unawaited(
                _run(context, () async {
                  await ref.read(templateUpdaterProvider).update();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Formatos actualizados')),
                  );
                }),
              ),
              icon: const Icon(Icons.download_outlined, size: 18),
              label: const Text('Buscar formatos nuevos'),
            ),
          ),
          Text(
            'Solo se descargan: nada tuyo se envía.',
            style: theme.textTheme.bodySmall,
          ),
          if (learned.isNotEmpty) ...[
            const Divider(height: 32),
            Text(
              'Formatos que le enseñaste',
              style: theme.textTheme.titleMedium,
            ),
            for (final t in learned)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.school_outlined),
                title: Text(t.issuer),
                subtitle: Text(t.type.label),
                trailing: IconButton(
                  tooltip: 'Olvidar',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => unawaited(_forget(context, ref, t)),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _KeywordDialog extends StatefulWidget {
  const _KeywordDialog();

  @override
  State<_KeywordDialog> createState() => _KeywordDialogState();
}

class _KeywordDialogState extends State<_KeywordDialog> {
  final _word = TextEditingController();
  DetectedType _type = DetectedType.expense;

  @override
  void dispose() {
    _word.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Agregar palabra'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            key: const Key('keyword'),
            controller: _word,
            autofocus: true,
            maxLength: 40,
            decoration: const InputDecoration(
              labelText: 'Como sale en el mensaje',
              hintText: 'cobro',
              counterText: '',
            ),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<DetectedType>(
            borderRadius: BorderRadius.circular(AppRadii.field),
            initialValue: _type,
            decoration: const InputDecoration(labelText: 'Significa'),
            items: [
              for (final t in _types)
                DropdownMenuItem(value: t, child: Text(t.label)),
            ],
            onChanged: (t) => setState(() => _type = t ?? _type),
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
        onPressed: () =>
            Navigator.of(context).pop(CaptureKeyword(_word.text, _type)),
        child: const Text('Agregar'),
      ),
    ],
  );
}
