import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/capture/capture.dart';
import '../../../domain/capture/capture_inbox.dart';
import '../../../domain/capture/capture_text.dart';
import '../../../domain/capture/merchant_catalog.dart';
import '../../../domain/capture/recurring_matcher.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/recurring/recurring.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/sheet_form.dart';
import '../../recurring/presentation/recurring_page.dart';
import '../../transactions/presentation/transaction_editor.dart';
import '../capture_providers.dart';
import 'capture_widgets.dart';
import 'recurring_match_sheet.dart';
import 'teach_format_page.dart';

void _notice(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(
    SnackBar(content: Text(text), duration: const Duration(seconds: 3)),
  );

/// Registra el movimiento tal como se sugirió.
Future<void> confirmDetected(
  BuildContext context,
  WidgetRef ref,
  InboxItem item,
) async {
  final draft = item.suggestion.draft;
  if (draft == null) return reviewDetected(context, ref, item);
  try {
    await ref
        .read(detectedRepositoryProvider)
        .confirm(item.transaction.id, draft, ref.read(clockProvider).now());
    if (!context.mounted) return;
    _notice(
      context,
      '${draft.type.label} registrado: '
      '${MoneyFormatter.format(draft.amount)}',
    );
  } on Object catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
}

/// Abre el registro con lo detectado, para corregirlo antes de confirmar.
Future<void> reviewDetected(
  BuildContext context,
  WidgetRef ref,
  InboxItem item,
) async {
  final t = item.transaction;
  final suggested = item.suggestion;
  final type = switch (t.type) {
    DetectedType.expense => TransactionType.expense,
    DetectedType.income => TransactionType.income,
    DetectedType.withdrawal => TransactionType.transfer,
    DetectedType.cardPayment => TransactionType.cardPayment,
  };
  final isCardPayment = t.type == DetectedType.cardPayment;
  final card = suggested.account?.kind == AccountKind.creditCard
      ? suggested.account
      : null;
  final detected = ref.read(detectedRepositoryProvider);
  final settings = ref.read(captureSettingsRepositoryProvider);
  final now = ref.read(clockProvider).now();
  // Al registrarlo desaparece de la bandeja, y con él su [context].
  final host = Navigator.of(context).context;
  TransactionDraft? saved;

  await showTransactionEditor(
    context,
    initialType: type,
    seed: TransactionSeed(
      amount: t.amount,
      date: LocalDate.fromDateTime(t.occurredAt),
      description: t.merchant,
      accountId: isCardPayment && card != null ? null : suggested.account?.id,
      toAccountId: isCardPayment ? card?.id : null,
      debitCardId: suggested.debitCard?.id,
      categoryId: suggested.category?.id,
    ),
    onRecord: (draft) async {
      final id = await detected.confirm(t.id, draft, now);
      saved = draft;
      return id;
    },
  );

  final key = t.merchantKey;
  if (saved == null || key == null || !host.mounted) return;
  final (accountId, categoryId) = switch (saved!) {
    ExpenseDraft(:final accountId, :final categoryId) ||
    IncomeDraft(:final accountId, :final categoryId) => (accountId, categoryId),
    _ => (null, null),
  };
  if (categoryId == null ||
      (categoryId == suggested.category?.id &&
          accountId == suggested.account?.id)) {
    return;
  }
  final name = t.merchant!;
  final remember = await confirmAction(
    host,
    title: '¿Recordar esto para $name?',
    message:
        'La próxima vez que llegue un movimiento de $name, se sugerirán esta '
        'cuenta y esta categoría. Igual podrás cambiarlas.',
    confirmLabel: 'Recordar',
  );
  if (!remember) return;
  try {
    await settings.saveMerchantRule(
      MerchantRule(
        merchantKey: key,
        name: name,
        categoryId: categoryId,
        accountId: accountId,
      ),
    );
  } on Object catch (e) {
    if (host.mounted) showErrorSnack(host, e);
  }
}

/// "Es otro": no es lo que ya había registrado.
Future<void> keepDetected(
  BuildContext context,
  WidgetRef ref,
  InboxItem item,
) async {
  try {
    await ref
        .read(detectedRepositoryProvider)
        .dismissDuplicate(item.transaction.id);
  } on Object catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
}

/// "Sí, es el mismo": registra el pago del recurrente, una sola vez.
Future<void> linkDetected(
  BuildContext context,
  WidgetRef ref,
  InboxItem item,
) async {
  final t = item.transaction;
  final choice = await chooseRecurring(context, item);
  if (choice == null || !context.mounted) return;
  final match = choice.match;
  final rule = match.rule;

  if (match.earlierPending > 0) {
    final review = await confirmAction(
      context,
      title: 'Hay un pago anterior por confirmar',
      message:
          'Antes de este, ${rule.title} estaba programado para el '
          '${shortDay(rule.nextDate)}. Regístralo u omítelo primero.',
      confirmLabel: 'Revisarlo',
    );
    if (review && context.mounted) {
      await showConfirmOccurrence(
        context,
        PendingOccurrence(rule: rule, date: rule.nextDate),
      );
    }
    return;
  }

  final suggested = item.suggestion;
  var account = RecurringMatcher.payingAccount(t, suggested.account);
  // Un recurrente en dólares que se paga desde una cuenta en pesos se queda
  // en ella.
  if (account?.currencyCode != rule.amount.currencyCode) account = null;
  final detected = ref.read(detectedRepositoryProvider);
  final settings = ref.read(captureSettingsRepositoryProvider);
  final now = ref.read(clockProvider).now();
  // Al registrarlo desaparece de la bandeja, y con él su [context].
  final host = Navigator.of(context).context;
  try {
    await detected.linkToRecurring(
      t.id,
      ruleId: rule.id,
      occurrence: match.date,
      amount: choice.amount,
      date: LocalDate.fromDateTime(t.occurredAt),
      now: now,
      accountId: account?.id,
      debitCardId: account == null ? null : suggested.debitCard?.id,
    );
    if (!host.mounted) return;
    _notice(
      context.mounted ? context : host,
      '${rule.title} registrado: ${MoneyFormatter.format(choice.amount)}',
    );
    final name = t.merchant;
    if (match.sameName || name == null || t.merchantKey == null) return;
    final remember = await confirmAction(
      host,
      title: '¿Recordar que "$name" es ${rule.title}?',
      message:
          'La próxima vez que llegue con ese nombre, se reconocerá como '
          '${rule.title}.',
      confirmLabel: 'Recordar',
    );
    if (remember) await settings.saveRecurringAlias(rule.id, name);
  } on Object catch (e) {
    if (host.mounted) showErrorSnack(host, e);
  }
}

/// "No, es otro": no es ninguno de los recurrentes sugeridos.
Future<void> unlinkDetected(
  BuildContext context,
  WidgetRef ref,
  InboxItem item,
) async {
  final repo = ref.read(detectedRepositoryProvider);
  final id = item.transaction.id;
  final paid = item.paid;
  try {
    await repo.dismissRecurring(id, {
      ?paid?.rule.id,
      for (final m in item.matches) m.rule.id,
    });
    // Ya dijo que no es ese pago: no se pregunta otra vez por él.
    if (paid != null) await repo.dismissDuplicate(id);
  } on Object catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
}

Future<void> discardDetected(
  BuildContext context,
  WidgetRef ref,
  InboxItem item,
) async {
  final repo = ref.read(detectedRepositoryProvider);
  final messenger = ScaffoldMessenger.of(context);
  try {
    await repo.discard(item.transaction.id, ref.read(clockProvider).now());
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: const Text('Movimiento descartado'),
          action: SnackBarAction(
            label: 'Deshacer',
            onPressed: () => unawaited(repo.restore(item.transaction.id)),
          ),
          persist: false,
        ),
      );
  } on Object catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
}

