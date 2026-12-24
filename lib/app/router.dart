import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/reminders/reminder_planner.dart';
import '../features/account/presentation/welcome_page.dart';
import '../features/accounts/presentation/account_detail_page.dart';
import '../features/accounts/presentation/accounts_page.dart';
import '../features/achievements/presentation/achievements_page.dart';
import '../features/attachments/presentation/storage_page.dart';
import '../features/backup/presentation/backup_page.dart';
import '../features/budgets/presentation/budgets_page.dart';
import '../features/capture/presentation/auto_capture_page.dart';
import '../features/capture/presentation/detected_page.dart';
import '../features/cards/presentation/card_detail_page.dart';
import '../features/categories/presentation/categories_page.dart';
import '../features/data_grid/presentation/data_grid_page.dart';
import '../features/debts/presentation/debt_detail_page.dart';
import '../features/debts/presentation/debts_page.dart';
import '../features/debts/presentation/people_page.dart';
import '../features/home/presentation/home_page.dart';
import '../features/loans/presentation/loan_detail_page.dart';
import '../features/notifications/presentation/notifications_page.dart';
import '../features/onboarding/presentation/onboarding_page.dart';
import '../features/permissions/presentation/permissions_page.dart';
import '../features/privacy/presentation/privacy_consent_page.dart';
import '../features/privacy/presentation/privacy_policy_page.dart';
import '../features/rates/presentation/saved_rates_page.dart';
import '../features/recurring/presentation/recurring_page.dart';
import '../features/reports/presentation/reports_page.dart';
import '../features/security/presentation/security_page.dart';
import '../features/settings/presentation/settings_page.dart';
import '../features/sheets/presentation/sheets_export_page.dart';
import '../features/transactions/presentation/transactions_page.dart';
import '../shared/widgets/enter_fade.dart';
import 'account.dart';
import 'di.dart';
import 'privacy.dart';
import 'shell.dart';
import 'tab_transition.dart';

/// La pantalla que abre un aviso al tocarlo: donde está lo que hay que
/// revisar o cambiar. Sin la tarjeta o el préstamo, la lista de cuentas.
String reminderRoute(ReminderTarget target) => switch (target.place) {
  ReminderPlace.recurring => Routes.recurring,
  ReminderPlace.card => switch (target.id) {
    final id? => Routes.card(id),
    null => Routes.accounts,
  },
  ReminderPlace.loan => switch (target.id) {
    final id? => Routes.loan(id),
    null => Routes.accounts,
  },
  ReminderPlace.budgets => Routes.budgets,
  ReminderPlace.backups => Routes.backups,
  ReminderPlace.sheets => Routes.sheets,
  ReminderPlace.home => Routes.home,
};

abstract final class Routes {
  /// Entrar de nuevo con Google o sin cuenta tras cerrar sesión (D56).
  static const welcome = '/cuenta';
  static const onboarding = '/bienvenida';
  static const home = '/inicio';
  static const accounts = '/inicio/cuentas';
  static String account(String id) => '/inicio/cuentas/$id';
  static String card(String id) => '/inicio/tarjetas/$id';
  static String loan(String id) => '/inicio/prestamos/$id';
  static const budgets = '/inicio/presupuestos';
  static const achievements = '/inicio/logros';
  static const recurring = '/inicio/recurrentes';
  static const detected = '/inicio/detectados';

  /// La bandeja, con el pendiente [id] a la vista.
  static String detectedItem(String id) =>
      Uri(path: detected, queryParameters: {'id': id}).toString();
  // Las mismas pantallas de Ajustes, abiertas desde Inicio sin cambiar de
  // pestaña.
  static const homeCategories = '/inicio/categorias';
  static const homeNotifications = '/inicio/notificaciones';

  /// El desglose de la deuda (D105); con [owed], lo que te deben.
  static String debts({bool owed = false}) =>
      owed ? '/inicio/deudas?ver=te-deben' : '/inicio/deudas';
  static String debt(String id) => '/inicio/deudas/$id';
  static const people = '/inicio/personas';
  static String person(String id) => '/inicio/personas/$id';
  static const transactions = '/movimientos';
  static const data = '/datos';
  static const reports = '/informes';
  static const settings = '/ajustes';
  static const categories = '/ajustes/categorias';
  static const rates = '/ajustes/tasas';
  static const security = '/ajustes/seguridad';
  static const backups = '/ajustes/copias';
  static const storage = '/ajustes/comprobantes';
  static const sheets = '/ajustes/sheets';
  static const capture = '/ajustes/captura';
  static const notifications = '/ajustes/notificaciones';
  static const permissions = '/ajustes/permisos';
  static const privacyPolicy = '/ajustes/privacidad';

  /// Aceptar la política de privacidad antes de seguir (D73).
  static const privacyConsent = '/privacidad';
}

