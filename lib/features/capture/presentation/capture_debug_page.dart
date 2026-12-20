import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../domain/capture/capture.dart';
import '../../../domain/capture/parser_template.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../capture_ai.dart';
import '../capture_providers.dart';

final _countsProvider = FutureProvider.autoDispose<Map<ExtractionLayer, int>>(
  (ref) => ref.watch(detectedRepositoryProvider).countByLayer(),
);

/// Cuántos mensajes resolvió cada capa, sin mostrar ningún texto. Solo en
/// compilaciones de desarrollo.
class CaptureDebugPage extends ConsumerWidget {
  const CaptureDebugPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final counts = ref.watch(_countsProvider).value ?? const {};
    final templates = [
      ...?ref.watch(captureTemplatesProvider).value,
      ...?ref.watch(savedTemplatesProvider).value,
    ];
    final ai = ref.watch(deviceAiStatusProvider).value;
    Widget row(String label, Object value) => ListTile(
      contentPadding: EdgeInsets.zero,
      title: Text(label),
      trailing: Text('$value', style: theme.textTheme.titleMedium),
    );
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Diagnóstico de la captura')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 32)),
        children: [
          Text('Mensajes por capa', style: theme.textTheme.titleMedium),
          for (final (layer, label) in const [
            (ExtractionLayer.template, '1 · Plantillas'),
            (ExtractionLayer.learned, '1 · Formatos enseñados'),
            (ExtractionLayer.generic, '2 · Reglas generales'),
            (ExtractionLayer.deviceAi, '3 · IA del teléfono'),
          ])
            row(label, counts[layer] ?? 0),
          const SizedBox(height: 16),
          Text('Plantillas', style: theme.textTheme.titleMedium),
          for (final (origin, label) in const [
            (TemplateOrigin.learned, 'Enseñadas'),
            (TemplateOrigin.remote, 'Descargadas'),
            (TemplateOrigin.base, 'De la app'),
          ])
            row(label, templates.where((t) => t.origin == origin).length),
          const SizedBox(height: 16),
          row('IA del teléfono', ai?.name ?? '…'),
        ],
      ),
    );
  }
}
