import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/avatar_moments.dart';
import '../../../app/di.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/capture_colors.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money_formatter.dart';
import '../../../domain/capture/capture.dart';
import '../../../domain/capture/capture_inbox.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../capture_ai.dart';
import '../capture_providers.dart';
import 'auto_capture_page.dart';
import 'capture_actions.dart';
import 'capture_widgets.dart';
import 'inbox_cleared_avatar.dart';
import 'recurring_match_sheet.dart';

/// Bandeja "Movimientos detectados": lo que llegó por SMS, Google Wallet o
/// pegado a mano, a la espera de que el usuario lo confirme.
class DetectedPage extends ConsumerStatefulWidget {
  const DetectedPage({this.focusId, super.key});

  /// El pendiente que hay que mostrar al abrir (el del aviso que se tocó).
  final String? focusId;

  @override
  ConsumerState<DetectedPage> createState() => _DetectedPageState();
}

class _DetectedPageState extends ConsumerState<DetectedPage> {
  final _focus = GlobalKey();
  late String? _toShow = widget.focusId;

  /// La bandeja se acaba de vaciar en esta visita: el avatar celebra (D81).
  /// Borrar todo de una vez no cuenta como haberla revisado.
  bool _cleared = false;
  bool _hadItems = false;
  bool _erasing = false;

  void _noticeCleared(List<InboxItem> items) {
    if (items.isNotEmpty) {
      _cleared = _erasing = false;
    } else if (_hadItems) {
      _cleared = !_erasing;
    }
    _hadItems = items.isNotEmpty;
  }