/// "Enseñar formato": con lo que se señale, se completa este y se leen solos
/// los siguientes.
Future<void> teachDetected(
  BuildContext context,
  WidgetRef ref,
  InboxItem item,
) async {
  final t = item.transaction;
  final detected = ref.read(detectedRepositoryProvider);
  // Al completarlo cambia en la bandeja, y con él su [context].
  final host = Navigator.of(context).context;
  final taught = await showTeachFormat(
    context,
    text: t.maskedSnippet!,
    type: t.type,
    sources: {
      for (final s in t.sources)
        if (s != CaptureSource.manual) s,
    },
  );
  if (taught == null) return;
  try {
    await detected.improve(t.id, (
      type: taught.template.type,
      amount: taught.amount,
      merchant: taught.merchant,
      last4: taught.last4,
      layer: ExtractionLayer.learned,
      templateId: taught.template.id,
    ));
    if (host.mounted) {
      _notice(
        context.mounted ? context : host,
        'Listo: el próximo se leerá solo',
      );
    }
  } on Object catch (e) {
    if (host.mounted) showErrorSnack(host, e);
  }
}

/// Registra de una vez los de confianza alta, tras mostrar el resumen.
Future<void> confirmSeveral(
  BuildContext context,
  WidgetRef ref,
  List<InboxItem> items,
) async {
  final ok = await showSoftDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text('¿Registrar ${items.length} movimientos?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final item in items) ...[
              Text(
                '${item.transaction.merchant ?? item.transaction.type.label}'
                ' · ${MoneyFormatter.format(item.suggestion.draft!.amount)}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              Text(
                [
                  item.suggestion.draft!.type.label,
                  item.suggestion.account!.name,
                  ?item.suggestion.category?.name,
                ].join(' · '),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        CaptureButton(
          label: 'Registrar',
          onPressed: () => Navigator.of(context).pop(true),
        ),
      ],
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    await ref.read(detectedRepositoryProvider).confirmAll({
      for (final i in items) i.transaction.id: i.suggestion.draft!,
    }, ref.read(clockProvider).now());
    if (context.mounted) {
      _notice(context, '${items.length} movimientos registrados');
    }
  } on Object catch (e) {
    if (context.mounted) showErrorSnack(context, e);
  }
}

