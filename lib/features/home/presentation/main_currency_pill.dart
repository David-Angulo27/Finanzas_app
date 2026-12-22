import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di.dart';
import '../../../core/money/currency.dart';
import '../../../shared/widgets/currency_picker.dart';

/// "🇨🇴 COP" en el encabezado de Inicio (D94): la moneda principal con su
/// bandera. Al tocarla se elige otra; no cambia ningún movimiento, solo la
/// que se propone al registrar y la de los totales de Inicio.
class MainCurrencyPill extends ConsumerWidget {
  const MainCurrencyPill({super.key});

  static const note =
      'Es la que se propone al registrar y la de los totales de Inicio. '
      'Tus movimientos no cambian.';

  Future<void> _change(BuildContext context, WidgetRef ref, String now) async {
    final code = await showCurrencyPicker(
      context,
      selected: now,
      title: 'Moneda principal',
      note: note,
    );
    if (code == null || code == now) return;
    await ref.read(profileRepositoryProvider).updateMainCurrency(code);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final code = ref.watch(
      profileProvider.select((p) => p.value?.mainCurrencyCode),
    );
    if (code == null || !Currencies.isSupported(code)) {
      return const SizedBox.shrink();
    }
    final currency = Currencies.byCode(code);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    // Como los íconos de la barra, no crece sin límite con la letra grande:
    // así el logo y el nombre siguen cabiendo.
    return MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.3,
      child: Semantics(
        button: true,
        label: 'Moneda principal: ${currency.name}',
        hint: 'Toca para cambiarla',
        excludeSemantics: true,
        child: Tooltip(
          message: 'Moneda principal',
          excludeFromSemantics: true,
          child: InkWell(
            key: const Key('home-currency'),
            customBorder: const StadiumBorder(),
            onTap: () => unawaited(_change(context, ref, code)),
            // 48 de alto para tocarla con facilidad; la píldora se ve de 32.
            child: SizedBox(
              height: 48,
              child: Center(
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: scheme.surfaceContainerHigh,
                    shape: const StadiumBorder(),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(10, 6, 12, 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          currency.flag,
                          style: const TextStyle(fontSize: 18),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          currency.code,
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: scheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
