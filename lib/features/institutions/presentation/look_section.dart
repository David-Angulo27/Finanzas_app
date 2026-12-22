import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/look_palette.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/institutions/institution.dart';
import '../../../shared/widgets/credit_card_face.dart';
import '../../../shared/widgets/entity_avatar.dart';
import '../look_controller.dart';
import 'institution_picker.dart';

/// Parte de los formularios de cuenta y tarjeta donde se elige cómo se ve:
/// vista previa, entidad, franquicia (tarjetas) y color (D63).
class LookSection extends StatefulWidget {
  const LookSection({required this.controller, required this.kind, super.key});

  final LookController controller;
  final AccountKind kind;

  @override
  State<LookSection> createState() => _LookSectionState();
}

class _LookSectionState extends State<LookSection> {
  late final _custom = TextEditingController(
    text: widget.controller.value.customName,
  );

  LookController get _controller => widget.controller;
  bool get _isCash => widget.kind == AccountKind.cash;
  bool get _isCard => widget.kind == AccountKind.creditCard;

  @override
  void dispose() {
    _custom.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    final choice = await showInstitutionPicker(
      context,
      country: _controller.country,
    );
    if (choice == null || !mounted) return;
    if (choice.institution?.country case final country?) {
      _controller.country = country;
    }
    _controller.value = _controller.value.withInstitution(choice.institution);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([_controller, _controller.name]),
    builder: (context, _) {
      final theme = Theme.of(context);
      final draft = _controller.value;
      final typed = _controller.name.text.trim();
      final look = draft.toLook(typed, isCash: _isCash, isCard: _isCard);
      final color = look.color!;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (!_isCash) ...[_entity(theme), const SizedBox(height: 12)],
          if (_isCard)
            CreditCardFace(
              name: typed.isEmpty ? 'Tu tarjeta' : typed,
              look: look,
              color: color,
            )
          else
            Card(
              child: ListTile(
                leading: EntityAvatar(
                  kind: widget.kind,
                  look: look,
                  color: color,
                ),
                title: Text(
                  typed.isNotEmpty
                      ? typed
                      : widget.kind == AccountKind.bankLoan
                      ? 'Tu préstamo'
                      : 'Tu cuenta',
                ),
                subtitle: Text(widget.kind.label),
              ),
            ),
          if (_isCard) ...[
            const SizedBox(height: 16),
            Text('Franquicia', style: theme.textTheme.labelLarge),
            const SizedBox(height: 4),
            Wrap(
              spacing: 8,
              children: [
                for (final n in [...CardNetwork.values, null])
                  ChoiceChip(
                    label: Text(n?.label ?? 'Ninguna'),
                    selected: draft.network == n,
                    onSelected: (_) => _controller.value = draft.withNetwork(n),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 16),
          Text('Color', style: theme.textTheme.labelLarge),
          Wrap(
            children: [
              for (final c in LookColor.values)
                _Swatch(
                  color: c,
                  selected: c == color,
                  onTap: () => _controller.value = draft.withColor(c),
                ),
            ],
          ),
          const SizedBox(height: 8),
        ],
      );
    },
  );

  Widget _entity(ThemeData theme) {
    final draft = _controller.value;
    final found = draft.institution;
    if (_controller.suggestion case final s?) {
      return Wrap(
        spacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('¿Es ${s.name}?', style: theme.textTheme.bodyLarge),
          ActionChip(
            label: const Text('Sí'),
            onPressed: () => _controller.answer(yes: true),
          ),
          ActionChip(
            label: const Text('No'),
            onPressed: () => _controller.answer(yes: false),
          ),
        ],
      );
    }
    final other = found == null && draft.institutionManual;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ActionChip(
          key: const Key('choose-institution'),
          label: Text(
            found != null
                ? '${draft.institutionManual ? 'Entidad' : 'Detectamos'}: '
                      '${found.name} · Cambiar'
                : other
                ? 'Otra entidad · Cambiar'
                : 'Elegir entidad',
          ),
          onPressed: () => unawaited(_choose()),
        ),
        if (other) ...[
          const SizedBox(height: 8),
          TextField(
            controller: _custom,
            maxLength: 60,
            textCapitalization: TextCapitalization.words,
            decoration: const InputDecoration(
              labelText: 'Nombre de la entidad (opcional)',
              counterText: '',
            ),
            onChanged: (text) =>
                _controller.value = _controller.value.withCustomName(text),
          ),
        ],
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({
    required this.color,
    required this.selected,
    required this.onTap,
  });

  final LookColor color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: selected,
    label: 'Color ${color.label}',
    child: InkResponse(
      key: Key('look-color-${color.name}'),
      onTap: onTap,
      radius: 24,
      child: SizedBox.square(
        dimension: 48,
        child: Center(
          child: DecoratedBox(
            decoration: lookDecoration(
              context,
              color,
              radius: const BorderRadius.all(Radius.circular(18)),
            ),
            child: SizedBox.square(
              dimension: 36,
              child: selected
                  ? Icon(Icons.check, size: 20, color: LookPalette.of(color).on)
                  : null,
            ),
          ),
        ),
      ),
    ),
  );
}
