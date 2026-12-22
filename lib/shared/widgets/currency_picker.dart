import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/app_shapes.dart';
import '../../app/theme/soft_transitions.dart';
import '../../core/money/currency.dart';

/// "🇨🇴 COP": la bandera es un emoji del teléfono y el lector de pantalla no
/// la lee (dice el nombre de la moneda).
class CurrencyBadge extends StatelessWidget {
  const CurrencyBadge(this.currency, {this.style, super.key});

  final Currency currency;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Semantics(
    label: currency.name,
    excludeSemantics: true,
    child: Text.rich(
      TextSpan(
        children: [
          TextSpan(text: '${currency.flag} '),
          TextSpan(text: currency.code),
        ],
      ),
      style: style,
    ),
  );
}

/// Elegir una moneda (D93): las de siempre primero y luego por región, con
/// buscador. [options] limita las que se ofrecen (por defecto, todas).
Future<String?> showCurrencyPicker(
  BuildContext context, {
  String? selected,
  List<String>? options,
  String title = 'Moneda',
  String? note,
}) => showSoftSheet<String>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _CurrencyPicker(
    selected: selected,
    options: [
      for (final c in Currencies.all)
        if (options == null || options.contains(c.code)) c,
    ],
    title: title,
    note: note,
  ),
);

class _CurrencyPicker extends StatefulWidget {
  const _CurrencyPicker({
    required this.selected,
    required this.options,
    required this.title,
    this.note,
  });

  final String? selected;
  final List<Currency> options;
  final String title;

  /// Una línea bajo el título, si hace falta explicar qué cambia.
  final String? note;

  @override
  State<_CurrencyPicker> createState() => _CurrencyPickerState();
}

class _CurrencyPickerState extends State<_CurrencyPicker> {
  final _search = TextEditingController();

  static const _common = {'COP', 'USD', 'EUR'};

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Sin tildes ni mayúsculas, para buscar "dolar" o "PESO".
  static String _plain(String text) => text
      .toLowerCase()
      .replaceAll('á', 'a')
      .replaceAll('é', 'e')
      .replaceAll('í', 'i')
      .replaceAll('ó', 'o')
      .replaceAll('ú', 'u');

  bool _matches(Currency c) {
    final q = _plain(_search.text.trim());
    return q.isEmpty ||
        _plain(c.name).contains(q) ||
        _plain(c.code).contains(q);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = widget.options.where(_matches).toList();
    final searching = _search.text.trim().isNotEmpty;
    final groups = <(String, List<Currency>)>[
      if (searching)
        ('Resultados', shown)
      else ...[
        (
          'Las de siempre',
          [
            for (final c in shown)
              if (_common.contains(c.code)) c,
          ],
        ),
        for (final region in CurrencyRegion.values)
          (
            region.label,
            [
              for (final c in shown)
                if (c.region == region && !_common.contains(c.code)) c,
            ],
          ),
      ],
    ];
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (context, controller) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(widget.title, style: theme.textTheme.titleLarge),
          ),
          if (widget.note case final note?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(note, style: theme.textTheme.bodyMedium),
            ),
          if (widget.options.length > 6)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: TextField(
                key: const Key('currency-search'),
                controller: _search,
                decoration: const InputDecoration(
                  hintText: 'Buscar por nombre o código',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          Expanded(
            child: shown.isEmpty
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No hay monedas con ese nombre.',
                      textAlign: TextAlign.center,
                    ),
                  )
                : ListView(
                    controller: controller,
                    padding: const EdgeInsets.only(bottom: 24),
                    children: [
                      for (final (label, list) in groups)
                        if (list.isNotEmpty) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                            child: Semantics(
                              header: true,
                              child: Text(
                                label,
                                style: theme.textTheme.labelLarge?.copyWith(
                                  color: theme.colorScheme.secondary,
                                ),
                              ),
                            ),
                          ),
                          for (final c in list) _option(context, c),
                        ],
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _option(BuildContext context, Currency c) {
    final selected = c.code == widget.selected;
    final theme = Theme.of(context);
    return ListTile(
      key: Key('currency-option-${c.code}'),
      selected: selected,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadii.field),
      ),
      leading: ExcludeSemantics(
        child: Text(c.flag, style: const TextStyle(fontSize: 26)),
      ),
      title: Text(c.name),
      subtitle: Text(c.code),
      trailing: selected
          ? Icon(Icons.check, color: theme.colorScheme.primary)
          : null,
      onTap: () => Navigator.of(context).pop(c.code),
    );
  }
}

/// Campo que muestra la moneda elegida y abre [showCurrencyPicker].
class CurrencyPickerField extends StatelessWidget {
  const CurrencyPickerField({
    required this.value,
    required this.onChanged,
    this.label = 'Moneda',
    this.compact = false,
    super.key,
  });

  final String value;
  final ValueChanged<String> onChanged;
  final String label;

  /// Solo bandera y código (por ejemplo, junto al límite de un presupuesto).
  final bool compact;

  Future<void> _pick(BuildContext context) async {
    final code = await showCurrencyPicker(
      context,
      selected: value,
      title: label,
    );
    if (code != null && code != value) onChanged(code);
  }

  @override
  Widget build(BuildContext context) {
    final c = Currencies.byCode(value);
    return Semantics(
      button: true,
      label: '$label: ${c.name}',
      excludeSemantics: true,
      onTap: () => unawaited(_pick(context)),
      child: InkWell(
        borderRadius: BorderRadius.circular(AppRadii.field),
        onTap: () => unawaited(_pick(context)),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: const Icon(Icons.arrow_drop_down),
          ),
          child: compact
              ? CurrencyBadge(c)
              : Text(
                  '${c.flag} ${c.code} — ${c.name}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
        ),
      ),
    );
  }
}
