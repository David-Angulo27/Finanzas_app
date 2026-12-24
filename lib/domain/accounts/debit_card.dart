import '../../core/money/money.dart';
import '../errors.dart';
import 'account.dart';
import 'card_pocket.dart';

/// Tarjeta débito: un medio de pago de una cuenta bancaria o billetera.
///
/// NO es una cuenta: no tiene saldo propio. Pagar con ella descuenta del
/// saldo derivado de la cuenta vinculada; la tarjeta solo indica con qué se
/// pagó. Si se maneja aparte (D104), una parte de ese saldo se aparta como
/// su bolsillo (`CardPocketRules`), sin crear dinero. Nunca se guarda el número completo: como mucho los últimos 4
/// dígitos, para distinguir tarjetas del mismo banco.
final class DebitCard {
  const DebitCard({
    required this.id,
    required this.accountId,
    required this.name,
    this.lastDigits,
    this.isArchived = false,
    this.separateSince,
  });

  final String id;
  final String accountId;
  final String name;

  /// Últimos 4 dígitos (opcional).
  final String? lastDigits;
  final bool isArchived;

  /// Desde cuándo se maneja aparte, con su bolsillo (D104). Nulo: todo
  /// unificado con la cuenta, como siempre.
  final DateTime? separateSince;

  bool get isSeparate => separateSince != null && !isArchived;

  /// Texto corto para listas: "Débito Bancolombia ••1234".
  String get label => labelFor(name, lastDigits);

  static String labelFor(String name, String? lastDigits) =>
      lastDigits == null ? name : '$name ••$lastDigits';
}

final class DebitCardInput {
  const DebitCardInput({
    required this.accountId,
    required this.name,
    this.lastDigits,
  });

  final String accountId;
  final String name;
  final String? lastDigits;
}

abstract final class DebitCardRules {
  static const maxNameLength = 40;

  /// Normaliza y valida. Devuelve el nombre y los dígitos limpios.
  ///
  /// [keepsArchivedAccount]: al editar una tarjeta sin cambiarle la cuenta,
  /// se permite aunque esa cuenta ya esté archivada.
  static ({String name, String? lastDigits}) validate(
    DebitCardInput input,
    Account? account, {
    bool keepsArchivedAccount = false,
  }) {
    final name = input.name.trim();
    if (name.isEmpty) {
      throw const DomainException('Ponle un nombre a la tarjeta.');
    }
    if (name.length > maxNameLength) {
      throw const DomainException(
        'El nombre de la tarjeta admite hasta $maxNameLength caracteres.',
      );
    }
    final lastDigits = cleanLastDigits(input.lastDigits);
    if (account == null) {
      throw const DomainException('Selecciona la cuenta de la tarjeta.');
    }
    if (!account.kind.supportsDebitCards) {
      throw DomainException(
        '"${account.name}" es ${account.kind.label.toLowerCase()}: las '
        'tarjetas débito se vinculan a cuentas bancarias o billeteras.',
      );
    }
    if (account.isArchived && !keepsArchivedAccount) {
      throw DomainException(
        'La cuenta "${account.name}" está archivada. Reactívala para '
        'agregarle tarjetas.',
      );
    }
    return (name: name, lastDigits: lastDigits);
  }
}

abstract interface class DebitCardRepository {
  /// Todas las tarjetas débito (activas y archivadas), observadas en vivo.
  Stream<List<DebitCard>> watchAll();

  Future<String> create(DebitCardInput input);

  /// No permite cambiar la cuenta si la tarjeta ya se usó: esos pagos
  /// quedarían vinculados a una cuenta distinta de la que los pagó.
  Future<void> update(String id, DebitCardInput input);

  /// Archivar conserva los movimientos; deja de ofrecerse para pagos nuevos.
  Future<void> setArchived(String id, {required bool archived});

  /// Solo elimina tarjetas que nunca se usaron. Usadas → archivar.
  Future<void> deleteIfUnused(String id);

  /// Maneja la tarjeta aparte, con su bolsillo, o la vuelve a unificar con
  /// la cuenta (D104). Al unificarla, lo de su bolsillo vuelve a lo
  /// disponible. No cambia ningún saldo ni movimiento.
  Future<void> setSeparate(String id, {required bool separate});

  /// Reparto del saldo de [accountId] entre lo disponible y los bolsillos,
  /// observado en vivo (D104).
  Stream<PocketSplit> watchSplit(String accountId);

  /// Pasa [amount] de la cuenta al bolsillo de [cardId] o, si [toCard] es
  /// falso, del bolsillo a la cuenta. No crea movimientos.
  Future<void> movePocket(String cardId, Money amount, {required bool toCard});
}
