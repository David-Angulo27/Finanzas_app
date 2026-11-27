import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../../app/daily_tasks.dart';
import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../core/money/currency.dart';
import '../../../domain/profile/user_profile.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../profile/presentation/avatar_view.dart';

class SettingsPage extends ConsumerWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final profile = ref.watch(profileProvider).value;
    if (profile == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final repo = ref.read(profileRepositoryProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListView(
        children: [
          ListTile(
            leading: AvatarView(
              avatarKey: profile.avatarKey,
              displayName: profile.displayName,
            ),
            title: Text(profile.displayName ?? 'Sin nombre'),
            subtitle: const Text('Toca para editar tu perfil'),
            trailing: const Icon(Icons.edit_outlined),
            onTap: () => unawaited(_editProfile(context, ref, profile)),
          ),
          const Divider(),
          const _SectionTitle('Finanzas'),
          ListTile(
            leading: const Icon(Icons.account_balance_outlined),
            title: const Text('Cuentas'),
            subtitle: const Text('Efectivo, bancos y billeteras'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.accounts),
          ),
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('Categorías'),
            subtitle: const Text('Crear, editar o desactivar'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.categories),
          ),
          ListTile(
            leading: const Icon(Icons.savings_outlined),
            title: const Text('Presupuestos'),
            subtitle: const Text('Límites mensuales por categoría'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.budgets),
          ),
          ListTile(
            leading: const Icon(Icons.event_repeat_outlined),
            title: const Text('Recurrentes'),
            subtitle: const Text('Arriendo, salario, suscripciones…'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.recurring),
          ),
          const Divider(),
          const _SectionTitle('Notificaciones'),
          SwitchListTile(
            secondary: const Icon(Icons.notifications_outlined),
            title: const Text('Recordatorios y avisos'),
            subtitle: const Text(
              'Recurrentes por confirmar, pagos de tarjeta y presupuestos. '
              'Se generan en el teléfono; nada sale de él.',
            ),
            isThreeLine: true,
            value: profile.notificationsEnabled,
            onChanged: (v) => unawaited(() async {
              await repo.setNotificationsEnabled(enabled: v);
              final tasks = ref.read(dailyTasksProvider);
              if (v) {
                await ref
                    .read(notificationSchedulerProvider)
                    .requestPermission();
              }
              await tasks.syncNotifications();
            }()),
          ),
          const Divider(),
          const _SectionTitle('Datos'),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('Exportar copia de seguridad'),
            subtitle: const Text(
              'Guarda una copia completa fuera del teléfono (Drive, correo…). '
              'Si desinstalas la app, tus datos solo sobreviven en esa copia.',
            ),
            isThreeLine: true,
            onTap: () => unawaited(_exportBackup(context, ref)),
          ),
          const Divider(),
          const _SectionTitle('Apariencia'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: SegmentedButton<ThemePreference>(
              segments: const [
                ButtonSegment(
                  value: ThemePreference.system,
                  label: Text('Sistema'),
                  icon: Icon(Icons.brightness_auto_outlined),
                ),
                ButtonSegment(
                  value: ThemePreference.light,
                  label: Text('Claro'),
                  icon: Icon(Icons.light_mode_outlined),
                ),
                ButtonSegment(
                  value: ThemePreference.dark,
                  label: Text('Oscuro'),
                  icon: Icon(Icons.dark_mode_outlined),
                ),
              ],
              selected: {profile.themePreference},
              onSelectionChanged: (s) =>
                  unawaited(repo.updateThemePreference(s.first)),
            ),
          ),
          const Divider(),
          const _SectionTitle('Moneda'),
          ListTile(
            title: const Text('Moneda principal'),
            subtitle: const Text(
              'Cada movimiento conserva su propia moneda; esta es la que se '
              'propone por defecto.',
            ),
            trailing: DropdownButton<String>(
              value: profile.mainCurrencyCode,
              underline: const SizedBox.shrink(),
              items: [
                for (final c in Currencies.all)
                  DropdownMenuItem(value: c.code, child: Text(c.code)),
              ],
              onChanged: (code) {
                if (code != null) unawaited(repo.updateMainCurrency(code));
              },
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _exportBackup(BuildContext context, WidgetRef ref) async {
    try {
      final dir = await getTemporaryDirectory();
      final file = await ref.read(backupServiceProvider).createBackup(dir);
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile(file.path, mimeType: 'application/vnd.sqlite3')],
          subject: 'Copia de seguridad — Finanzas',
        ),
      );
    } on Object catch (e) {
      if (context.mounted) showErrorSnack(context, e);
    }
  }

  Future<void> _editProfile(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) async {
    final result = await showModalBottomSheet<({String name, String? avatar})>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ProfileEditor(profile: profile),
    );
    if (result == null) return;
    await ref
        .read(profileRepositoryProvider)
        .updateProfile(displayName: result.name, avatarKey: result.avatar);
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelLarge
          ?.copyWith(color: Theme.of(context).colorScheme.secondary),
    ),
  );
}

class _ProfileEditor extends StatefulWidget {
  const _ProfileEditor({required this.profile});

  final UserProfile profile;

  @override
  State<_ProfileEditor> createState() => _ProfileEditorState();
}

class _ProfileEditorState extends State<_ProfileEditor> {
  late final _name = TextEditingController(text: widget.profile.displayName);
  late String? _avatar = widget.profile.avatarKey;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      24,
      0,
      24,
      24 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _name,
          maxLength: 60,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(labelText: 'Nombre'),
        ),
        const SizedBox(height: 8),
        AvatarPicker(
          selected: _avatar,
          onSelected: (k) => setState(() => _avatar = k),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: () =>
              Navigator.of(context).pop((name: _name.text, avatar: _avatar)),
          child: const Text('Guardar'),
        ),
      ],
    ),
  );
}
