import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../domain/cards/card.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/form_fields.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../rates/presentation/terms_fields.dart';

/// Cambia los intereses y la nota de una compra a cuotas ya registrada.
Future<void> showPlanTermsSheet(
  BuildContext context,
  InstallmentPlanView plan,
) => showSoftSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => _PlanTermsSheet(plan),
);

class _PlanTermsSheet extends ConsumerStatefulWidget {
  const _PlanTermsSheet(this.plan);

  final InstallmentPlanView plan;

  @override
  ConsumerState<_PlanTermsSheet> createState() => _PlanTermsSheetState();
}

class _PlanTermsSheetState extends ConsumerState<_PlanTermsSheet> {
  late final _form = TermsForm(widget.plan.terms);
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _form.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(cardRepositoryProvider)
          .updatePlanTerms(widget.plan.id, _form.build());
      if (mounted) Navigator.of(context).pop();
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = errorMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) => SheetForm(
    error: _error,
    footer: SheetActions(
      saveLabel: 'Guardar cambios',
      onSave: () => unawaited(_save()),
      busy: _saving,
    ),
    children: [
      Text(widget.plan.title, style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 16),
      InstallmentTermsFields(
        form: _form,
        installments: [
          for (final i in widget.plan.installments)
            (number: i.number, dueDate: i.dueDate, principal: i.principal),
        ],
        onChanged: () => setState(() {}),
      ),
    ],
  );
}