/// "Pegar mensaje": lee un SMS copiado o compartido desde otra app.
Future<void> showPasteMessage(BuildContext context, {String? text}) async {
  await showSoftSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (_) => _PasteSheet(initial: text),
  );
}

class _PasteSheet extends ConsumerStatefulWidget {
  const _PasteSheet({this.initial});

  final String? initial;

  @override
  ConsumerState<_PasteSheet> createState() => _PasteSheetState();
}

class _PasteSheetState extends ConsumerState<_PasteSheet> {
  late final _text = TextEditingController(text: widget.initial);
  String? _error;
  bool _busy = false;

  /// No se entendió: se puede enseñar.
  bool _canTeach = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _teach() async {
    final taught = await showTeachFormat(
      context,
      text: CaptureText.clean(_text.text),
    );
    if (taught != null && mounted) await _read();
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    setState(() {
      _text.text = data?.text ?? '';
      _error = _text.text.isEmpty ? 'No hay texto copiado.' : null;
    });
  }

  Future<void> _read() async {
    if (_text.text.trim().isEmpty) {
      setState(() => _error = 'Pega primero el mensaje.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _canTeach = false;
    });
    String? problem;
    var canTeach = false;
    try {
      final result = await ref.read(captureIntakeProvider).paste(_text.text);
      canTeach = result == CaptureResult.notATransaction;
      problem = switch (result) {
        CaptureResult.added => null,
        CaptureResult.alreadyThere =>
          'Ese pago ya se había detectado: no se repitió.',
        CaptureResult.sensitive =>
          'Parece un código, una clave o un pago rechazado: no se guardó '
              'nada.',
        CaptureResult.notATransaction =>
          'No encontramos un movimiento de dinero en ese mensaje.',
      };
    } on Object catch (e) {
      problem = errorMessage(e);
    }
    if (!mounted) return;
    if (problem == null) return Navigator.of(context).pop();
    setState(() {
      _busy = false;
      _error = problem;
      _canTeach = canTeach;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SheetForm(
      error: _error,
      footer: CaptureButton(
        label: 'Leer mensaje',
        onPressed: _busy ? null : () => unawaited(_read()),
      ),
      children: [
        Text('Pegar un mensaje', style: theme.textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(
          'Copia el SMS de tu banco y pégalo aquí. Se lee en tu teléfono y el '
          'texto no se guarda.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('capture-text'),
          controller: _text,
          minLines: 4,
          maxLines: 8,
          maxLength: CaptureText.maxLength,
          // Ya es otro mensaje.
          onChanged: (_) {
            if (_canTeach) setState(() => _canTeach = false);
          },
          decoration: const InputDecoration(
            labelText: 'Mensaje',
            counterText: '',
          ),
        ),
        const SizedBox(height: 4),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _busy ? null : () => unawaited(_paste()),
            icon: const Icon(Icons.content_paste, size: 18),
            label: const Text('Pegar lo copiado'),
          ),
        ),
        if (_canTeach)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => unawaited(_teach()),
              icon: const Icon(Icons.school_outlined, size: 18),
              label: const Text('Enseñar formato'),
            ),
          ),
      ],
    );
  }
}
