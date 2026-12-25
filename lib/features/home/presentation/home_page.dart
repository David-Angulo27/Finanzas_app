import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_lock.dart';
import '../../../app/di.dart';
import '../../../app/drive_backup.dart';
import '../../../app/hidden_amounts.dart';
import '../../../app/home_entrance.dart';
import '../../../app/router.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../app/theme/app_typography.dart';
import '../../../app/theme/finance_colors.dart';
import '../../../core/date_labels.dart';
import '../../../core/local_date.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../core/year_month.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/backup/backup_reminder.dart';
import '../../../domain/backup/drive_backup.dart';
import '../../../domain/budgets/budget.dart';
import '../../../domain/debts/debt.dart';
import '../../../domain/ledger/balance_calculator.dart';
import '../../../domain/ledger/transaction.dart';
import '../../../domain/loans/loan.dart';
import '../../../domain/reports/reports.dart';
import '../../../shared/widgets/chart_card.dart';
import '../../../shared/widgets/charts.dart';
import '../../../shared/widgets/credit_card_face.dart';
import '../../../shared/widgets/emoji_view.dart';
import '../../../shared/widgets/entity_avatar.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/large_text.dart';
import '../../../shared/widgets/list_divider.dart';
import '../../../shared/widgets/money_text.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../../shared/widgets/pressable.dart';
import '../../achievements/presentation/achievements_home_card.dart';
import '../../budgets/presentation/budgets_page.dart';
import '../../capture/presentation/inbox_card.dart';
import '../../debts/presentation/people_page.dart';
import '../../loans/presentation/loan_detail_page.dart';
import '../../loans/presentation/loan_editor.dart';
import '../../notifications/presentation/notification_bell.dart';
import '../../profile/presentation/avatar_view.dart';
import '../../recurring/presentation/recurring_page.dart';
import '../../transactions/presentation/transaction_actions.dart';
import '../../transactions/presentation/transaction_editor.dart';
import '../../transactions/presentation/transaction_tile.dart';
import 'home_greeting.dart';
import 'main_currency_pill.dart';
import 'setup_pending_card.dart';
import 'spending_wheel.dart';
import 'trend_arrow.dart';

