import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/daily_tasks.dart';
import '../../../app/di.dart';
import '../../../app/theme/onboarding_palette.dart';
import '../../../core/money/currency.dart';
import '../../../core/money/money.dart';
import '../../../core/money/money_formatter.dart';
import '../../../data/io/table_file.dart';
import '../../../domain/accounts/account.dart';
import '../../../domain/cards/card.dart';
import '../../../domain/errors.dart';
import '../../../domain/profile/user_profile.dart';
import '../../../shared/widgets/currency_picker.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../accounts/presentation/account_editor.dart';
import '../../capture/presentation/auto_capture_page.dart';
import '../../capture/presentation/capture_intro.dart';
import '../../cards/presentation/card_editor.dart';
import '../../permissions/permission_flow.dart';

/// Piezas de los pasos de configuración del recorrido inicial (D95): todo se
/// guarda con los mismos repositorios y editores de la app, nada por un
/// camino nuevo, y todo se puede omitir y hacer después desde su apartado.

/// Tarjeta translúcida sobre el degradado. Con [selected], blanca.
class GlassCard extends StatelessWidget {
  const GlassCard({
    required this.child,
    this.selected = false,
    this.onTap,
    this.padding = const EdgeInsets.all(16),
    super.key,
  });

  final Widget child;
  final bool selected;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  static const radius = 20.0;

  @override
  Widget build(BuildContext context) => Material(
    color: selected ? OnboardingPalette.chosen : OnboardingPalette.glass,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(radius),
      side: BorderSide(
        color: selected
            ? OnboardingPalette.chosen
            : OnboardingPalette.glassLine,
      ),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(padding: padding, child: child),
    ),
  );
}

/// Una sección que se abre al tocarla: ícono, título y, adentro, [children].
class SetupSection extends StatelessWidget {
  const SetupSection({
    required this.icon,
    required this.title,
    required this.children,
    this.subtitle,
    this.initiallyExpanded = false,
    super.key,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassCard(
        padding: EdgeInsets.zero,
        child: Theme(
          // Sin las líneas que pone por defecto al abrirse.
          data: theme.copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            initiallyExpanded: initiallyExpanded,
            iconColor: OnboardingPalette.on,
            collapsedIconColor: OnboardingPalette.on,
            textColor: OnboardingPalette.on,
            collapsedTextColor: OnboardingPalette.on,
            tilePadding: const EdgeInsets.symmetric(horizontal: 16),
            childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
            leading: Icon(icon, color: OnboardingPalette.on),
            title: Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                color: OnboardingPalette.on,
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: subtitle == null
                ? null
                : Text(
                    subtitle!,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: OnboardingPalette.on,
                    ),
                  ),
            children: children,
          ),
        ),
      ),
    );
  }
}

/// Texto dentro de una sección o tarjeta.
class SetupText extends StatelessWidget {
  const SetupText(this.text, {this.bold = false, super.key});

  final String text;
  final bool bold;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: OnboardingPalette.on,
        height: 1.35,
        fontWeight: bold ? FontWeight.w700 : null,
      ),
    ),
  );
}

/// "Puedes cambiarlo después en …", al pie de cada paso que se puede omitir.
class SetupLater extends StatelessWidget {
  const SetupLater(this.where, {super.key});

  final String where;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 8),
    child: Text(
      'Puedes omitirlo y hacerlo después en $where.',
      textAlign: TextAlign.center,
      style: Theme.of(context).textTheme.bodySmall
          ?.copyWith(color: OnboardingPalette.on),
    ),
  );
}

// ---------------------------------------------------------------------------
// Paso 1: lo que hace Hoymoni.

/// Lo que hace la app, en secciones desplegables (antes eran seis pasos).
class WelcomeFeatures extends StatelessWidget {
  const WelcomeFeatures({super.key});

