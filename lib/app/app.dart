import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../domain/profile/user_profile.dart';
import '../features/security/presentation/lock_screen.dart';
import 'di.dart';
import 'router.dart';
import 'theme/app_theme.dart';

class FinanzasApp extends ConsumerWidget {
  const FinanzasApp({super.key});

  static const _locale = Locale('es', 'CO');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Mientras se restaura una copia ninguna pantalla usa la base de datos.
    if (ref.watch(databaseSuspendedProvider)) {
      return const _StandaloneScreen(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Restaurando tus datos…'),
          ],
        ),
      );
    }
    final profile = ref.watch(profileProvider);

    return switch (profile) {
      AsyncData(:final value) => MaterialApp.router(
        title: 'Finanzas',
        debugShowCheckedModeBanner: false,
        theme: AppTheme.light(),
        darkTheme: AppTheme.dark(),
        themeMode: _themeMode(value.themePreference),
        locale: _locale,
        supportedLocales: const [_locale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        routerConfig: ref.watch(routerProvider),
        // El bloqueo va por encima de todas las pantallas.
        builder: (context, child) => LockGate(child: child!),
      ),
      AsyncError(:final error) => _StandaloneScreen(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            'No se pudo abrir la base de datos.\n\n$error',
            textAlign: TextAlign.center,
          ),
        ),
      ),
      _ => const _StandaloneScreen(child: CircularProgressIndicator()),
    };
  }

  static ThemeMode _themeMode(ThemePreference p) => switch (p) {
    ThemePreference.system => ThemeMode.system,
    ThemePreference.light => ThemeMode.light,
    ThemePreference.dark => ThemeMode.dark,
  };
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
