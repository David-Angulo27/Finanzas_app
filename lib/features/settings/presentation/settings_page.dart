import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../app/router.dart';
import '../../../app/sheets_export.dart';
import '../../../app/theme/soft_transitions.dart';
import '../../../core/money/currency.dart';
import '../../../data/io/app_shortcuts.dart';
import '../../../domain/achievements/achievement.dart';
import '../../../domain/profile/user_profile.dart';
import '../../../shared/widgets/currency_picker.dart';
import '../../../shared/widgets/dialogs.dart';
import '../../../shared/widgets/glass_app_bar.dart';
import '../../../shared/widgets/list_divider.dart';
import '../../../shared/widgets/page_insets.dart';
import '../../../shared/widgets/page_list_view.dart';
import '../../account/presentation/account_section.dart';
import '../../account/presentation/erase_data.dart';
import '../../achievements/achievement_providers.dart';
import '../../capture/presentation/auto_capture_page.dart';
import '../../home/presentation/main_currency_pill.dart';
import '../../privacy/presentation/contact_dialog.dart';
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
      extendBodyBehindAppBar: true,
      appBar: const GlassAppBar(title: Text('Ajustes'), large: true),
      body: PageListView(
        padding: pageInsets(context, EdgeInsets.zero),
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
          const _AchievementsTile(),
          const Divider(),
          const _SectionTitle('Cuenta'),
          const AccountSection(),
          const Divider(),
          const _SectionTitle('Finanzas'),
          ListTile(
            leading: const Icon(Icons.account_balance_outlined),
            title: const Text('Cuentas'),
            subtitle: const Text('Efectivo, bancos y billeteras'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.accounts),
          ),
          const RowDivider(),
          ListTile(
            leading: const Icon(Icons.category_outlined),
            title: const Text('Categorías'),
            subtitle: const Text('Crear, editar o desactivar'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.categories),
          ),
          const RowDivider(),
          ListTile(
            leading: const Icon(Icons.savings_outlined),
            title: const Text('Presupuestos'),
            subtitle: const Text('Límites mensuales por categoría'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.budgets),
          ),
          const RowDivider(),
          ListTile(
            leading: const Icon(Icons.event_repeat_outlined),
            title: const Text('Recurrentes'),
            subtitle: const Text('Arriendo, salario, suscripciones…'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.recurring),
          ),
          const RowDivider(),
          ListTile(
            leading: const Icon(Icons.percent_outlined),
            title: const Text('Tasas guardadas'),
            subtitle: const Text(
              'De cambio (también las de referencia del día) y de interés',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.rates),
          ),
          const Divider(),
          const _SectionTitle('Captura automática'),
          const CaptureSettingsTile(),
          const Divider(),
          const _SectionTitle('Avisos'),
          ListTile(
            leading: const Icon(Icons.notifications_outlined),
            title: const Text('Notificaciones'),
            subtitle: Text(
              profile.notificationsEnabled
                  ? 'Qué avisos quieres y cuándo'
                  : 'Apagadas',
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.notifications),
          ),
          const Divider(),
          const _SectionTitle('Copias y almacenamiento'),
          ListTile(
            leading: const Icon(Icons.backup_outlined),
            title: const Text('Copias de seguridad'),
            subtitle: const Text(
              'Crear, restaurar o deshacer una restauración. Si desinstalas '
              'la app, tus datos solo sobreviven en una copia.',
            ),
            isThreeLine: true,
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.backups),
          ),
          const RowDivider(),
          ListTile(
            key: const Key('settings-storage'),
            leading: const Icon(Icons.attach_file),
            title: const Text('Comprobantes y almacenamiento'),
            subtitle: const Text('Cuánto ocupan tus fotos y archivos'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.storage),
          ),
          if (ref.watch(sheetsAccessProvider).isSupported) ...[
            const RowDivider(),
            ListTile(
              key: const Key('settings-sheets'),
              leading: const Icon(Icons.table_chart_outlined),
              title: const Text('Google Sheets'),
              subtitle: const Text(
                'Tus movimientos en una hoja de cálculo de tu Drive',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.go(Routes.sheets),
            ),
          ],
          const Divider(),
          const _SectionTitle('Privacidad y seguridad'),
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: const Text('Seguridad'),
            subtitle: const Text('PIN, huella y pantalla oculta'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.security),
          ),
          const RowDivider(),
          ListTile(
            key: const Key('settings-permissions'),
            leading: const Icon(Icons.verified_user_outlined),
            title: const Text('Permisos'),
            subtitle: const Text('Qué usa la app y para qué'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.permissions),
          ),
          const RowDivider(),
          ListTile(
            key: const Key('settings-privacy-policy'),
            leading: const Icon(Icons.policy_outlined),
            title: const Text('Política de privacidad'),
            subtitle: const Text('Qué pasa con tus datos'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => context.go(Routes.privacyPolicy),
          ),
          const RowDivider(),
          ListTile(
            key: const Key('settings-contact'),
            leading: const Icon(Icons.mail_outlined),
            title: const Text('Contacto'),
            subtitle: const Text('Preguntas y reclamos sobre tus datos'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => unawaited(showContact(context)),
          ),
          const RowDivider(),
          const EraseDataSection(),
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
            trailing: TextButton.icon(
              key: const Key('settings-main-currency'),
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.arrow_drop_down),
              label: CurrencyBadge(
                Currencies.byCode(profile.mainCurrencyCode),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              onPressed: () async {
                final code = await showCurrencyPicker(
                  context,
                  selected: profile.mainCurrencyCode,
                  title: 'Moneda principal',
                  note: MainCurrencyPill.note,
                );
                if (code != null) unawaited(repo.updateMainCurrency(code));
              },
            ),
          ),
          const Divider(),
          if (defaultTargetPlatform == TargetPlatform.android) ...[
            const _SectionTitle('Accesos directos'),
            ListTile(
              key: const Key('settings-quick-tile'),
              leading: const Icon(Icons.north_east),
              title: const Text('Agregar gasto en los ajustes rápidos'),
              subtitle: const Text(
                'Un mosaico para registrar un gasto sin buscar la app. '
                'También puedes mantener presionado el ícono de Hoymoni.',
              ),
              onTap: () => unawaited(_offerTile(context, ref)),
            ),
            const Divider(),
          ],
          const _SectionTitle('Acerca de'),
          ListTile(
            key: const Key('settings-suggestions'),
            leading: const Icon(Icons.rate_review_outlined),
            title: const Text('Envíanos tus sugerencias'),
            subtitle: const Text(
              'Se abre un formulario en tu navegador. No pide tu nombre ni '
              'tu correo.',
            ),
            trailing: const Icon(Icons.open_in_new),
            onTap: () => unawaited(_openSuggestions(context, ref)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            child: Text(
              'Hoymoni es una app independiente para registrar tus finanzas. '
              'Los nombres de bancos, billeteras y franquicias se muestran '
              'solo como referencia para que identifiques tus cuentas, y '
              'pertenecen a sus respectivos titulares. Hoymoni no está '
              'afiliada, patrocinada ni respaldada por ninguna entidad '
              'financiera, y no se conecta con tus cuentas reales.',
              key: const Key('legal-notice'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          // Solo la versión, sin nada más. Si el teléfono no la da, no se
          // muestra.
          if (ref.watch(appVersionProvider).value case final version?)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
              child: Text(
                'Versión $version',
                key: const Key('app-version'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
        ],
      ),
    );
  }

  Future<void> _editProfile(
    BuildContext context,
    WidgetRef ref,
    UserProfile profile,
  ) async {
    final result = await showSoftSheet<({String name, String? avatar})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _ProfileEditor(profile: profile),
    );
    if (result == null) return;
    await ref
        .read(profileRepositoryProvider)
        .updateProfile(displayName: result.name, avatarKey: result.avatar);
  }
}

/// Le pide al teléfono que ofrezca el mosaico "Agregar gasto" (D89). Donde
/// no se puede (antes de Android 13 o en algunas marcas), explica cómo
/// agregarlo a mano.
Future<void> _offerTile(BuildContext context, WidgetRef ref) async {
  final answer = await ref.read(appShortcutsProvider).offerTile();
  if (!context.mounted) return;
  void say(String text) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));
  switch (answer) {
    case TileOffer.added:
      say('Listo: "Agregar gasto" ya está en tus ajustes rápidos.');
    case TileOffer.already:
      say('"Agregar gasto" ya está en tus ajustes rápidos.');
    case TileOffer.declined:
      break;
    case TileOffer.unsupported || TileOffer.unavailable:
      await showInfoDialog(
        context,
        title: 'Agrégalo a mano',
        message:
            'Desliza hacia abajo desde la parte de arriba de la pantalla '
            'hasta ver todos los mosaicos, toca el lápiz para editarlos y '
            'arrastra "Agregar gasto" a tus mosaicos.',
      );
  }
}

/// Abre el formulario de sugerencias (D92). Sin navegador, lo dice.
Future<void> _openSuggestions(BuildContext context, WidgetRef ref) async {
  final opened = await ref.read(externalLinksProvider).suggestions();
  if (opened || !context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      const SnackBar(
        content: Text('No hay un navegador para abrir el formulario.'),
      ),
    );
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
  Widget build(BuildContext context) => SingleChildScrollView(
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
        AvatarEditor(selected: _avatar, onChanged: (k) => _avatar = k),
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

/// El acceso a los logros (D109), junto al perfil: cuántos van ganados.
class _AchievementsTile extends ConsumerWidget {
  const _AchievementsTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final earned = (ref.watch(achievementsProvider).value ?? const [])
        .where((r) => r.isEarned)
        .length;
    return ListTile(
      key: const Key('settings-achievements'),
      leading: const Icon(Icons.emoji_events_outlined),
      title: const Text('Logros'),
      subtitle: Text('$earned de ${Achievement.values.length}'),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => context.go(Routes.achievements),
    );
  }
}