/// Inicio de Hoymoni: dinero disponible y deuda SIEMPRE por separado,
/// accesos rápidos, gastos del mes, cuentas con su saldo y últimos
/// movimientos.
class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).value;
    final name = profile?.displayName;
    final mainCurrency = profile?.mainCurrencyCode ?? 'COP';
    final totals = ref.watch(totalsProvider).value ?? const [];
    final balances = ref.watch(accountBalancesProvider).value ?? const [];
    final allTxs = ref.watch(transactionsProvider).value ?? const [];
    final recent = allTxs.take(5).toList();
    // Las tarjetas van en su propia sección: no son dinero disponible. Las
    // deudas con personas, en "Personas y deudas".
    final active = balances
        .where(
          (b) =>
              !b.account.isArchived &&
              b.account.kind != AccountKind.creditCard &&
              !b.account.kind.isInternal,
        )
        .toList();
    final cards = (ref.watch(cardsProvider).value ?? const [])
        .where((c) => !c.account.isArchived)
        .toList();
    final loans = (ref.watch(loansProvider).value ?? const <Loan>[])
        .where((l) => !l.account.isArchived && !l.isPaidOff)
        .toList();
    // Grupos que se muestran: los que tienen alguna cuenta en la moneda
    // principal (aunque su saldo sea cero) o saldo distinto de cero.
    final buckets = {
      for (final b in balances)
        if (b.account.currencyCode == mainCurrency &&
            b.account.kind.bucket != null &&
            (!b.account.isArchived || !b.balance.isZero))
          b.account.kind.bucket!,
    };
    final today = ref.today;
    final debts = ref.watch(debtsProvider).value ?? const <Debt>[];
    final overdueDebts = debts.where((d) => d.isOverdue(today)).length;
    final pending = ref.watch(pendingOccurrencesProvider);
    final dueLoans = ref.watch(dueLoansProvider);
    // Primero los presupuestos en alerta.
    final budgets = ref.watch(budgetStatusesProvider(YearMonth.of(today)));
    final alerts = budgets.where((b) => b.level != BudgetLevel.ok).toList();
    final backupDates = ref.watch(backupReminderDatesProvider).value;
    // El ojo de la tarjeta del saldo oculta también los saldos de las cuentas
    // y las deudas de las tarjetas.
    final hidden = ref.watch(hiddenAmountsProvider);
    final wantsBackupReminder =
        ref.watch(
          notificationPreferencesProvider.select((p) => p.value?.backup),
        ) ??
        false;
    final drive =
        ref.watch(driveBackupProvider).value ?? const DriveBackupState();
    final backupReason =
        backupDates == null ||
            !wantsBackupReminder ||
            drive.needsAttention ||
            DriveBackupRules.isCovered(drive, ref.watch(clockProvider).now())
        ? null
        : BackupReminder.due(
            movementCount: allTxs.length,
            lastBackup: backupDates.lastBackup,
            snoozedUntil: backupDates.snoozedUntil,
            now: ref.watch(clockProvider).now(),
          );

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: GlassAppBar(
        titleSpacing: 16,
        title: const _Brand(),
        actions: [
          // La moneda principal, con su bandera (D94).
          const MainCurrencyPill(),
          const NotificationBell(),
          // El avatar se ve a 16 del borde; la zona para tocarlo es mayor.
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: IconButton(
              key: const Key('home-avatar'),
              tooltip: 'Ajustes',
              padding: const EdgeInsets.all(6),
              onPressed: () => context.go(Routes.settings),
              icon: ExcludeSemantics(
                child: AvatarView(
                  avatarKey: profile?.avatarKey,
                  displayName: name,
                  radius: 18,
                ),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => unawaited(showTransactionEditor(context)),
        icon: const Icon(Icons.add),
        label: const Text('Registrar'),
      ),
      body: PageListView(
        padding: pageInsets(context, const EdgeInsets.fromLTRB(16, 8, 16, 96)),
        children: [
          const HomeGreeting(),
          // Si se omitieron las cuentas en el recorrido (D95).
          const SetupPendingCard(),
          if (drive.needsAttention) ...[
            _DriveProblemCard(drive.lastProblem ?? DriveProblem.failed),
            const SizedBox(height: 16),
          ],
          if (backupReason != null) ...[
            _BackupReminderCard(
              reason: backupReason,
              lastBackup: backupDates?.lastBackup,
            ),
            const SizedBox(height: 16),
          ],
          _SummaryCard(
            totals: totals,
            mainCurrency: mainCurrency,
            buckets: buckets,
          ),
          const SizedBox(height: 16),
          const _QuickActions(),
          const SizedBox(height: 20),
          const CaptureInboxCard(),
          const SizedBox(height: 24),
          _SectionHeader(
            title: 'Mis finanzas',
            action: 'Este mes',
            onAction: () => context.go(Routes.reports),
          ),
          _SpendingCard(
            txs: allTxs,
            period: ReportRange.thisMonth.periodAt(today),
            currencyCode: mainCurrency,
          ),
          if (pending.isNotEmpty || dueLoans.isNotEmpty) ...[
            const SizedBox(height: 24),
            _SectionHeader(
              title: 'Por confirmar (${pending.length + dueLoans.length})',
              action: 'Recurrentes',
              onAction: () => context.go(Routes.recurring),
            ),
            PendingOccurrencesCard(pending: pending, loans: dueLoans, limit: 3),
          ],
          const SizedBox(height: 24),
          // Los logros, para conocer lo que hace la app (D111). Después de lo
          // que hay que confirmar, que es más urgente.
          const AchievementsHomeCard(),
          const SizedBox(height: 24),
          _SectionHeader(
            title: 'Presupuestos del mes',
            action: budgets.isEmpty ? 'Crear' : 'Ver todos',
            onAction: () => context.go(Routes.budgets),
          ),
          if (budgets.isEmpty)
            Card(
              child: ListTile(
                leading: const Icon(Icons.savings_outlined),
                title: const Text('Ponle un límite a lo que gastas'),
                subtitle: const Text(
                  'Por ejemplo, Alimentación: te avisa al llegar al 80 %.',
                ),
                onTap: () => context.go(Routes.budgets),
              ),
            )
          else
            // Como en Informes (D91): su tarjeta y sus barras. Toda la
            // tarjeta lleva a Presupuestos. El margen es el de las demás
            // tarjetas de Inicio, para que queden alineadas.
            Padding(
              padding: const EdgeInsets.all(4),
              child: ChartCard(
                onTap: () => context.go(Routes.budgets),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: withDividers([
                      for (final s in [
                        ...alerts,
                        ...budgets.where((b) => b.level == BudgetLevel.ok),
                      ].take(3))
                        BudgetCard(status: s, today: today, dense: true),
                    ], indent: 16),
                  ),
                ),
              ),
            ),
          const SizedBox(height: 24),
          _SectionHeader(
            title: 'Cuentas',
            action: 'Administrar',
            onAction: () => context.go(Routes.accounts),
          ),
          Card(
            child: Column(
              children: withDividers([
                for (final b in active)
                  Builder(
                    builder: (context) {
                      final slots = amountSlots(
                        context,
                        subtitle: Text(b.account.kind.label),
                        amount: hidden
                            ? _MaskedAmount(
                                style: Theme.of(context).textTheme.titleMedium,
                              )
                            : MoneyText(
                                b.balance,
                                tone: b.account.group == AccountGroup.debt
                                    ? MoneyTone.debt
                                    : MoneyTone.neutral,
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                      );
                      return ListTile(
                        leading: EntityAvatar.of(b.account),
                        title: Text(b.account.name),
                        subtitle: slots.subtitle,
                        trailing: slots.trailing,
                        onTap: () => context.go(Routes.accounts),
                      );
                    },
                  ),
                if (active.isEmpty)
                  const ListTile(title: Text('No hay cuentas activas')),
              ], indent: RowDivider.avatarIndent),
            ),
          ),
          if (cards.isNotEmpty) ...[
            const SizedBox(height: 24),
            const _SectionHeader(title: 'Tarjetas de crédito'),
            for (final (i, c) in cards.indexed) ...[
              SizedBox(height: i == 0 ? 4 : 12),
              Padding(
                // El mismo margen que las demás tarjetas.
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Pressable(
                  scale: 0.98,
                  child: CreditCardFace(
                    name: c.account.name,
                    look: c.account.look,
                    color: c.account.color,
                    amount: hidden ? const _MaskedAmount() : MoneyText(c.debt),
                    detail: c.debt.isZero
                        ? 'Sin deuda'
                        : c.suggestedPayment(today).isZero
                        ? 'Nada que pagar en este corte'
                        : hidden
                        ? 'Pagar al ${DateLabels.short(c.nextDue(today), today: today)}'
                        : 'Pagar ${MoneyFormatter.format(c.suggestedPayment(today))} '
                              'al ${DateLabels.short(c.nextDue(today), today: today)}',
                    onTap: () => context.go(Routes.card(c.account.id)),
                  ),
                ),
              ),
            ],
          ],
          // Siempre a la vista, como "Personas" (D99). Solo muestra los
          // préstamos de Cuentas: no crea otra cuenta ni otro saldo.
          const SizedBox(height: 24),
          const _SectionHeader(title: 'Préstamos'),
          Card(
            key: const Key('home-loans'),
            child: Column(
              children: [
                if (loans.isNotEmpty) _LoansTotal(loans: loans, hidden: hidden),
                ...withDividers([
                  for (final l in loans)
                    _LoanTile(loan: l, today: today, hidden: hidden),
                ], indent: RowDivider.avatarIndent),
                if (loans.isEmpty)
                  ListTile(
                    key: const Key('home-add-loan'),
                    leading: const Icon(Icons.request_quote_outlined),
                    title: const Text('Agregar préstamo'),
                    subtitle: const Text('De libre inversión, con cuota fija'),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => unawaited(addLoan(context)),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          _SectionHeader(
            title: 'Personas',
            action: 'Ver todas',
            onAction: () => context.go(Routes.people),
          ),
          Card(
            child: ListTile(
              key: const Key('home-people'),
              leading: const Icon(Icons.handshake_outlined),
              title: Text(
                totalsLine(DebtRules.totals(debts)) ??
                    'Préstamos y deudas con personas',
              ),
              subtitle: overdueDebts == 0
                  ? null
                  : Text(
                      overdueDebts == 1
                          ? '1 deuda vencida'
                          : '$overdueDebts deudas vencidas',
                      style: TextStyle(
                        color: FinanceColors.of(context).warning,
                      ),
                    ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go(Routes.people),
            ),
          ),
          const SizedBox(height: 24),
          _SectionHeader(
            title: 'Últimos movimientos',
            action: recent.isEmpty ? null : 'Ver todos',
            onAction: () => context.go(Routes.transactions),
          ),
          if (recent.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Aún no hay movimientos. Toca "Registrar".'),
            )
          else
            Card(
              child: Column(
                children: withDividers([
                  for (final tx in recent)
                    TransactionTile(
                      tx: tx,
                      onTap: () => unawaited(
                        showTransactionEditor(context, existing: tx),
                      ),
                      onLongPress: () =>
                          unawaited(showQuickEdit(context, ref, tx)),
                    ),
                ], indent: RowDivider.avatarIndent),
              ),
            ),
        ],
      ),
    );
  }
}

/// Aviso de copia de seguridad: los datos viven solo en el teléfono.
class _BackupReminderCard extends ConsumerWidget {
  const _BackupReminderCard({required this.reason, required this.lastBackup});

  final BackupReminderReason reason;
  final DateTime? lastBackup;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final last = lastBackup;
    final text = switch (reason) {
      BackupReminderReason.neverBackedUp =>
        'Tus datos solo están en este teléfono. Si lo pierdes o borras la '
            'app, sin una copia no se pueden recuperar.',
      BackupReminderReason.outdated =>
        'Tu última copia es del '
            '${last == null ? '' : DateLabels.dateTime(last)}. Haz una nueva '
            'para no perder lo que registraste desde entonces.',
    };
    return Card(
      key: const Key('home-backup-reminder'),
      color: theme.colorScheme.secondaryContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.backup_outlined,
                  color: theme.colorScheme.onSecondaryContainer,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Haz una copia de seguridad',
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              text,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSecondaryContainer,
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              children: [
                TextButton(
                  key: const Key('home-backup-later'),
                  onPressed: () => unawaited(_snooze(ref)),
                  child: const Text('Más tarde'),
                ),
                FilledButton.tonal(
                  key: const Key('home-backup-now'),
                  onPressed: () => context.go(Routes.backups),
                  child: const Text('Hacer copia'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _snooze(WidgetRef ref) async {
    final until = ref.read(clockProvider).now().add(BackupReminder.snooze);
    await ref.read(securityRepositoryProvider).snoozeBackupReminderUntil(until);
    ref.invalidate(backupReminderDatesProvider);
  }
}

/// Las copias automáticas en Drive llevan varias fallas seguidas (D77).
class _DriveProblemCard extends StatelessWidget {
  const _DriveProblemCard(this.problem);

  final DriveProblem problem;

  @override
  Widget build(BuildContext context) => Card(
    key: const Key('home-drive-problem'),
    child: ListTile(
      leading: Icon(
        Icons.warning_amber_rounded,
        color: FinanceColors.of(context).warning,
      ),
      title: const Text('Tus copias en Google Drive no se están guardando'),
      subtitle: Text(problem.message),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.go(Routes.backups),
    ),
  );
}

/// Tarjeta del saldo: degradado verde de la marca. El ojo oculta las cifras
/// (solo en pantalla) por si alguien mira el teléfono; la elección se recuerda
/// al desplazarse, al cambiar de pantalla y al reabrir la app.
class _SummaryCard extends ConsumerStatefulWidget {
  const _SummaryCard({
    required this.totals,
    required this.mainCurrency,
    required this.buckets,
  });

  final List<CurrencyTotals> totals;
  final String mainCurrency;

  /// Grupos del disponible que se desglosan (Bancos, Billeteras, Efectivo).
  final Set<MoneyBucket> buckets;

  @override
  ConsumerState<_SummaryCard> createState() => _SummaryCardState();
}

class _SummaryCardState extends ConsumerState<_SummaryCard>
    with SingleTickerProviderStateMixin {
  /// Conteo de las cifras y trazo de la flecha, a la vez (D62).
  late final _entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
    value: ref.read(homeEntranceProvider).played ? 1 : 0,
  );
  late final _count = CurvedAnimation(
    parent: _entrance,
    curve: Curves.easeOutCubic,
  );
  late final _arrow = CurvedAnimation(
    parent: _entrance,
    curve: Curves.easeInOutCubic,
  );

  @override
  void dispose() {
    _count.dispose();
    _arrow.dispose();
    _entrance.dispose();
    super.dispose();
  }

  /// Ya se ve el inicio: sin bloqueo, sin la presentación de marca encima y
  /// con los saldos cargados.
  bool _visible() =>
      ref.read(appLockProvider).status == LockStatus.unlocked &&
      !ref.read(introShowingProvider) &&
      ref.read(totalsProvider).hasValue;

  void _playOnce() {
    if (!mounted) return;
    final entrance = ref.read(homeEntranceProvider);
    if (entrance.played || !_visible()) return;
    entrance.played = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _entrance.value = 1;
    } else {
      unawaited(_entrance.forward());
    }
  }

  @override
  Widget build(BuildContext context) {
    ref
      ..watch(appLockProvider.select((s) => s.status))
      ..watch(introShowingProvider)
      ..watch(totalsProvider);
    if (!ref.read(homeEntranceProvider).played) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _playOnce());
    }
    final _SummaryCard(:totals, :mainCurrency, :buckets) = widget;
    final hidden = ref.watch(hiddenAmountsProvider);
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final onHero = colors.onHero;
    final main =
        totals.where((t) => t.currencyCode == mainCurrency).firstOrNull ??
        CurrencyTotals.zero(mainCurrency);
    final others = totals.where((t) => t.currencyCode != mainCurrency);

    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadii.sheet),
        gradient: LinearGradient(
          begin: Alignment.bottomLeft,
          end: Alignment.topRight,
          colors: [colors.heroStart, colors.heroMid, colors.heroEnd],
          stops: const [0, 0.7, 1],
        ),
      ),
      child: CustomPaint(
        painter: TrendArrowPainter(
          progress: _arrow,
          color: onHero.withValues(alpha: 0.13),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 8, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: Text(
                      'Dinero disponible',
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: onHero,
                      ),
                    ),
                  ),
                  IconButton(
                    key: const Key('hero-eye'),
                    tooltip: hidden ? 'Mostrar saldos' : 'Ocultar saldos',
                    color: onHero,
                    icon: Icon(
                      hidden
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 20,
                    ),
                    onPressed: () => unawaited(
                      ref.read(hiddenAmountsProvider.notifier).toggle(),
                    ),
                  ),
                ],
              ),
              if (hidden)
                Semantics(
                  label: 'Saldo oculto',
                  excludeSemantics: true,
                  child: Text(
                    '••••••',
                    style: theme.textTheme.displaySmall?.copyWith(
                      color: onHero,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                )
              else
                CountUpMoney(
                  main.available,
                  progress: _count,
                  style: theme.textTheme.displaySmall?.copyWith(
                    color: onHero,
                    fontWeight: FontWeight.w700,
                  ),
                  builder: (money, style) =>
                      AnimatedMoneyText(money, style: style),
                ),
              if (!hidden) ...[
                // Desglose: bancos, billeteras y efectivo suman el total (con
                // un solo grupo sería repetir la cifra).
                if (buckets.length > 1)
                  Padding(
                    padding: const EdgeInsets.only(top: 12, right: 12),
                    child: Row(
                      children: [
                        for (final bucket in MoneyBucket.values)
                          if (buckets.contains(bucket))
                            Expanded(
                              child: _Figure(
                                key: Key('bucket-${bucket.name}'),
                                label: bucket.label,
                                money: main.of(bucket),
                                color: onHero,
                                progress: _count,
                              ),
                            ),
                      ],
                    ),
                  ),
                if (!main.debt.isZero || !main.receivable.isZero) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (!main.debt.isZero)
                        _HeroPill(
                          key: const Key('hero-debt'),
                          icon: Icons.south_east,
                          label: 'Deuda',
                          money: main.debt,
                          progress: _count,
                          onTap: () => context.go(Routes.debts()),
                        ),
                      if (!main.receivable.isZero)
                        _HeroPill(
                          key: const Key('hero-receivable'),
                          icon: Icons.north_east,
                          label: 'Te deben',
                          money: main.receivable,
                          progress: _count,
                          onTap: () => context.go(Routes.debts(owed: true)),
                        ),
                    ],
                  ),
                ],
                for (final t in others) ...[
                  const SizedBox(height: 12),
                  Text(
                    'En ${t.currencyCode}',
                    style: theme.textTheme.labelMedium?.copyWith(color: onHero),
                  ),
                  CountUpMoney(
                    t.available,
                    progress: _count,
                    style: theme.textTheme.titleMedium?.copyWith(color: onHero),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Cifra secundaria del saldo (deuda, lo que te deben) en una píldora
/// oscura, como el "+12,5 %" de la referencia. Se distingue por su nombre y
/// su flecha, no por el color.
/// Saldo de una cuenta o tarjeta mientras el ojo tiene las cifras ocultas.
class _MaskedAmount extends StatelessWidget {
  const _MaskedAmount({this.style});

  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Saldo oculto',
    excludeSemantics: true,
    child: Text('••••', style: style),
  );
}

class _HeroPill extends StatelessWidget {
  const _HeroPill({
    required this.icon,
    required this.label,
    required this.money,
    required this.progress,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final Money money;
  final Animation<double> progress;

  /// Abre el desglose (D105).
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = FinanceColors.of(context);
    final style = Theme.of(context).textTheme.labelLarge
        ?.copyWith(color: colors.onHero);
    final radius = BorderRadius.circular(AppRadii.pill);
    return Semantics(
      button: true,
      hint: 'Ver el desglose',
      child: Material(
        color: colors.heroStart,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 6, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: colors.onHero),
                const SizedBox(width: 6),
                Text('$label ', style: style),
                Flexible(
                  child: CountUpMoney(
                    money,
                    progress: progress,
                    style: style?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Icon(Icons.chevron_right, size: 16, color: colors.onHero),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Logo y nombre de la app en el encabezado. En un teléfono angosto con la
/// letra grande, donde no caben junto a la moneda, la campana y el perfil,
/// queda solo el logo (D94).
class _Brand extends StatelessWidget {
  const _Brand();

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final logo = Image.asset(
        'assets/brand/logo.png',
        width: 32,
        height: 32,
        excludeFromSemantics: true,
      );
      // Logo, espacio y al menos unas letras del nombre.
      if (constraints.maxWidth < 90) {
        return Semantics(
          label: 'Hoymoni',
          header: true,
          child: constraints.maxWidth < 32 ? const SizedBox.shrink() : logo,
        );
      }
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          logo,
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              'Hoymoni',
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleLarge,
            ),
          ),
        ],
      );
    },
  );
}

/// Accesos rápidos: los tres primeros abren el registro ya en su tipo; los
/// demás llevan a Recurrentes, Categorías (las mismas pantallas de Ajustes)
/// e Informes.
class _QuickActions extends StatelessWidget {
  const _QuickActions();

  @override
  Widget build(BuildContext context) {
    void register(TransactionType type) =>
        unawaited(showTransactionEditor(context, initialType: type));
    return Column(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _QuickAction(
              key: const Key('quick-expense'),
              icon: Icons.north_east,
              label: 'Gasto',
              onTap: () => register(TransactionType.expense),
            ),
            _QuickAction(
              key: const Key('quick-income'),
              icon: Icons.add,
              label: 'Ingreso',
              onTap: () => register(TransactionType.income),
            ),
            _QuickAction(
              key: const Key('quick-transfer'),
              icon: Icons.swap_horiz,
              label: 'Transferir',
              onTap: () => register(TransactionType.transfer),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _QuickAction(
              key: const Key('quick-recurring'),
              icon: Icons.event_repeat_outlined,
              label: 'Recurrentes',
              onTap: () => context.go(Routes.recurring),
            ),
            _QuickAction(
              key: const Key('quick-categories'),
              icon: Icons.category_outlined,
              label: 'Categorías',
              onTap: () => context.go(Routes.homeCategories),
            ),
            _QuickAction(
              key: const Key('quick-reports'),
              icon: Icons.bar_chart,
              label: 'Informes',
              onTap: () => context.go(Routes.reports),
            ),
          ],
        ),
      ],
    );
  }
}

class _QuickAction extends StatelessWidget {
  const _QuickAction({
    required this.icon,
    required this.label,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Pressable(
        child: InkWell(
          borderRadius: BorderRadius.circular(AppRadii.field),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Column(
              children: [
                Container(
                  width: 60,
                  height: 52,
                  decoration: BoxDecoration(
                    color: scheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(AppRadii.field),
                  ),
                  child: Icon(icon, color: scheme.onSecondaryContainer),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.labelLarge,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// "Mis finanzas": gastos del mes en una dona, las 3 categorías mayores y
/// el resto en "Otros", con su porcentaje en texto.
class _SpendingCard extends StatefulWidget {
  const _SpendingCard({
    required this.txs,
    required this.period,
    required this.currencyCode,
  });

  final List<TransactionView> txs;
  final ReportPeriod period;
  final String currencyCode;

  @override
  State<_SpendingCard> createState() => _SpendingCardState();
}

class _SpendingCardState extends State<_SpendingCard> {
  final _donutKey = GlobalKey();

  /// Mientras la ruleta está abierta, la dona "se fue" al centro.
  bool _wheelOpen = false;

  Future<void> _openWheel(List<ReportSlice> slices, Money total) async {
    final box = _donutKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || _wheelOpen) return;
    final palette = FinanceColors.of(context).donut;
    final from = box.localToGlobal(Offset.zero) & box.size;
    setState(() => _wheelOpen = true);
    final report = await showSpendingWheel(
      context,
      from: from,
      total: total,
      slices: [
        for (final (i, s) in slices.indexed)
          (
            label: s.label,
            emoji: s.emoji,
            amount: s.amount,
            percent: s.percent,
            color: palette[i % palette.length],
          ),
      ],
      onClosed: () {
        if (mounted) setState(() => _wheelOpen = false);
      },
    );
    if (report && mounted) context.go(Routes.reports);
  }

  @override
  Widget build(BuildContext context) {
    final _SpendingCard(:txs, :period, :currencyCode) = widget;
    final theme = Theme.of(context);
    final palette = FinanceColors.of(context).donut;
    final slices = ReportRules.topWithOthers(
      ReportRules.byCategory(txs, period: period, currencyCode: currencyCode),
    );
    if (slices.isEmpty) {
      return Card(
        child: ListTile(
          leading: const Icon(Icons.donut_large),
          title: const Text('Aún no hay gastos este mes'),
          subtitle: const Text('Aquí verás en qué se va tu dinero.'),
          onTap: () => unawaited(showTransactionEditor(context)),
        ),
      );
    }
    final total = slices.fold(Money.zero(currencyCode), (s, e) => s + e.amount);
    final donut = Opacity(
      key: _donutKey,
      opacity: _wheelOpen ? 0 : 1,
      child: DonutChart(
        key: const Key('home-donut'),
        slices: [
          for (final (i, s) in slices.indexed)
            DonutSlice(color: palette[i % palette.length], amount: s.amount),
        ],
        semanticsLabel:
            'Gastos del mes: ${MoneyFormatter.format(total)}. '
            '${slices.map((s) => '${s.label} ${s.percent} %').join(', ')}',
        center: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Gastos', style: theme.textTheme.labelMedium),
            MoneyText(
              total,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
    final legend = Column(
      children: [
        for (final (i, s) in slices.indexed)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: palette[i % palette.length],
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
                const SizedBox(width: 8),
                if (s.emoji != null) ...[
                  EmojiIcon(s.emoji!, size: 18),
                  const SizedBox(width: 6),
                ],
                Expanded(
                  child: Text(
                    s.label,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium,
                  ),
                ),
                const SizedBox(width: 8),
                Text('${s.percent} %', style: theme.textTheme.labelLarge),
              ],
            ),
          ),
      ],
    );
    return Pressable(
      scale: 0.98,
      child: Card(
        child: InkWell(
          key: const Key('home-spending'),
          borderRadius: BorderRadius.circular(AppRadii.card),
          onTap: () => unawaited(_openWheel(slices, total)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            // Con letra grande, la leyenda pasa debajo de la dona.
            child: context.largeText
                ? Column(children: [donut, const SizedBox(height: 16), legend])
                : Row(
                    children: [
                      donut,
                      const SizedBox(width: 16),
                      Expanded(child: legend),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class _Figure extends StatelessWidget {
  const _Figure({
    required this.label,
    required this.money,
    required this.color,
    required this.progress,
    super.key,
  });

  final String label;
  final Money money;
  final Color color;
  final Animation<double> progress;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: text.labelMedium?.copyWith(color: color)),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: CountUpMoney(
            money,
            progress: progress,
            style: text.titleMedium?.copyWith(color: color),
          ),
        ),
      ],
    );
  }
}

/// Lo que falta de todos los préstamos, un total por moneda (D99).
class _LoansTotal extends StatelessWidget {
  const _LoansTotal({required this.loans, required this.hidden});

  final List<Loan> loans;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final count = loans.length == 1
        ? '1 préstamo'
        : '${loans.length} préstamos';
    final totals = LoanRules.pendingByCurrency(loans);
    return Padding(
      key: const Key('home-loans-total'),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Row(
        children: [
          Expanded(
            child: Text(
              hidden
                  ? 'Tienes $count'
                  : 'Debes ${totals.map(MoneyFormatter.format).join(' y ')} '
                        'en $count',
              style: theme.textTheme.titleSmall,
            ),
          ),
        ],
      ),
    );
  }
}

/// Préstamo en Inicio: lo que falta, cuánto va pagado y la próxima cuota.
class _LoanTile extends StatelessWidget {
  const _LoanTile({
    required this.loan,
    required this.today,
    required this.hidden,
  });

  final Loan loan;
  final LocalDate today;
  final bool hidden;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = FinanceColors.of(context);
    final slots = amountSlots(
      context,
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Que se note, no solo por el color (D99).
          if (loan.isOverdue(today))
            Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Row(
                key: Key('home-loan-overdue-${loan.id}'),
                children: [
                  Icon(
                    Icons.warning_amber_rounded,
                    size: 16,
                    color: colors.warning,
                  ),
                  const SizedBox(width: 4),
                  Flexible(
                    child: Text(
                      'Cuota vencida',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: colors.warning,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Text(
            loanNextLabel(loan, today, withAmount: !hidden),
            style: loan.isOverdue(today)
                ? TextStyle(color: colors.warning)
                : null,
          ),
          const SizedBox(height: 6),
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: loan.progress,
              minHeight: 4,
              borderRadius: BorderRadius.circular(2),
              color: colors.income,
            ),
          ),
        ],
      ),
      amount: hidden
          ? _MaskedAmount(style: theme.textTheme.titleMedium)
          : MoneyText(
              loan.pending,
              tone: MoneyTone.debt,
              style: theme.textTheme.titleMedium,
            ),
    );
    return ListTile(
      key: Key('home-loan-${loan.id}'),
      leading: EntityAvatar.of(loan.account),
      title: Text(loan.name),
      subtitle: slots.subtitle,
      trailing: slots.trailing,
      onTap: () => context.go(Routes.loan(loan.id)),
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 4, left: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(title, style: AppTypography.sectionTitle(context)),
        ),
        if (action != null)
          TextButton(onPressed: onAction, child: Text(action!)),
      ],
    ),
  );
}
