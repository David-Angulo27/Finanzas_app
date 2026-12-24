import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/profile/user_profile.dart';
import '../features/achievements/achievement_providers.dart';
import '../features/capture/capture_providers.dart';
import '../features/security/presentation/lock_screen.dart';
import '../features/today_widget/today_widget_sync.dart';
import 'di.dart';
import 'launch_intro.dart';
import 'router.dart';
import 'theme/app_theme.dart';

class FinanzasApp extends StatelessWidget {
  const FinanzasApp({super.key});

  @override
  Widget build(BuildContext context) => const LaunchIntro(child: _App());
}

class _App extends ConsumerWidget {
  const _App();

  static const _locale = Locale('es', 'CO');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Mientras se restauran o borran los datos ninguna pantalla usa la base.
    if (ref.watch(databaseSuspendedProvider)) {
      return _StandaloneScreen(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 16),
            Text(ref.read(databaseSuspendedProvider.notifier).message),
          ],
        ),
      );
    }
    final profile = ref.watch(profileProvider);
    // Captura automática: con los datos ya abiertos (D66).
    if (profile.hasValue) ref.watch(captureSyncProvider);
    // Y el widget de la pantalla de inicio (D71).
    if (profile.hasValue) ref.watch(todayWidgetSyncProvider);
    // Y los logros (D109).
    if (profile.hasValue) ref.watch(achievementSyncProvider);

    return switch (profile) {
      AsyncData(:final value) => MaterialApp.router(
        title: 'Hoymoni',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: _themeMode(value.themePreference),
        locale: _locale,
        supportedLocales: const [_locale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: ref.watch(routerProvider),
        // El bloqueo va por encima de todas las pantallas (D64).
        builder: (context, child) => LockGate(child: child!),
      ),
      AsyncError(:final error) => _StandaloneScreen(
        child: _DatabaseError(
          error: error,
          // Cierra la base y la vuelve a abrir desde cero.
          onRetry: () => ref.invalidate(databaseProvider),
        ),
      ),
      // Arranque (debajo de la animación de entrada).
      _ => const _StandaloneScreen(child: CircularProgressIndicator()),
    };
  }

  static ThemeMode _themeMode(ThemePreference p) => switch (p) {
    ThemePreference.system => ThemeMode.system,
    ThemePreference.light => ThemeMode.light,
    ThemePreference.dark => ThemeMode.dark,
  };
}

/// La base de datos no abrió: qué pasó, qué hacer y cómo reintentar.
class _DatabaseError extends StatelessWidget {
  const _DatabaseError({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.error_outline, size: 48, color: theme.colorScheme.error),
          const SizedBox(height: 16),
          Text(
            'No se pudieron abrir tus datos',
            style: theme.textTheme.titleLarge,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 12),
          const Text(
            'Tus datos siguen en el teléfono; la app no borró nada. '
            'Reintenta y, si sigue fallando, reinicia el teléfono. '
            'No borres los datos de la app sin tener una copia de seguridad.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 24),
          FilledButton.icon(
            key: const Key('db-error-retry'),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: const Text('Reintentar'),
          ),
          const SizedBox(height: 16),
          ExpansionTile(
            title: const Text('Detalle técnico'),
            children: [
              SelectableText('$error', style: theme.textTheme.bodySmall),
            ],
          ),
        ],
      ),
    );
  }
}

/// Pantalla mínima mientras la base de datos abre (o si falla al abrir).
class _StandaloneScreen extends StatelessWidget {
  const _StandaloneScreen({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.light(),
    darkTheme: AppTheme.dark(),
    home: Scaffold(body: Center(child: child)),
  );
}
