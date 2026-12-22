import 'package:drift/drift.dart';

import '../../../domain/capture/capture.dart';
import '../../../domain/capture/parser_template.dart';
import '../converters.dart';
import 'common.dart';
import 'currencies_table.dart';
import 'ledger_tables.dart';
import 'planning_tables.dart';

/// Movimiento detectado en un SMS o notificación (v10). NO afecta saldos: solo
/// al confirmarlo se registra una operación ([transactionId]).
///
/// El texto del mensaje nunca se guarda: solo los campos que se leyeron y, si
/// no se leyó bien, un fragmento ya tapado ([maskedSnippet]). La cuenta y la
/// categoría sugeridas tampoco: se calculan al mostrarlo.
@DataClassName('DetectedTransactionRow')
@TableIndex(name: 'idx_detected_status', columns: {#status})
class DetectedTransactionTable extends Table with AuditColumns {
  @override
  String get tableName => 'detected_transactions';

  TextColumn get id => text()();

  /// Una o más fuentes, separadas por coma.
  TextColumn get sources => text().map(const CaptureSourcesConverter())();
  TextColumn get type => textEnum<DetectedType>()();

  /// Nulo si no se pudo leer: hay que completarlo antes de confirmar.
  IntColumn get amount => integer().nullable()();
  TextColumn get currencyCode => text().references(CurrencyTable, #code)();
  TextColumn get merchant => text().withLength(max: 60).nullable()();
  TextColumn get merchantKey => text().nullable()();
  TextColumn get last4 => text().nullable()();
  DateTimeColumn get occurredAt => dateTime()();
  DateTimeColumn get receivedAt => dateTime()();
  TextColumn get confidence => textEnum<CaptureConfidence>()();
  TextColumn get layer => textEnum<ExtractionLayer>()();
  TextColumn get templateId => text().nullable()();
  TextColumn get fingerprint => text()();
  TextColumn get status =>
      textEnum<DetectedStatus>().withDefault(const Constant('pending'))();

  /// Recurrente con el que se vinculó, y de qué fecha.
  TextColumn get recurringRuleId => text().nullable().references(
    RecurringRuleTable,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get recurringOccurrence =>
      text().map(const LocalDateConverter()).nullable()();

  /// Recurrentes que el usuario dijo que no eran, separados por coma.
  TextColumn get dismissedRuleIds =>
      text().map(const IdSetConverter()).withDefault(const Constant(''))();

  /// El usuario dijo que no es un movimiento que ya había registrado.
  BoolColumn get duplicateDismissed =>
      boolean().withDefault(const Constant(false))();

  /// Operación que se registró al confirmarlo.
  TextColumn get transactionId => text().nullable().references(
    TransactionTable,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get maskedSnippet => text().withLength(max: 160).nullable()();

  /// Cuándo se confirmó o descartó.
  DateTimeColumn get resolvedAt => dateTime().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
    'CHECK (amount IS NULL OR amount > 0)',
    'CHECK (last4 IS NULL OR (length(last4) = 4 AND '
        "last4 GLOB '[0-9][0-9][0-9][0-9]'))",
  ];
}

/// Plantillas descargadas o enseñadas por el usuario (v10). Las de la app van
/// en `assets/capture/plantillas.json`.
@DataClassName('ParserTemplateRow')
class ParserTemplateTable extends Table with AuditColumns {
  @override
  String get tableName => 'parser_templates';

  TextColumn get id => text()();
  TextColumn get issuer => text().withLength(min: 1, max: 60)();
  TextColumn get origin => textEnum<TemplateOrigin>()();
  IntColumn get version => integer()();

  /// La plantilla completa, en JSON.
  TextColumn get definition => text()();

  @override
  Set<Column<Object>> get primaryKey => {id, origin};
}

/// Palabras clave propias, o de la app pero apagadas (v10).
@DataClassName('KeywordRuleRow')
class KeywordRuleTable extends Table with AuditColumns {
  @override
  String get tableName => 'keyword_rules';

  TextColumn get word => text().withLength(min: 1, max: 40)();
  TextColumn get type => textEnum<DetectedType>()();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  @override
  Set<Column<Object>> get primaryKey => {word};
}

/// Lo que el usuario pidió recordar de un comercio (v10).
@DataClassName('MerchantRuleRow')
class MerchantRuleTable extends Table with AuditColumns {
  @override
  String get tableName => 'merchant_rules';

  /// Nombre del comercio en su forma para comparar.
  TextColumn get merchantKey => text().withLength(min: 1, max: 60)();

  /// Nombre para mostrar.
  TextColumn get name => text().withLength(min: 1, max: 60)();
  TextColumn get categoryId => text().nullable().references(
    CategoryTable,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get accountId => text().nullable().references(
    AccountTable,
    #id,
    onDelete: KeyAction.setNull,
  )();

  @override
  Set<Column<Object>> get primaryKey => {merchantKey};
}

/// Otros nombres con los que llega el cobro de un recurrente (v10): Netflix
/// puede llegar como "NFLX".
@DataClassName('RecurringAliasRow')
class RecurringAliasTable extends Table with AuditColumns {
  @override
  String get tableName => 'recurring_aliases';

  TextColumn get ruleId =>
      text().references(RecurringRuleTable, #id, onDelete: KeyAction.cascade)();

  /// En su forma para comparar.
  TextColumn get alias => text().withLength(min: 1, max: 60)();

  @override
  Set<Column<Object>> get primaryKey => {ruleId, alias};
}

/// Ajustes de la captura automática (v10). Una sola fila (id = 1).
@DataClassName('CapturePreferencesRow')
class CapturePreferencesTable extends Table with AuditColumns {
  @override
  String get tableName => 'capture_preferences';

  IntColumn get id => integer()();

  /// Apagada hasta que el usuario la active.
  BoolColumn get isEnabled => boolean().withDefault(const Constant(false))();

  /// Leer los SMS del banco al llegar. Apagado hasta que el usuario acepte el
  /// aviso y dé el permiso (v14).
  BoolColumn get smsEnabled => boolean().withDefault(const Constant(false))();
  BoolColumn get walletEnabled => boolean().withDefault(const Constant(true))();

  /// Apps de bancos cuyos avisos se leen, separadas por coma (v14). Nunca una
  /// de mensajes.
  TextColumn get bankApps =>
      text().map(const IdSetConverter()).withDefault(const Constant(''))();

  /// Antes detectaba los SMS por sus notificaciones: falta invitarlo a activar
  /// el permiso de SMS (v14).
  BoolColumn get smsInvitePending =>
      boolean().withDefault(const Constant(false))();

  /// Diferencia de importe y de días que se acepta al comparar con un
  /// recurrente.
  IntColumn get tolerancePercent => integer().withDefault(const Constant(5))();
  IntColumn get windowDays => integer().withDefault(const Constant(5))();

  /// Etiqueta "Nuevo" de la bandeja y pantalla de novedad.
  DateTimeColumn get inboxFirstSeenAt => dateTime().nullable()();
  DateTimeColumn get inboxOpenedAt => dateTime().nullable()();
  DateTimeColumn get introSeenAt => dateTime().nullable()();

  /// Veces que el avatar presentó "Movimientos detectados" en Inicio (v17,
  /// D97); 3 = ya no sale.
  IntColumn get homeIntroShows => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
    'CHECK (id = 1)',
    'CHECK (tolerance_percent BETWEEN 0 AND 50)',
    'CHECK (window_days BETWEEN 0 AND 15)',
  ];
}

/// Qué notificaciones quiere el usuario (v10). Una sola fila (id = 1).
@DataClassName('NotificationPreferencesRow')
class NotificationPreferencesTable extends Table with AuditColumns {
  @override
  String get tableName => 'notification_preferences';

  IntColumn get id => integer()();
  BoolColumn get sms => boolean().withDefault(const Constant(true))();
  BoolColumn get wallet => boolean().withDefault(const Constant(true))();
  BoolColumn get matches => boolean().withDefault(const Constant(true))();
  BoolColumn get recurring => boolean().withDefault(const Constant(true))();
  BoolColumn get backup => boolean().withDefault(const Constant(true))();
  BoolColumn get other => boolean().withDefault(const Constant(true))();

  /// Recordatorio de copia: día (1 = lunes … 7 = domingo) y minuto del día.
  IntColumn get backupWeekday => integer().withDefault(const Constant(7))();
  IntColumn get backupMinute => integer().withDefault(const Constant(1140))();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<String> get customConstraints => [
    'CHECK (id = 1)',
    'CHECK (backup_weekday BETWEEN 1 AND 7)',
    'CHECK (backup_minute BETWEEN 0 AND 1439)',
  ];
}
