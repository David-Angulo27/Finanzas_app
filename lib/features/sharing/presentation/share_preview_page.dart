import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_theme.dart';
import '../../../app/theme/share_card_palette.dart';
import '../../../domain/achievements/achievement.dart';
import '../../../domain/attachments/attachment.dart';
import '../../../domain/sharing/share_summary.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../achievements/achievement_providers.dart';

/// Vista previa de lo que se va a compartir (D88). Lo que se ve aquí es
/// exactamente lo que se envía. [transactionId]: sus comprobantes se pueden
/// incluir, uno por uno; ninguno va si no se marca. Se abre en el navegador
/// de la sección: en el principal chocarían los botones flotantes de todas.
Future<void> showSharePreview(
  BuildContext context,
  ShareSummary summary, {
  String? transactionId,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    builder: (_) =>
        SharePreviewPage(summary: summary, transactionId: transactionId),
  ),
);

enum ShareFormat { image, text }

class SharePreviewPage extends ConsumerStatefulWidget {
  const SharePreviewPage({
    required this.summary,
    this.transactionId,
    super.key,
  });

  final ShareSummary summary;
  final String? transactionId;

  @override
  ConsumerState<SharePreviewPage> createState() => _SharePreviewState();
}

class _SharePreviewState extends ConsumerState<SharePreviewPage> {
  final _card = GlobalKey();
  var _options = const ShareOptions();
  var _format = ShareFormat.image;
  final _included = <String>{};
  var _sending = false;