/// Router de la app. Si el recorrido inicial no se ha completado, el
/// recorrido (que incluye elegir la cuenta). Después, si cerró sesión o
/// Google la revocó, la pantalla de la cuenta; si no, la app (D56, D57).
final routerProvider = Provider<GoRouter>((ref) {
  // Avisa al router cuando cambia el perfil para que reevalúe la redirección.
  final refresh = ValueNotifier<int>(0);
  ref
    ..listen(profileProvider, (_, _) => refresh.value++)
    ..listen(
      accountProvider.select((a) => (a.loaded, a.needsWelcome)),
      (_, _) => refresh.value++,
    )
    ..listen(
      privacyProvider.select((p) => (p.loaded, p.accepted)),
      (_, _) => refresh.value++,
    )
    ..onDispose(refresh.dispose);

  final router = GoRouter(
    initialLocation: Routes.home,
    refreshListenable: refresh,
    redirect: (context, state) {
      final profile = ref.read(profileProvider).value;
      final account = ref.read(accountProvider);
      final privacy = ref.read(privacyProvider);
      if (profile == null || !account.loaded || !privacy.loaded) return null;
      final location = state.matchedLocation;
      String? only(String route) => location == route ? null : route;
      if (!profile.onboardingCompleted) return only(Routes.onboarding);
      if (account.needsWelcome) return only(Routes.welcome);
      if (!privacy.accepted) return only(Routes.privacyConsent);
      if (location == Routes.welcome ||
          location == Routes.onboarding ||
          location == Routes.privacyConsent) {
        return Routes.home;
      }
      return null;
    },
    routes: [
      GoRoute(
        path: Routes.welcome,
        pageBuilder: (_, state) =>
            MaterialPage<void>(key: state.pageKey, child: const WelcomePage()),
      ),
      GoRoute(
        path: Routes.privacyConsent,
        pageBuilder: (_, state) => MaterialPage<void>(
          key: state.pageKey,
          child: const PrivacyConsentPage(),
        ),
      ),
      GoRoute(
        path: Routes.onboarding,
        pageBuilder: (_, state) => MaterialPage<void>(
          key: state.pageKey,
          child: const OnboardingPage(),
        ),
      ),
      StatefulShellRoute(
        // Al llegar desde fuera de las pestañas (recorrido inicial, cuenta):
        // sin transición de ruta, porque el primer cuadro de Inicio es pesado
        // y trabaría la animación; aparece con un fundido cuando ya está armado.
        pageBuilder: (_, state, shell) => NoTransitionPage(
          key: state.pageKey,
          child: EnterFade(child: AppShell(navigationShell: shell)),
        ),
        navigatorContainerBuilder: (_, shell, children) =>
            AnimatedTabs(index: shell.currentIndex, children: children),
        branches: [
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.home,
                builder: (_, _) => const HomePage(),
                routes: [
                  GoRoute(
                    path: 'cuentas',
                    builder: (_, _) => const AccountsPage(),
                    routes: [
                      GoRoute(
                        path: ':id',
                        builder: (_, state) => AccountDetailPage(
                          accountId: state.pathParameters['id']!,
                        ),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'presupuestos',
                    builder: (_, _) => const BudgetsPage(),
                  ),
                  GoRoute(
                    path: 'logros',
                    builder: (_, _) => const AchievementsPage(),
                  ),
                  GoRoute(
                    path: 'recurrentes',
                    builder: (_, _) => const RecurringPage(),
                  ),
                  GoRoute(
                    path: 'detectados',
                    builder: (_, state) =>
                        DetectedPage(focusId: state.uri.queryParameters['id']),
                  ),
                  GoRoute(
                    path: 'notificaciones',
                    builder: (_, _) => const NotificationsPage(),
                  ),
                  GoRoute(
                    path: 'categorias',
                    builder: (_, _) => const CategoriesPage(),
                  ),
                  GoRoute(
                    path: 'deudas',
                    builder: (_, state) => DebtsPage(
                      initial: state.uri.queryParameters['ver'] == 'te-deben'
                          ? DebtsView.receivable
                          : DebtsView.debt,
                    ),
                    routes: [
                      GoRoute(
                        path: ':id',
                        builder: (_, state) =>
                            DebtDetailPage(debtId: state.pathParameters['id']!),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'personas',
                    builder: (_, _) => const PeoplePage(),
                    routes: [
                      GoRoute(
                        path: ':id',
                        builder: (_, state) =>
                            PersonPage(personId: state.pathParameters['id']!),
                      ),
                    ],
                  ),
                  GoRoute(
                    path: 'tarjetas/:id',
                    builder: (_, state) =>
                        CardDetailPage(cardId: state.pathParameters['id']!),
                  ),
                  GoRoute(
                    path: 'prestamos/:id',
                    builder: (_, state) =>
                        LoanDetailPage(loanId: state.pathParameters['id']!),
                  ),
                ],
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.transactions,
                builder: (_, _) => const TransactionsPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.data,
                builder: (_, _) => const DataGridPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.reports,
                builder: (_, _) => const ReportsPage(),
              ),
            ],
          ),
          StatefulShellBranch(
            routes: [
              GoRoute(
                path: Routes.settings,
                builder: (_, _) => const SettingsPage(),
                routes: [
                  GoRoute(
                    path: 'categorias',
                    builder: (_, _) => const CategoriesPage(),
                  ),
                  GoRoute(
                    path: 'tasas',
                    builder: (_, _) => const SavedRatesPage(),
                  ),
                  GoRoute(
                    path: 'seguridad',
                    builder: (_, _) => const SecurityPage(),
                  ),
                  GoRoute(
                    path: 'privacidad',
                    builder: (_, _) => const PrivacyPolicyPage(),
                  ),
                  GoRoute(
                    path: 'permisos',
                    builder: (_, _) => const PermissionsPage(),
                  ),
                  GoRoute(
                    path: 'captura',
                    builder: (_, _) => const AutoCapturePage(),
                  ),
                  GoRoute(
                    path: 'notificaciones',
                    builder: (_, _) => const NotificationsPage(),
                  ),
                  GoRoute(
                    path: 'comprobantes',
                    builder: (_, _) => const StoragePage(),
                  ),
                  GoRoute(
                    path: 'copias',
                    builder: (_, _) => const BackupPage(),
                  ),
                  GoRoute(
                    path: 'sheets',
                    builder: (_, _) => const SheetsExportPage(),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    ],
  );
  ref.onDispose(router.dispose);
  return router;
});
