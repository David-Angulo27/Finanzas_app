import 'package:material_ui/material_ui.dart';

import '../../../app/theme/soft_transitions.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/institutions/account_look.dart';
import '../../../domain/institutions/institution.dart';
import '../../../domain/institutions/institution_detector.dart';
import '../../../shared/widgets/entity_avatar.dart';

/// Lo elegido: una entidad del catálogo o `institution: null` si fue "Otra
/// entidad". El selector devuelve `null` si se cierra sin elegir.
typedef InstitutionChoice = ({Institution? institution});

Future<InstitutionChoice?> showInstitutionPicker(BuildContext context) =>
    showSoftSheet<InstitutionChoice>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => const _InstitutionPicker(),
    );

class _InstitutionPicker extends StatefulWidget {
  const _InstitutionPicker();

  @override
  State<_InstitutionPicker> createState() => _InstitutionPickerState();
}

class _InstitutionPickerState extends State<_InstitutionPicker> {
  String _query = '';

  static final _groups = [
    (
      'Bancos',
      [
        for (final i in Institutions.all)
          if (!i.international && i.kind == InstitutionKind.bank) i,
      ],
    ),
    (
      'Billeteras',
      [
        for (final i in Institutions.all)
          if (!i.international && i.kind == InstitutionKind.wallet) i,
      ],
    ),
    (
      'Internacional',
      [
        for (final i in Institutions.all)
          if (i.international) i,
      ],
    ),
  ];

  bool _matches(Institution i) => [
    normalizeName(i.name),
    ...i.aliases,
    ...i.commonAliases,
  ].any((text) => text.contains(_query));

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
                          leading: EntityAvatar(
                            kind: i.kind == InstitutionKind.wallet
                                ? AccountKind.wallet
                                : AccountKind.bank,
                            look: AccountLook(institutionId: i.id),
                            color: i.color,
                          ),
                          title: Text(i.name),
                          onTap: () => Navigator.pop(context, (institution: i)),
                        ),
                    ],
                  const Divider(),
                  ListTile(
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