  @override
  Widget build(BuildContext context) => const Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SetupSection(
        icon: Icons.account_balance_wallet_outlined,
        title: 'Controla tu dinero',
        children: [
          SetupText(
            'Agrega tus cuentas, billeteras y tarjetas y conoce todo tu '
            'dinero en un solo lugar.',
          ),
        ],
      ),
      SetupSection(
        icon: Icons.swap_vert,
        title: 'Registra tus movimientos',
        children: [
          SetupText(
            'Registra tus ingresos, gastos y transferencias de forma rápida '
            'y sencilla, en la moneda que sea.',
          ),
        ],
      ),
      SetupSection(
        icon: Icons.event_repeat_outlined,
        title: 'No olvides tus pagos',
        children: [
          SetupText(
            'Programa tus pagos recurrentes y recibe recordatorios para '
            'evitar retrasos.',
          ),
        ],
      ),
      SetupSection(
        icon: Icons.pie_chart_outline,
        title: 'Organiza y analiza tus gastos',
        children: [
          SetupText(
            'Usa categorías, presupuestos y estadísticas para entender en qué '
            'gastas y mejorar tus hábitos financieros.',
          ),
        ],
      ),
      _ImportSection(),
      SetupSection(
        icon: Icons.cloud_done_outlined,
        title: 'Copias y sin internet',
        children: [
          SetupText(
            'Crea copias de seguridad cifradas de tus datos y guárdalas en '
            'Google Drive o en otro lugar seguro.',
          ),
          SetupText(
            'Puedes usar Hoymoni sin internet. Tus datos se guardan en tu '
            'teléfono.',
          ),
        ],
      ),
    ],
  );
}

class _ImportSection extends StatelessWidget {
  const _ImportSection();

