import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/privacy.dart';
import '../../../domain/privacy/privacy_policy.dart';
import 'privacy_policy_page.dart';

/// La casilla para autorizar el tratamiento de datos, sin marcar, y el
/// enlace a la política.
class PrivacyTickBox extends ConsumerWidget {
  const PrivacyTickBox({this.color, super.key});

  /// Del texto, sobre fondos de color.
  final Color? color;

  /// Lo que se dice si se intenta seguir sin marcarla.
  static const missing =
      'Para continuar, lee la Política de privacidad y marca la casilla.';

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ticked = ref.watch(privacyTickProvider);
    final color = this.color;
    final style = Theme.of(context).textTheme.bodyMedium
        ?.copyWith(color: color);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CheckboxListTile(
          key: const Key('privacy-tick'),
          value: ticked,
          onChanged: (v) =>
              ref.read(privacyTickProvider.notifier).set(ticked: v ?? false),
          title: Text(PrivacyPolicy.consent, style: style),
          controlAffinity: ListTileControlAffinity.leading,
          contentPadding: EdgeInsets.zero,
          horizontalTitleGap: 4,
          dense: true,
          visualDensity: VisualDensity.compact,
          side: color == null ? null : BorderSide(color: color, width: 2),
        ),
        Padding(
          padding: const EdgeInsets.only(left: 28),
          child: TextButton(
            key: const Key('privacy-read'),
            style: color == null
                ? null
                : TextButton.styleFrom(foregroundColor: color),
            onPressed: () => unawaited(showPrivacyPolicy(context)),
            child: Text(
              'Leer la Política de privacidad',
              style: TextStyle(
                decoration: TextDecoration.underline,
                decorationColor: color,
              ),
            ),
          ),
        ),
      ],
    );
  }
}