  @override
  void didUpdateWidget(DetectedPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusId != oldWidget.focusId) _toShow = widget.focusId;
  }

  /// Baja hasta el pendiente en cuanto esté en la lista, una sola vez.
  void _showFocused(List<InboxItem> items) {
    if (_toShow == null || items.every((i) => i.transaction.id != _toShow)) {
      return;
    }
    _toShow = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _focus.currentContext;
      if (target == null || !target.mounted) return;
      unawaited(Scrollable.ensureVisible(target, duration: AppMotion.duration));
    });
  }

  @override
  void initState() {
    super.initState();
    unawaited(
      ref
          .read(captureSettingsRepositoryProvider)
          .markInboxOpened(ref.read(clockProvider).now()),
    );
    // Lo que no se entendió, o no tiene categoría.
    ref.listenManual(captureInboxProvider, (_, items) {
      unawaited(ref.read(captureAiProvider).review(items));
      // Ya se vieron aquí: en Inicio, el avatar no los anuncia.
      ref
          .read(announcedCapturesProvider)
          .addAll(items.map((i) => i.transaction.id));
    }, fireImmediately: true);
  }

  Future<void> _deleteAll() async {
    final ok = await confirmAction(
      context,
      title: '¿Borrar lo no confirmado?',
      message:
          'Se borrarán todos los movimientos detectados que no has '
          'confirmado, también los descartados. Lo que ya registraste no '
          'cambia.',
      confirmLabel: 'Borrar',
      destructive: true,
    );
    if (!ok) return;
    _erasing = true;
    try {
      await ref.read(detectedRepositoryProvider).deleteUnconfirmed();
    } on Object catch (e) {
      _erasing = false;
      if (mounted) showErrorSnack(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = CaptureColors.of(context);
    final theme = Theme.of(context);
    final items = ref.watch(captureInboxProvider);
    _showFocused(items);
    _noticeCleared(items);
    final sure = [
      for (final i in items)
        if (i.isSure) i,
    ];
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        title: const Text('Movimientos detectados'),
        actions: [
          PopupMenuButton<VoidCallback>(
            onSelected: (action) => action(),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: () => unawaited(_showDiscarded(context)),
                child: const Text('Ver descartados'),
              ),
              PopupMenuItem(
                value: () => unawaited(_deleteAll()),
                child: const Text('Borrar lo no confirmado'),
              ),
            ],
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: colors.accent,
        foregroundColor: colors.onAccent,
        onPressed: () => unawaited(showPasteMessage(context)),
        icon: const Icon(Icons.content_paste),
        label: const Text('Pegar mensaje'),
      ),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 96)),
        children: [
          _HowItWorks(startsOpen: items.isEmpty),
          const SizedBox(height: 12),
          CaptureContainer(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
                              child: Text(
                                items.isEmpty
                                    ? 'Nada por revisar'
                                    : 'Por revisar',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  color: colors.textStrong,
                                ),
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              child: Text(
                                items.isEmpty
                                    ? 'Cuando detectemos un pago aparecerá '
                                          'aquí.'
                                    : 'Nada de esto cuenta en tus saldos '
                                          'hasta que lo confirmes.',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: colors.textSoft,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (_cleared) const InboxClearedAvatar(),
                    ],
                  ),
                  if (sure.length > 1)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: CaptureButton(
                        label: 'Confirmar los ${sure.length} más seguros',
                        icon: Icons.done_all,
                        onPressed: () =>
                            unawaited(confirmSeveral(context, ref, sure)),
                      ),
                    ),
                  for (final item in items) ...[
                    const SizedBox(height: 10),
                    if (item.transaction.id == widget.focusId)
                      _DetectedCard(item, highlighted: true, key: _focus)
                    else
                      _DetectedCard(item, key: ValueKey(item.transaction.id)),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// De dónde salen los movimientos, en pocas palabras: para dar confianza.
class _HowItWorks extends ConsumerStatefulWidget {
  const _HowItWorks({required this.startsOpen});

  /// Con movimientos por revisar empieza cerrado, para no taparlos.
  final bool startsOpen;

  @override
  ConsumerState<_HowItWorks> createState() => _HowItWorksState();
}

class _HowItWorksState extends ConsumerState<_HowItWorks> {
  /// Lo que eligió el usuario.
  bool? _isOpen;

  @override
  Widget build(BuildContext context) {
    final colors = CaptureColors.of(context);
    final theme = Theme.of(context);
    final supported = ref.watch(captureBridgeProvider).isSupported;
    final prefs = ref.watch(capturePreferencesProvider).value;
    final allowed = ref.watch(captureMissingProvider).isEmpty;
    final stopped =
        ref.watch(captureBlockProvider).value == CaptureBlock.disconnected;
    final isOpen = _isOpen ?? widget.startsOpen;
    final state = switch (prefs) {
      null => '',
      _ when !prefs.isEnabled => ' (apagada)',
      _ when !allowed => ' (falta el permiso)',
      _ when stopped => ' (detenida)',
      _ => ' (encendida)',
    };
    return CaptureContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            button: true,
            expanded: isOpen,
            child: InkWell(
              key: const Key('capture-how'),
              onTap: () => setState(() => _isOpen = !isOpen),
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '¿Cómo llegan aquí?',
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: colors.textStrong,
                        ),
                      ),
                    ),
                    Icon(
                      isOpen ? Icons.expand_less : Icons.expand_more,
                      color: colors.accent,
                    ),
                  ],
                ),
              ),
            ),
          ),
          if (isOpen)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (supported)
                    _HowLine(
                      icon: Icons.bolt_outlined,
                      title: 'Automática$state',
                      text:
                          'cuando tu banco o Google Wallet te avisan de un '
                          'pago, leemos ese aviso.',
                    ),
                  _HowLine(
                    icon: Icons.content_paste,
                    title: 'Manual',
                    text: supported
                        ? 'si prefieres, pega tú el mensaje.'
                        : 'pega el mensaje de tu banco.',
                  ),
                  const _HowLine(
                    icon: Icons.lock_outline,
                    title: 'Privada',
                    text:
                        'no entramos a tus cuentas, todo queda en tu '
                        'teléfono y nada se registra sin que lo confirmes.',
                  ),
                ],
              ),
            ),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 8),
            child: _CaptureStatus(),
          ),
        ],
      ),
    );
  }
}

class _HowLine extends StatelessWidget {
  const _HowLine({required this.icon, required this.title, required this.text});

  final IconData icon;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = CaptureColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: colors.accent),
          const SizedBox(width: 12),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$title: ',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: text),
                ],
              ),
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: colors.textSoft),
            ),
          ),
        ],
      ),
    );
  }
}

/// Invita a encender la captura, o avisa que se quitó el permiso o que el
/// teléfono la detiene.
class _CaptureStatus extends ConsumerWidget {
  const _CaptureStatus();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(capturePreferencesProvider).value;
    final supported = ref.watch(captureBridgeProvider).isSupported;
    if (prefs == null || !supported) return const SizedBox.shrink();
    final needs = ref.watch(captureMissingProvider);
    final missing = needs.isNotEmpty;
    final block = missing ? null : ref.watch(captureBlockProvider).value;
    if (prefs.isEnabled && !missing && block == null) {
      return const SizedBox.shrink();
    }
    final warning = missing
        ? 'La captura automática está encendida, pero le falta el permiso.'
        : block?.message;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (warning != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: _Warning(warning),
          ),
        TextButton.icon(
          onPressed: () => unawaited(
            missing
                ? fixMissing(context, needs)
                : block != null
                ? fixCaptureBlock(context, ref, block)
                : Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => const AutoCapturePage(),
                    ),
                  ),
          ),
          icon: const Icon(Icons.bolt_outlined, size: 18),
          label: Text(
            missing
                ? 'Dar el permiso'
                : block?.action ?? 'Activar la automática',
          ),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}