  Future<void> _share(List<Attachment> attachments) async {
    setState(() => _sending = true);
    try {
      final chosen = [
        for (final a in attachments)
          if (_included.contains(a.id))
            (
              attachment: a,
              path: await ref.read(attachmentRepositoryProvider).pathOf(a),
            ),
      ];
      final sharer = ref.read(fileSharerProvider);
      switch (_format) {
        case ShareFormat.image:
          await sharer.shareSummary(png: await _png(), attachments: chosen);
        case ShareFormat.text:
          await sharer.shareSummary(
            text: ShareRules.text(widget.summary, _options),
            attachments: chosen,
          );
      }
      ref.read(unlockAchievementProvider)(Achievement.shared);
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// La tarjeta tal como se ve, en alta resolución.
  Future<List<int>> _png() async {
    final boundary =
        _card.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 3);
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final summary = widget.summary;
    final id = widget.transactionId;
    final attachments = id == null
        ? const <Attachment>[]
        : ref.watch(attachmentsProvider(id)).value ?? const <Attachment>[];
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Compartir')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.only(bottom: 24)),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SegmentedButton<ShareFormat>(
              segments: const [
                ButtonSegment(
                  value: ShareFormat.image,
                  icon: Icon(Icons.image_outlined),
                  label: Text('Imagen', key: Key('share-format-image')),
                ),
                ButtonSegment(
                  value: ShareFormat.text,
                  icon: Icon(Icons.notes),
                  label: Text('Texto', key: Key('share-format-text')),
                ),
              ],
              selected: {_format},
              onSelectionChanged: (s) => setState(() => _format = s.first),
            ),
          ),
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 400),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: switch (_format) {
                  ShareFormat.image => RepaintBoundary(
                    key: _card,
                    child: ShareCard(summary: summary, options: _options),
                  ),
                  ShareFormat.text => Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: SelectableText(
                        ShareRules.text(summary, _options),
                        key: const Key('share-text'),
                      ),
                    ),
                  ),
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (summary.hasNote)
            SwitchListTile(
              key: const Key('share-show-note'),
              title: const Text('Incluir el concepto'),
              value: _options.showNote,
              onChanged: (v) =>
                  setState(() => _options = _options.copyWith(showNote: v)),
            ),
          if (summary.hasNames)
            SwitchListTile(
              key: const Key('share-show-names'),
              title: const Text('Incluir los nombres'),
              subtitle: Text(
                summary is DebtShare
                    ? 'Si no, se ve "la otra persona".'
                    : 'Si no, se ve "Persona 1", "Persona 2"…',
              ),
              value: _options.showNames,
              onChanged: (v) =>
                  setState(() => _options = _options.copyWith(showNames: v)),
            ),
          if (attachments.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Text('Comprobantes', style: theme.textTheme.labelLarge),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 0),
              child: Text(
                'No se envían si no los marcas. Van tal como los guardaste, '
                'con lo que tengan.',
                style: theme.textTheme.bodySmall,
              ),
            ),
            for (final a in attachments)
              CheckboxListTile(
                key: Key('share-attachment-${a.id}'),
                title: Text(a.originalName, overflow: TextOverflow.ellipsis),
                value: _included.contains(a.id),
                onChanged: (v) => setState(
                  () =>
                      v ?? false ? _included.add(a.id) : _included.remove(a.id),
                ),
              ),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: FilledButton.icon(
              key: const Key('share-send'),
              onPressed: _sending ? null : () => unawaited(_share(attachments)),
              icon: const Icon(Icons.share_outlined),
              label: const Text('Compartir'),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              'Hoymoni no agrega saldos de cuentas, bancos ni datos de '
              'tarjetas, y no recibe copia de lo que compartes.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// La imagen "Resumen Hoymoni": siempre en los colores claros de la marca y
/// con el texto a tamaño fijo, para que se vea igual en cualquier teléfono.
class ShareCard extends StatelessWidget {
  const ShareCard({required this.summary, required this.options, super.key});

  final ShareSummary summary;
  final ShareOptions options;

  @override
  Widget build(BuildContext context) {
    final content = summary.content(options);
    final theme = AppTheme.light();
    final text = theme.textTheme;
    final main = content.rows.last;
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
      child: Theme(
        data: theme,
        child: DefaultTextStyle(
          style: text.bodyMedium!.copyWith(color: ShareCardPalette.ink),
          child: ClipRRect(
            key: const Key('share-card'),
            borderRadius: BorderRadius.circular(24),
            child: ColoredBox(
              color: ShareCardPalette.paper,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Header(heading: content.heading),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final r in content.rows.take(
                          content.rows.length - 1,
                        ))
                          _Row(r),
                        const Divider(color: ShareCardPalette.line, height: 20),
                        Text(
                          main.label,
                          style: text.labelLarge?.copyWith(
                            color: ShareCardPalette.inkSoft,
                          ),
                        ),
                        Text(
                          main.value,
                          style: text.headlineMedium?.copyWith(
                            color: ShareCardPalette.highlight,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (content.listTitle case final title?) ...[
                          const Divider(
                            color: ShareCardPalette.line,
                            height: 24,
                          ),
                          Text(
                            title,
                            style: text.labelLarge?.copyWith(
                              color: ShareCardPalette.inkSoft,
                            ),
                          ),
                          const SizedBox(height: 4),
                          for (final r in content.list) _Row(r),
                        ],
                        const SizedBox(height: 12),
                      ],
                    ),
                  ),
                  ColoredBox(
                    color: ShareCardPalette.footer,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      child: Text(
                        ShareRules.legend,
                        textAlign: TextAlign.center,
                        style: text.bodySmall?.copyWith(
                          color: ShareCardPalette.inkSoft,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.heading});

  final String heading;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [ShareCardPalette.headerStart, ShareCardPalette.headerEnd],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 20, 16),
        child: Row(
          children: [
            DecoratedBox(
              decoration: BoxDecoration(
                color: ShareCardPalette.logoBack,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Padding(
                padding: const EdgeInsets.all(6),
                child: Image.asset(
                  'assets/brand/logo.png',
                  width: 30,
                  height: 30,
                  excludeFromSemantics: true,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ShareRules.title,
                    style: text.titleMedium?.copyWith(
                      color: ShareCardPalette.onHeader,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    heading,
                    style: text.bodyMedium?.copyWith(
                      color: ShareCardPalette.onHeaderSoft,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row(this.row);

  final ShareRow row;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            row.label,
            style: const TextStyle(color: ShareCardPalette.inkSoft),
          ),
        ),
        const SizedBox(width: 12),
        Flexible(
          flex: 2,
          child: Text(
            row.value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}
