import 'institution.dart';
import 'institution_detector.dart';

/// Cómo se ve una cuenta o tarjeta (D63). Se guarda con ella y la imagen se
/// arma siempre a partir del catálogo y la paleta: nunca se guardan logos.
final class AccountLook {
  const AccountLook({
    this.institutionId,
    this.initials,
    this.color,
    this.network,
    this.institutionManual = false,
    this.colorManual = false,
  });

  /// El que corresponde a un nombre (cuentas nuevas sin elegir nada y
  /// cuentas anteriores a D63). [institution] es lo que el usuario escribió
  /// en "Banco o entidad": manda sobre el nombre.
  factory AccountLook.detected({
    required String name,
    String? institution,
    bool isCash = false,
    bool isCard = false,
  }) {
    if (isCash) return const AccountLook(color: cashColor);
    final fromInstitution = detectInstitution(institution ?? '');
    final fromName = detectInstitution(name);
    // Solo lo seguro: aquí no hay a quién preguntarle.
    final found = fromInstitution.sure ?? fromName.sure;
    final typed = institution?.trim() ?? '';
    return AccountLook(
      institutionId: found?.id,
      initials: found == null
          ? initialsOf(typed.isEmpty ? name : typed)
          : found.initials,
      // "Banco o entidad" lo escribió el usuario: cuenta como elegida a mano.
      institutionManual:
          typed.isNotEmpty && (found == null || found == fromInstitution.sure),
      color: found?.color ?? defaultColor,
      network: isCard ? fromName.network ?? fromInstitution.network : null,
    );
  }

  static const defaultColor = LookColor.grafito;
  static const cashColor = LookColor.esmeralda;

  final String? institutionId;

  /// `null` = se muestra el ícono genérico del tipo de cuenta.
  final String? initials;
  final LookColor? color;

  /// Franquicia (solo tarjetas de crédito).
  final CardNetwork? network;

  /// La eligió el usuario: no se vuelve a cambiar sola.
  final bool institutionManual;
  final bool colorManual;

  Institution? get institution => Institutions.byId(institutionId);
}

/// Lo que se va eligiendo en el formulario. La elección manual siempre gana
/// sobre la detección.
final class LookDraft {
  const LookDraft({
    this.institution,
    this.customName = '',
    this.color = AccountLook.defaultColor,
    this.network,
    this.institutionManual = false,
    this.colorManual = false,
    this.networkManual = false,
  });

  /// Desde lo guardado. [institutionName] es el texto de "Banco o entidad".
  factory LookDraft.from(AccountLook look, {String? institutionName}) =>
      LookDraft(
        institution: look.institution,
        customName: look.institution == null ? institutionName ?? '' : '',
        color: look.color ?? AccountLook.defaultColor,
        network: look.network,
        institutionManual: look.institutionManual,
        colorManual: look.colorManual,
        networkManual: look.network != null,
      );

  /// `null` = "Otra entidad".
  final Institution? institution;

  /// Nombre de "Otra entidad" (opcional).
  final String customName;
  final LookColor color;
  final CardNetwork? network;
  final bool institutionManual;
  final bool colorManual;
  final bool networkManual;

  /// Aplica lo reconocido en el nombre, sin tocar lo elegido a mano.
  LookDraft detected(Detection d) {
    final next = institutionManual ? institution : d.sure;
    return LookDraft(
      institution: next,
      customName: customName,
      color: colorManual ? color : next?.color ?? AccountLook.defaultColor,
      network: networkManual ? network : d.network,
      institutionManual: institutionManual,
      colorManual: colorManual,
      networkManual: networkManual,
    );
  }

  /// Entidad elegida a mano; `null` = "Otra entidad".
  LookDraft withInstitution(Institution? chosen) => LookDraft(
    institution: chosen,
    customName: customName,
    color: colorManual ? color : chosen?.color ?? AccountLook.defaultColor,
    network: network,
    institutionManual: true,
    colorManual: colorManual,
    networkManual: networkManual,
  );

  LookDraft withCustomName(String name) => LookDraft(
    institution: institution,
    customName: name,
    color: color,
    network: network,
    institutionManual: institutionManual,
    colorManual: colorManual,
    networkManual: networkManual,
  );

  LookDraft withColor(LookColor chosen) => LookDraft(
    institution: institution,
    customName: customName,
    color: chosen,
    network: network,
    institutionManual: institutionManual,
    colorManual: true,
    networkManual: networkManual,
  );

  /// Franquicia elegida a mano; `null` = ninguna.
  LookDraft withNetwork(CardNetwork? chosen) => LookDraft(
    institution: institution,
    customName: customName,
    color: color,
    network: chosen,
    institutionManual: institutionManual,
    colorManual: colorManual,
    networkManual: true,
  );

  /// Lo que se guarda para una cuenta llamada [name].
  AccountLook toLook(String name, {bool isCash = false, bool isCard = false}) {
    final found = isCash ? null : institution;
    final custom = customName.trim();
    return AccountLook(
      institutionId: found?.id,
      initials: isCash
          ? null
          : found != null
          ? found.initials
          : initialsOf(custom.isEmpty ? name : custom),
      color: isCash && !colorManual ? AccountLook.cashColor : color,
      network: isCard ? network : null,
      institutionManual: !isCash && institutionManual,
      colorManual: colorManual,
    );
  }

  /// El texto de "Banco o entidad" que acompaña a la cuenta.
  String? institutionName({bool isCash = false}) =>
      isCash ? null : institution?.name ?? customName;
}