/// "Hoy, 20:15".
String _when(BuildContext context, WidgetRef ref, DateTime at) {
  final day = DateLabels.short(LocalDate.fromDateTime(at), today: ref.today);
  final time =
      '${at.hour.toString().padLeft(2, '0')}:'
      '${at.minute.toString().padLeft(2, '0')}';
  return '$day, $time';
}

/// "Almuerzo, ayer, $45.900".
String _describe(TransactionView t, WidgetRef ref) => [
  t.description ?? t.categoryName ?? t.type.label,
  DateLabels.short(t.date, today: ref.today).toLowerCase(),
  MoneyFormatter.format(t.amount),
].join(', ');

class _DetectedCard extends ConsumerWidget {
  const _DetectedCard(this.item, {this.highlighted = false, super.key});

  final InboxItem item;

  /// Con borde violeta: es el del aviso que se tocó.
  final bool highlighted;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final t = item.transaction;
    final suggested = item.suggestion;
    final ready = suggested.draft != null;
    final soft = theme.textTheme.bodyMedium?.copyWith(
      color: theme.colorScheme.onSurfaceVariant,
    );
    final hasCategory =
        t.type == DetectedType.expense || t.type == DetectedType.income;
    final destination = suggested.draft is TransferDraft ? ' → Efectivo' : '';
    final account = suggested.account;
    final income = t.type == DetectedType.income;
    final recurring = {for (final m in item.matches) m.rule.title}.join(' o ');

