import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/capture_colors.dart';
import '../../../core/ids.dart';
import '../../../core/money/currency.dart';
import '../../../domain/capture/capture.dart';
import '../../../domain/capture/template_teacher.dart';
import '../../../domain/institutions/institution_detector.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import 'capture_widgets.dart';

/// "Enseñar formato" (D66, capa 4): el usuario toca en el mensaje cuál es el
/// valor, el comercio y los 4 dígitos. Al guardar devuelve lo aprendido.
class TeachFormatPage extends ConsumerStatefulWidget {
  const TeachFormatPage({
    required this.text,
    this.type = DetectedType.expense,
    this.sources = const {},
    super.key,
  });

  /// El mensaje. Solo está en memoria, o viene con partes tapadas.
  final String text;
  final DetectedType type;

  /// De dónde llegó. Vacío: de cualquier parte.
  final Set<CaptureSource> sources;

  @override
  ConsumerState<TeachFormatPage> createState() => _TeachFormatPageState();
}

/// Abre "Enseñar formato". `null` si no se guardó.
Future<TaughtFormat?> showTeachFormat(
  BuildContext context, {
  required String text,
  DetectedType type = DetectedType.expense,
  Set<CaptureSource> sources = const {},
}) => Navigator.of(context).push(
  MaterialPageRoute<TaughtFormat>(
    builder: (_) => TeachFormatPage(text: text, type: type, sources: sources),
  ),
);

class _TeachFormatPageState extends ConsumerState<TeachFormatPage> {
  late final List<TextPick> _words = TemplateTeacher.words(widget.text);
  late final _issuer = TextEditingController(text: _knownIssuer());
  late DetectedType _type = widget.type;

  /// Qué dato se está señalando.
  TaughtField _field = TaughtField.amount;

  /// Palabras de cada dato: de la primera a la última.
  final _picked = <TaughtField, ({int first, int last})>{};
  bool _busy = false;

  String _knownIssuer() {
    if (widget.sources.length == 1 &&
        widget.sources.single == CaptureSource.googleWallet) {
      return CaptureSource.googleWallet.label;
    }
    // El banco firma al comienzo: más allá puede estar el comercio (Rappi).
    final start = _words.take(3).lastOrNull?.end ?? 0;
    return detectInstitution(widget.text.substring(0, start)).sure?.name ?? '';
  }

  @override
  void dispose() {
    _issuer.dispose();
    super.dispose();
  }

  TaughtField? _fieldOf(int word) => _picked.entries
      .where((e) => word >= e.value.first && word <= e.value.last)
      .firstOrNull
      ?.key;

  /// Tocar una palabra la marca; la de al lado alarga, y la del borde quita.
  void _tap(int word) => setState(() {
    final owner = _fieldOf(word);
    // Era de otro dato: ahora es de este.
    if (owner != null && owner != _field) _picked.remove(owner);
    final now = _picked[_field];
    if (now == null) {
      _picked[_field] = (first: word, last: word);
    } else if (now.first == word && now.last == word) {
      _picked.remove(_field);
    } else if (word == now.first - 1 || word == now.last + 1) {
      _picked[_field] = (
        first: word < now.first ? word : now.first,
        last: word > now.last ? word : now.last,
      );
    } else if (word == now.last) {
      _picked[_field] = (first: now.first, last: word - 1);
    } else if (word == now.first) {
      _picked[_field] = (first: word + 1, last: now.last);
    } else {
      _picked[_field] = (first: word, last: word);
    }
  });

  TextPick _pick(({int first, int last}) words) =>
      (start: _words[words.first].start, end: _words[words.last].end);

  String? _valueOf(TaughtField field) => switch (_picked[field]) {
    null => null,
    final words => widget.text.substring(_pick(words).start, _pick(words).end),
  };

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      final profile = await ref.read(profileRepositoryProvider).get();
      final taught = TemplateTeacher.teach(
        id: 'propia-${newId()}',
        text: widget.text,
        issuer: _issuer.text,
        type: _type,
        sources: widget.sources,
        main: Currencies.byCode(profile.mainCurrencyCode),
        picks: {
          for (final MapEntry(:key, :value) in _picked.entries)
            key: _pick(value),
        },
      );
      await ref
          .read(captureSettingsRepositoryProvider)
          .saveLearnedTemplate(taught.template);
      if (mounted) Navigator.of(context).pop(taught);
    } on Object catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = CaptureColors.of(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Enseñar formato')),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 32)),
        children: [
          Text(
            'Elige un dato y toca en el mensaje dónde está. La próxima vez '
            'que llegue uno igual, se leerá solo.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final field in TaughtField.values)
                ChoiceChip(
                  key: Key('teach-${field.name}'),
                  label: Text(switch (_valueOf(field)) {
                    null => field.label,
                    final value => '${field.label}: $value',
                  }),
                  avatar: _picked.containsKey(field) && field != _field
                      ? const Icon(Icons.check, size: 18)
                      : null,
                  selected: field == _field,
                  // Violeta: el verde del tema taparía el texto.
                  color: field == _field
                      ? WidgetStatePropertyAll(colors.accent)
                      : null,
                  checkmarkColor: colors.onAccent,
                  labelStyle: field == _field
                      ? TextStyle(color: colors.onAccent)
                      : null,
                  onSelected: (_) => setState(() => _field = field),
                ),
            ],
          ),
          const SizedBox(height: 12),
          CaptureContainer(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Wrap(
                spacing: 2,
                runSpacing: 2,
                children: [
                  for (final (i, word) in _words.indexed)
                    _Word(
                      widget.text.substring(word.start, word.end),
                      key: ValueKey('word-$i'),
                      field: _fieldOf(i),
                      isActive: _fieldOf(i) == _field,
                      onTap: () => _tap(i),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            widget.text.contains('•')
                ? 'Solo el valor es obligatorio. Los saldos y los números '
                      'largos se ven tapados: así se guardó, por seguridad.'
                : 'Solo el valor es obligatorio.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 20),
          DropdownButtonFormField<DetectedType>(
            borderRadius: BorderRadius.circular(AppRadii.field),
            initialValue: _type,
            decoration: const InputDecoration(labelText: 'Qué es'),
            items: [
              for (final t in DetectedType.values)
                DropdownMenuItem(value: t, child: Text(t.label)),
            ],
            onChanged: (t) => setState(() => _type = t ?? _type),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('teach-issuer'),
            controller: _issuer,
            maxLength: 60,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'De qué banco o app es',
              counterText: '',
            ),
          ),
          const SizedBox(height: 24),
          CaptureButton(
            label: 'Guardar formato',
            onPressed: _busy ? null : () => unawaited(_save()),
          ),
        ],
      ),
    );
  }
}

/// Palabra del mensaje que se puede tocar.
class _Word extends StatelessWidget {
  const _Word(
    this.text, {
    required this.field,
    required this.isActive,
    required this.onTap,
    super.key,
  });

  final String text;

  /// De qué dato es parte.
  final TaughtField? field;

  /// Es del dato que se está señalando.
  final bool isActive;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = CaptureColors.of(context);
    final picked = field != null;
    return Semantics(
      button: true,
      selected: picked,
      label: picked ? '$text, ${field!.label}' : text,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: isActive ? colors.accent : Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadii.field),
          side: picked
              ? BorderSide(color: colors.accent, width: 1.5)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            child: Text(
              text,
              style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: isActive ? colors.onAccent : colors.textStrong,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