  @override
  Widget build(BuildContext context) => SetupSection(
    icon: Icons.table_chart_outlined,
    title: 'Importa tus datos desde Excel',
    children: [
      const SetupText(
        '¿Ya tienes tus movimientos en Excel? Impórtalos a Hoymoni y sigue '
        'gestionando tu dinero.',
      ),
      SetupText(
        'Formatos: ${TableFile.formats.map((f) => f.toUpperCase()).join(', ')}.',
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Paso 4: monedas.

/// La moneda principal en tarjetas con bandera, y las tasas automáticas.
class CurrencySetup extends ConsumerWidget {
  const CurrencySetup({super.key});

  static const _common = ['COP', 'USD', 'EUR'];

  Future<void> _choose(BuildContext context, WidgetRef ref, String code) async {
    try {
      await ref.read(profileRepositoryProvider).updateMainCurrency(code);
      await _alignCash(ref, code);
    } on Object catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }

  /// El "Efectivo" que trae la app pasa a la moneda principal mientras siga
  /// sin usarse (en cero y sin movimientos; el repositorio lo verifica).
  static Future<void> _alignCash(WidgetRef ref, String code) async {
    final repo = ref.read(accountRepositoryProvider);
    final balances = await repo.watchBalances().first;
    for (final b in balances) {
      final a = b.account;
      if (a.kind != AccountKind.cash ||
          a.currencyCode == code ||
          !a.openingBalance.isZero ||
          !b.balance.isZero) {
        continue;
      }
      try {
        await repo.update(
          a.id,
          AccountInput(
            name: a.name,
            kind: a.kind,
            currencyCode: code,
            openingBalance: Money(0, code),
            openingDate: a.openingDate,
            institution: a.institution,
            lastDigits: a.lastDigits,
            paymentKey: a.paymentKey,
          ),
        );
      } on DomainException {
        // Ya tiene movimientos: se queda en su moneda.
      }
    }
  }

  Future<void> _more(BuildContext context, WidgetRef ref, String now) async {
    final code = await showCurrencyPicker(
      context,
      selected: now,
      title: 'Moneda principal',
      note: 'Es la que se propone al registrar y la de los totales de Inicio.',
    );
    if (code != null && code != now && context.mounted) {
      await _choose(context, ref, code);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final profile = ref.watch(profileProvider).value;
    final main = profile?.mainCurrencyCode ?? Currencies.cop.code;
    final shown = [..._common, if (!_common.contains(main)) main];
    final auto = profile?.autoExchangeRates ?? true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            for (final (i, code) in shown.indexed) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(
                child: _CurrencyCard(
                  currency: Currencies.byCode(code),
                  selected: code == main,
                  onTap: () => unawaited(_choose(context, ref, code)),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          key: const Key('setup-more-currencies'),
          onPressed: () => unawaited(_more(context, ref, main)),
          icon: const Icon(Icons.public),
          label: Text('Ver las ${Currencies.all.length} monedas'),
        ),
        const SizedBox(height: 8),
        GlassCard(
          padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
          child: SwitchListTile(
            key: const Key('setup-auto-rates'),
            contentPadding: EdgeInsets.zero,
            value: auto,
            activeThumbColor: OnboardingPalette.onChosen,
            activeTrackColor: OnboardingPalette.chosen,
            onChanged: profile == null
                ? null
                : (on) => unawaited(
                    ref
                        .read(profileRepositoryProvider)
                        .setAutoExchangeRates(enabled: on),
                  ),
            title: Text(
              'Tasas de cambio automáticas',
              style: theme.textTheme.titleMedium?.copyWith(
                color: OnboardingPalette.on,
                fontWeight: FontWeight.w700,
              ),
            ),
            subtitle: Text(
              'La tasa oficial del día (en Colombia, la TRM). Solo se piden '
              'los códigos de las monedas, nunca tus montos.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: OnboardingPalette.on,
              ),
            ),
          ),
        ),
        const SetupText(
          '\nCada movimiento guarda su propia moneda: puedes registrar en la '
          'que quieras.',
        ),
      ],
    );
  }
}

class _CurrencyCard extends StatelessWidget {
  const _CurrencyCard({
    required this.currency,
    required this.selected,
    required this.onTap,
  });

  final Currency currency;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = selected ? OnboardingPalette.onChosen : OnboardingPalette.on;
    return Semantics(
      button: true,
      selected: selected,
      label: currency.name,
      excludeSemantics: true,
      child: GlassCard(
        key: Key('setup-currency-${currency.code}'),
        selected: selected,
        onTap: onTap,
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        child: Column(
          children: [
            Text(currency.flag, style: const TextStyle(fontSize: 30)),
            const SizedBox(height: 4),
            Text(
              currency.code,
              style: theme.textTheme.titleMedium?.copyWith(
                color: ink,
                fontWeight: FontWeight.w800,
              ),
            ),
            Icon(
              selected ? Icons.check_circle : Icons.circle_outlined,
              size: 18,
              color: ink,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Paso 5: cuentas y saldos.

/// Las cuentas y tarjetas que ya agregó, y los botones para agregar más con
/// los editores de siempre. Solo datos que no son sensibles.
class AccountsSetup extends ConsumerWidget {
  const AccountsSetup({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final balances = [
      for (final b
          in ref.watch(accountBalancesProvider).value ??
              const <AccountBalance>[])
        if (!b.account.isArchived &&
            !b.account.kind.isInternal &&
            b.account.kind != AccountKind.creditCard)
          b,
    ];
    final cards = [
      for (final c in ref.watch(cardsProvider).value ?? const <CardSummary>[])
        if (!c.account.isArchived) c,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GlassCard(
          key: const Key('setup-bank-notice'),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.lock_outline, color: OnboardingPalette.on),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Hoymoni no se conecta con tu banco ni ve tus datos '
                  'bancarios: solo guarda lo que escribes. Basta un nombre '
                  'como «Bancolombia» y, si quieres, los últimos 4 dígitos. '
                  'Nunca escribas claves ni números completos.',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: OnboardingPalette.on,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        for (final b in balances)
          _AccountRow(
            key: Key('setup-account-${b.account.id}'),
            icon: switch (b.account.kind) {
              AccountKind.cash => Icons.payments_outlined,
              AccountKind.wallet => Icons.phone_iphone,
              _ => Icons.account_balance_outlined,
            },
            title: b.account.name,
            // Sin repetir el tipo cuando es el mismo nombre ("Efectivo").
            subtitle: [
              if (b.account.kind.label != b.account.name) b.account.kind.label,
              b.account.currencyCode,
              if (b.account.lastDigits case final d?) '••$d',
            ].join(' · '),
            amount: MoneyFormatter.format(b.balance),
            onTap: () => unawaited(showAccountEditor(context, existing: b)),
          ),
        for (final c in cards)
          _AccountRow(
            key: Key('setup-card-${c.account.id}'),
            icon: Icons.credit_card,
            title: c.account.name,
            subtitle: [
              'Tarjeta de crédito',
              if (c.account.lastDigits case final d?) '••$d',
            ].join(' · '),
            amount: MoneyFormatter.format(c.balance),
            onTap: () => unawaited(showCardEditor(context, existing: c)),
          ),
        const SizedBox(height: 4),
        FilledButton.icon(
          key: const Key('setup-add-account'),
          onPressed: () => unawaited(showAccountEditor(context)),
          icon: const Icon(Icons.add),
          label: const Text('Agregar una cuenta'),
          style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          key: const Key('setup-add-card'),
          onPressed: () => unawaited(showCardEditor(context)),
          icon: const Icon(Icons.credit_card),
          label: const Text('Agregar una tarjeta de crédito'),
          style: OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
          ),
        ),
        const SetupLater('Inicio › Cuentas'),
      ],
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.amount,
    required this.onTap,
    super.key,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final String amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = theme.textTheme.bodySmall?.copyWith(
      color: OnboardingPalette.on,
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: GlassCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          children: [
            Icon(icon, color: OnboardingPalette.on),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: OnboardingPalette.on,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(subtitle, overflow: TextOverflow.ellipsis, style: style),
                ],
              ),
            ),
            const SizedBox(width: 8),
            // Con la letra grande, el saldo se achica en vez de salirse;
            // nunca se corta un monto.
            Expanded(
              flex: 2,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  amount,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: OnboardingPalette.on,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Paso 6: preferencias.

/// Captura de SMS, recordatorios, copias y apariencia, en secciones
/// desplegables. Cada una usa el mismo camino que su apartado de Ajustes.
class PreferencesSetup extends ConsumerStatefulWidget {
  const PreferencesSetup({super.key});

  @override
  ConsumerState<PreferencesSetup> createState() => _PreferencesSetupState();
}

class _PreferencesSetupState extends ConsumerState<PreferencesSetup> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on Object catch (e) {
      if (mounted) showErrorSnack(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reminders({required bool on}) => _run(() async {
    // Como en Ajustes › Notificaciones: primero el permiso del teléfono.
    if (on && !await requestNotifications(context)) return;
    await ref
        .read(profileRepositoryProvider)
        .setNotificationsEnabled(enabled: on);
    await ref.read(dailyTasksProvider).syncNotifications();
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final profile = ref.watch(profileProvider).value;
    final supported = ref.watch(captureBridgeProvider).isSupported;
    final captureOn = ref.watch(captureReadyProvider);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SetupSection(
          key: const Key('setup-capture'),
          icon: Icons.sms_outlined,
          title: 'Gastos automáticos por SMS',
          subtitle: !supported
              ? 'Solo en Android'
              : captureOn
              ? 'Activada'
              : 'Tú decides cuáles se guardan',
          initiallyExpanded: supported && !captureOn,
          children: [
            const SetupText(
              'Cuando llega el SMS de tu banco, Hoymoni lo lee en tu teléfono '
              'y te propone el gasto. Nada se guarda sin que lo confirmes, y '
              'ningún mensaje sale del teléfono.',
            ),
            if (supported && !captureOn)
              FilledButton(
                key: const Key('setup-capture-on'),
                onPressed: _busy
                    ? null
                    : () => unawaited(_run(() => enableCapture(context, ref))),
                child: const Text('Activar'),
              ),
          ],
        ),
        SetupSection(
          icon: Icons.notifications_none,
          title: 'Recordatorios',
          subtitle: 'Pagos, cuotas y presupuestos',
          children: [
            SwitchListTile(
              key: const Key('setup-reminders'),
              contentPadding: EdgeInsets.zero,
              value: profile?.notificationsEnabled ?? false,
              activeThumbColor: OnboardingPalette.onChosen,
              activeTrackColor: OnboardingPalette.chosen,
              onChanged: profile == null || _busy
                  ? null
                  : (on) => unawaited(_reminders(on: on)),
              title: Text(
                'Avisarme antes de cada pago',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: OnboardingPalette.on,
                ),
              ),
            ),
          ],
        ),
        const SetupSection(
          icon: Icons.backup_outlined,
          title: 'Copias de seguridad',
          subtitle: 'Cifradas, en tu Google Drive',
          children: [
            SetupText(
              'Tus datos viven en este teléfono. Activa la copia automática '
              'en Ajustes › Copias de seguridad cuando quieras: se cifra '
              'antes de salir y nadie más puede leerla.',
            ),
          ],
        ),
        SetupSection(
          icon: Icons.palette_outlined,
          title: 'Apariencia',
          children: [
            SegmentedButton<ThemePreference>(
              key: const Key('setup-theme'),
              // La elegida ya va en blanco: sin el visto bueno, "Sistema"
              // cabe en una línea.
              showSelectedIcon: false,
              style: SegmentedButton.styleFrom(
                foregroundColor: OnboardingPalette.on,
                selectedForegroundColor: OnboardingPalette.onChosen,
                selectedBackgroundColor: OnboardingPalette.chosen,
                side: const BorderSide(color: OnboardingPalette.glassLine),
              ),
              segments: const [
                ButtonSegment(
                  value: ThemePreference.system,
                  label: Text('Sistema'),
                ),
                ButtonSegment(
                  value: ThemePreference.light,
                  label: Text('Claro'),
                ),
                ButtonSegment(
                  value: ThemePreference.dark,
                  label: Text('Oscuro'),
                ),
              ],
              selected: {profile?.themePreference ?? ThemePreference.system},
              onSelectionChanged: profile == null
                  ? null
                  : (s) => unawaited(
                      ref
                          .read(profileRepositoryProvider)
                          .updateThemePreference(s.first),
                    ),
            ),
          ],
        ),
        const SetupLater('Ajustes'),
      ],
    );
  }
}

/// Ilustración del paso de monedas: la bandera de la principal, grande, en un
/// círculo translúcido, con las de siempre alrededor.
class CurrencyArt extends ConsumerWidget {
  const CurrencyArt({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code =
        ref.watch(profileProvider.select((p) => p.value?.mainCurrencyCode)) ??
        Currencies.cop.code;
    final main = Currencies.isSupported(code)
        ? Currencies.byCode(code)
        : Currencies.cop;
    final others = [
      for (final c in ['USD', 'EUR', 'MXN', 'COP'])
        if (c != main.code) Currencies.byCode(c),
    ].take(3).toList();
    final theme = Theme.of(context);
    return Semantics(
      label: 'Moneda principal: ${main.name}',
      image: true,
      excludeSemantics: true,
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: 200,
          height: 180,
          child: Stack(
            alignment: Alignment.center,
            children: [
              for (final (i, c) in others.indexed)
                Align(
                  alignment: const [
                    Alignment(-0.95, -0.75),
                    Alignment(0.95, -0.55),
                    Alignment(0.8, 0.95),
                  ][i],
                  child: _Coin(flag: c.flag, size: 44),
                ),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _Coin(flag: main.flag, size: 104),
                  const SizedBox(height: 8),
                  Text(
                    main.code,
                    style: theme.textTheme.titleLarge?.copyWith(
                      color: OnboardingPalette.on,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Coin extends StatelessWidget {
  const _Coin({required this.flag, required this.size});

  final String flag;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: const ShapeDecoration(
      color: OnboardingPalette.glass,
      shape: CircleBorder(side: BorderSide(color: OnboardingPalette.glassLine)),
      shadows: [BoxShadow(color: OnboardingPalette.shadow, blurRadius: 16)],
    ),
    child: Text(flag, style: TextStyle(fontSize: size * 0.5)),
  );
}