    return DecoratedBox(
      decoration: ShapeDecoration(
        color: theme.colorScheme.surface,
        shape: highlighted
            ? RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadii.card),
                side: BorderSide(
                  color: CaptureColors.of(context).accent,
                  width: 2,
                ),
              )
            : theme.cardTheme.shape ?? const RoundedRectangleBorder(),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                for (final s in t.sources) CaptureSourceTag(s),
                Text(
                  'Confianza ${t.confidence.label.toLowerCase()}',
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            // Con letra grande el importe baja de renglón.
            SizedBox(
              width: double.infinity,
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                spacing: 12,
                children: [
                  Text(
                    t.merchant ?? t.type.label,
                    style: theme.textTheme.titleMedium,
                  ),
                  if (t.amount case final amount?)
                    MoneyText(
                      t.type == DetectedType.expense ? -amount : amount,
                      tone: hasCategory ? MoneyTone.signed : MoneyTone.neutral,
                      showPlus: t.type == DetectedType.income,
                      style: theme.textTheme.titleLarge,
                    ),
                ],
              ),
            ),
            Text(
              '${t.type.label} · ${_when(context, ref, t.occurredAt)}',
              style: soft,
            ),
            const SizedBox(height: 8),
            _Detail(
              icon: Icons.account_balance_wallet_outlined,
              text: account == null
                  ? t.last4 == null
                        ? 'Cuenta sin asignar'
                        : 'Cuenta sin asignar · termina en ${t.last4}'
                  : '${suggested.debitCard?.label ?? account.name}'
                        '$destination',
            ),
            if (hasCategory)
              _Detail(
                icon: Icons.category_outlined,
                text: switch (suggested.category) {
                  null => 'Sin categoría',
                  final c => '${c.emoji} ${c.name}',
                },
              ),
            if (t.amount == null)
              const _Warning(
                'No pudimos leer el importe: complétalo antes de '
                'confirmar.',
              )
            else if (t.confidence == CaptureConfidence.low)
              const _Warning('No lo leímos bien: revísalo antes de confirmar.'),
            if (item.paid case final paid?)
              _Warning(
                'Ya registraste este recurrente: '
                '${_describe(paid.recorded!, ref)}. Podría ser un duplicado.',
              )
            else if (item.duplicate == null && item.matches.isNotEmpty)
              _Warning(
                item.matches.length > 1
                    ? 'Este ${income ? 'ingreso' : 'cobro'} podría ser uno de '
                          'tus recurrentes: $recurring.'
                    : 'Este ${income ? 'ingreso' : 'cobro'} parece ser tu '
                          '${income ? 'ingreso' : 'pago'} recurrente '
                          '$recurring programado para el '
                          '${shortDay(item.matches.single.date)}. '
                          '¿Es el mismo?',
                strong: recurring,
              ),
            if (item.duplicate case final known?)
              _Warning(
                'Ya tienes un ${t.type.label.toLowerCase()} parecido '
                'registrado: ${_describe(known, ref)}.',
              ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              // Primero hay que decir si es el mismo, para no repetirlo.
              children: item.duplicate != null || item.paid != null
                  ? [
                      OutlinedButton(
                        onPressed: () =>
                            unawaited(discardDetected(context, ref, item)),
                        child: const Text('Es el mismo'),
                      ),
                      OutlinedButton(
                        onPressed: () => unawaited(
                          item.paid == null
                              ? keepDetected(context, ref, item)
                              : unlinkDetected(context, ref, item),
                        ),
                        child: const Text('Es otro'),
                      ),
                    ]
                  : item.matches.isNotEmpty
                  ? [
                      CaptureButton(
                        label: item.matches.length > 1
                            ? 'Elegir cuál'
                            : 'Sí, es el mismo',
                        onPressed: () =>
                            unawaited(linkDetected(context, ref, item)),
                      ),
                      OutlinedButton(
                        onPressed: () =>
                            unawaited(unlinkDetected(context, ref, item)),
                        child: Text(
                          item.matches.length > 1
                              ? 'Ninguno'
                              : 'No, es otro ${income ? 'ingreso' : 'gasto'}',
                        ),
                      ),
                    ]
                  : [
                      CaptureButton(
                        label: ready ? 'Confirmar' : 'Completar',
                        onPressed: () =>
                            unawaited(confirmDetected(context, ref, item)),
                      ),
                      if (ready)
                        OutlinedButton(
                          onPressed: () =>
                              unawaited(reviewDetected(context, ref, item)),
                          child: const Text('Editar'),
                        ),
                      if (t.confidence == CaptureConfidence.low &&
                          t.maskedSnippet != null)
                        TextButton.icon(
                          onPressed: () =>
                              unawaited(teachDetected(context, ref, item)),
                          icon: const Icon(Icons.school_outlined, size: 18),
                          label: const Text('Enseñar formato'),
                        ),
                      IconButton(
                        tooltip: 'Descartar',
                        onPressed: () =>
                            unawaited(discardDetected(context, ref, item)),
                        icon: const Icon(Icons.delete_outline),
                      ),
                    ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Detail extends StatelessWidget {
  const _Detail({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 4),
    child: Row(
      children: [
        Icon(
          icon,
          size: 18,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 8),
        Expanded(child: EmojiText(text)),
      ],
    ),
  );
}

/// Aviso: con el color de advertencia de siempre, no en violeta.
class _Warning extends StatelessWidget {
  const _Warning(this.text, {this.strong});

  final String text;

  /// Parte de [text] que va en negrita.
  final String? strong;

  @override
  Widget build(BuildContext context) {
    final color = FinanceColors.of(context).warning;
    final bold = strong ?? '';
    final at = bold.isEmpty ? -1 : text.indexOf(bold);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, size: 18, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: at < 0
                ? Text(text, style: TextStyle(color: color))
                : Text.rich(
                    TextSpan(
                      style: TextStyle(color: color),
                      children: [
                        TextSpan(text: text.substring(0, at)),
                        TextSpan(
                          text: bold,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        TextSpan(text: text.substring(at + bold.length)),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

Future<void> _showDiscarded(BuildContext context) => showSoftSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  builder: (_) => const _DiscardedSheet(),
);

class _DiscardedSheet extends ConsumerWidget {
  const _DiscardedSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final items = ref.watch(discardedCapturesProvider).value ?? const [];
    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 24),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text('Descartados', style: theme.textTheme.titleLarge),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
          child: Text(
            items.isEmpty
                ? 'No has descartado ninguno en los últimos 30 días.'
                : 'Se borran solos a los 30 días.',
            style: theme.textTheme.bodyMedium,
          ),
        ),
        for (final t in items)
          ListTile(
            title: Text(t.merchant ?? t.type.label),
            subtitle: Text(_when(context, ref, t.occurredAt)),
            leading: t.amount == null ? null : MoneyText(t.amount!),
            trailing: TextButton(
              onPressed: () async {
                try {
                  await ref.read(detectedRepositoryProvider).restore(t.id);
                } on Object catch (e) {
                  if (context.mounted) showErrorSnack(context, e);
                }
              },
              child: const Text('Restaurar'),
            ),
          ),
      ],
    );
  }
}
