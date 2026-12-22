import 'package:material_ui/material_ui.dart';

import '../../../app/theme/soft_transitions.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/institutions/account_look.dart';
import '../../../domain/institutions/country.dart';
import '../../../domain/institutions/institution.dart';
import '../../../domain/institutions/institution_detector.dart';
import '../../../shared/widgets/entity_avatar.dart';

/// Lo elegido: una entidad del catálogo o `institution: null` si fue "Otra
/// entidad". El selector devuelve `null` si se cierra sin elegir.
typedef InstitutionChoice = ({Institution? institution});

/// Propone las entidades de [country] (D96), con un botón para ver las de
/// otro país. Al buscar, mira en todos.
Future<InstitutionChoice?> showInstitutionPicker(
  BuildContext context, {
  String country = Countries.home,
}) => showSoftSheet<InstitutionChoice>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _InstitutionPicker(country: country),
);

class _InstitutionPicker extends StatefulWidget {
  const _InstitutionPicker({required this.country});

  final String country;

  @override
  State<_InstitutionPicker> createState() => _InstitutionPickerState();
}

class _InstitutionPickerState extends State<_InstitutionPicker> {
  String _query = '';
  late Country _country =
      Countries.byCode(widget.country) ?? Countries.byCode(Countries.home)!;

  List<(String, List<Institution>)> get _groups => [
    (
      'Bancos',
      [
        for (final i in Institutions.all)
          if (i.country == _country.code && i.kind == InstitutionKind.bank) i,
      ],
    ),
    (
      'Billeteras',
      [
        for (final i in Institutions.all)
          if (i.country == _country.code && i.kind == InstitutionKind.wallet) i,
      ],
    ),
    (
      'Internacional',
      [
        for (final i in Institutions.all)
          if (i.international) i,
      ],
    ),
    // Al buscar, también las de los demás países.
    if (_query.isNotEmpty)
      (
        'Otros países',
        [
          for (final i in Institutions.all)
            if (!i.international && i.country != _country.code) i,
        ],
      ),
  ];

  bool _matches(Institution i) => [
    normalizeName(i.name),
    ...i.aliases,
    ...i.commonAliases,
  ].any((text) => text.contains(_query));

  Future<void> _pickCountry() async {
    final picked = await showSoftSheet<Country>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: ListView(
          children: [
            for (final c in Countries.all)
              ListTile(
                key: Key('institution-country-${c.code}'),
                leading: ExcludeSemantics(
                  child: Text(c.flag, style: const TextStyle(fontSize: 24)),
                ),
                title: Text(c.name),
                selected: c.code == _country.code,
                trailing: c.code == _country.code
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(context, c),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) setState(() => _country = picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.75,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                key: const Key('institution-search'),
                decoration: const InputDecoration(
                  hintText: 'Buscar banco o billetera',
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (text) =>
                    setState(() => _query = normalizeName(text)),
              ),
            ),
            Align(
              alignment: Alignment.centerLeft,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Semantics(
                  label: 'País: ${_country.name}',
                  hint: 'Toca para ver los bancos de otro país',
                  button: true,
                  excludeSemantics: true,
                  child: ActionChip(
                    key: const Key('institution-country'),
                    avatar: Text(_country.flag),
                    label: Text(_country.name),
                    onPressed: _pickCountry,
                  ),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.only(bottom: 24),
                children: [
                  for (final (title, all) in _groups)
                    if (all.where(_matches).toList() case final found
                        when found.isNotEmpty) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
                        child: Text(
                          title,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.secondary,
                          ),
                        ),
                      ),
                      for (final i in found)
                        ListTile(
                          key: Key('institution-${i.id}'),
                          leading: EntityAvatar(
                            kind: i.kind == InstitutionKind.wallet
                                ? AccountKind.wallet
                                : AccountKind.bank,
                            look: AccountLook(institutionId: i.id),
                            color: i.color,
                          ),
                          title: Text(i.name),
                          subtitle:
                              i.country != _country.code && !i.international
                              ? Text(
                                  [
                                    Countries.byCode(i.country)?.flag,
                                    Countries.byCode(i.country)?.name,
                                  ].nonNulls.join(' '),
                                )
                              : null,
                          onTap: () => Navigator.pop(context, (institution: i)),
                        ),
                    ],
                  const Divider(),
                  ListTile(
                    key: const Key('institution-other'),
                    leading: const EntityAvatar(
                      kind: AccountKind.bank,
                      look: AccountLook(),
                      color: AccountLook.defaultColor,
                    ),
                    title: const Text('Otra entidad'),
                    subtitle: const Text('Escribe el nombre y elige el color'),
                    onTap: () => Navigator.pop(context, (institution: null)),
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
