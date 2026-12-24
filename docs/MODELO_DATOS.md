# Modelo de datos

Base de datos SQLite local gestionada con Drift. Fechas guardadas como texto ISO-8601.
Claves foráneas activadas en cada conexión (`PRAGMA foreign_keys = ON`).

## Convenciones

- **Importes**: `INTEGER` en unidad mínima de la moneda (centavos). `$25.000` COP = `2500000`.
- **Ids**: texto UUID v7 en las entidades financieras (preparado para sincronizar).
- **Auditoría**: `created_at`, `updated_at`; borrado lógico con `deleted_at` donde haya historial. Un movimiento
  eliminado se borra del todo a los 30 días, con sus partidas y comprobantes (`DeletedPurge`, D76).
- **Enums**: guardados por nombre (`'system'`, `'dark'`…), no por posición.

## Historial de versiones

| Versión | Fase | Cambios |
|---|---|---|
| 1 | 1 | `currencies`, `user_profile` |
| 2 | 2 | `accounts`, `categories`, `transactions`, `entries` + índices; se crean "Efectivo" y las categorías iniciales |
| 3 | 3 | `card_details`, `installment_plans`, `installments`; categorías "Cuota de manejo" e "Intereses y comisiones" |
| 4 | 4 | `budgets`, `recurring_rules`, `notification_log`; `transactions.recurring_rule_id`, `user_profile.notifications_enabled` |
| 5 | 5 | `debit_cards`; `transactions.debit_card_id` |
| 6 | 6 | `import_batches`; `transactions.import_batch_id` |
| 7 | 7 | `reconciliations`, `people`, `debt_details`, `shared_expense_parts`, `attachments`; `transactions.refund_of_id`; `installment_plans.transaction_id` opcional + `description`, `purchase_date`, `prior_paid_count` |
| 8 | D61 | `recurring_rules.priority` (`essential` / `flexible`, por defecto `essential`) |
| 9 | D63 | `accounts`: `institution_id`, `initials`, `color_token`, `network_id`, `institution_manual`, `color_manual`; la migración los llena según el nombre y la entidad de cada cuenta |
| 10 | D66 | `detected_transactions`, `parser_templates`, `keyword_rules`, `merchant_rules`, `recurring_aliases`, `capture_preferences`, `notification_preferences`; `accounts.last_digits` |
| 11 | D67 | `exchange_rates`, `interest_rates`; `transactions` y `recurring_rules`: `original_amount`, `original_currency`, `exchange_rate`; `installment_plans`: `interest_rate`, `interest_basis`, `interest_from`, `note`; `installments.interest_transaction_id` |
| 12 | D68 | `installment_plans.priority` (`essential` / `flexible`, por defecto `essential`) |
| 13 | D68 | `loan_details`, `loan_payments` (préstamos del banco) |
| 14 | D76 | `capture_preferences`: nuevas `sms_invite_pending` y `bank_apps` (reemplaza a `packages`); `sms_enabled` ahora es el permiso de SMS y queda apagado al migrar |
| 15 | D93 | 25 monedas nuevas en `currencies` (`INSERT OR IGNORE`: las de antes no cambian); `reference_rates`; `user_profile.auto_exchange_rates` (por defecto encendida) |
| 16 | D96 | `accounts.payment_key_type` y `accounts.payment_key` (llave Bre-B opcional; vacías al migrar) |
| 17 | D97 | `capture_preferences.home_intro_shows` (INTEGER, por defecto 0): veces que el avatar presentó la bandeja en Inicio; 3 = no sale más |
| 18 | D100 | `transactions.fee_of_id` (FK a `transactions`, RESTRICT): la comisión de un avance apunta al avance; se elimina y se restaura con él. Tipo de movimiento nuevo `cashAdvance` (texto, sin cambio de columna) |
| 19 | D101 | `recurring_rules.is_savings` (BOOLEAN, por defecto 0); `recurring_occurrences` (PK `rule_id` + `date`; `status` `confirmed`/`skipped`; `transaction_id` opcional, SET NULL; CASCADE con la regla): qué se hizo con cada fecha. Frecuencia nueva `semimonthly` (texto, sin cambio de columna) |
| 20 | D102 | `invoices` (PK y FK `transaction_id`, CASCADE; `cufe`, `nit`, `number` opcionales; índice por `cufe`): la factura electrónica de un gasto |
| 21 | D104 | `recurring_rules.debit_card_id` (FK RESTRICT → `debit_cards`, nula = se cobra a la cuenta); `debit_cards.separate_since` (DATETIME?, hora de SQLite: desde cuándo se maneja aparte, con bolsillo); `card_pocket_moves` (`id`, `debit_card_id` FK RESTRICT, `amount` ≠ 0: positivo a la tarjeta, negativo a la cuenta, `currency_code`): pasos de dinero al bolsillo. No son movimientos: no cambian saldos |
| 22 | D106 | `transactions.gmf_amount` (INTEGER?, unidad mínima, siempre COP): el cuatro por mil del movimiento. Ya está en las partidas; nulo = no se aplicó (los de antes) |
| 23 | D109 | `achievements` (PK `key` = nombre del logro; `count` ≥ 0 veces ganado, `celebrated` ≥ 0 veces celebrado, `earned_at` DATETIME? la primera vez, nula si ya lo tenía): los logros; lo que los gana se calcula. `user_profile.celebrate_achievements` (por defecto 1) |

## Tablas de la versión 1

### `currencies`
| Columna | Tipo | Notas |
|---|---|---|
| code | TEXT PK | ISO 4217 (`COP`, `USD`, `EUR`) |
| name | TEXT | |
| symbol | TEXT | `$`, `US$`, `€` |
| minor_units | INTEGER | dígitos de la unidad mínima (ISO) |
| display_decimals | INTEGER | decimales que se muestran normalmente (COP = 0) |

### `user_profile` (una sola fila, `CHECK (id = 1)`)
| Columna | Tipo | Notas |
|---|---|---|
| id | INTEGER PK | siempre 1 |
| display_name | TEXT? | máx. 60 |
| avatar_key | TEXT? | Avatar `avatar:2:<personaje>:<piel>:<cabello>:<ojos>` (D65; solo la configuración, nunca el modelo). Los `voxel:1:…` y `emoji:…` de antes se leen como el más parecido |
| main_currency_code | TEXT FK → currencies | por defecto COP |
| theme_preference | TEXT | `system` / `light` / `dark` |
| onboarding_completed | BOOL | |
| created_at, updated_at | TEXT | |

## Tablas de la versión 2 (Fase 2)

### `accounts`
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | UUID v7 |
| name | TEXT | 1–60, único sin distinguir mayúsculas |
| kind | TEXT | `cash`, `bank`, `savings`, `checking`, `wallet` (+ `creditCard`, `personPayable`, `personReceivable`, `bankLoan`, que se crean en sus pantallas) |
| currency_code | TEXT FK → currencies | no cambia si la cuenta tiene movimientos |
| opening_balance | INTEGER | unidad mínima; el saldo actual se **deriva** |
| opening_date | TEXT | `yyyy-MM-dd` |
| institution | TEXT? | banco/entidad; nunca el número de cuenta |
| institution_id | TEXT? | entidad del catálogo (v9, D63); nulo = "Otra entidad" |
| initials | TEXT? | iniciales del círculo (v9); nulo = ícono genérico |
| color_token | TEXT? | uno de los 12 colores de la app (v9) |
| network_id | TEXT? | franquicia, solo tarjetas de crédito (v9) |
| institution_manual, color_manual | BOOL | los eligió el usuario: no se cambian solos (v9) |
| archived_at | TEXT? | archivada = conserva historial y sigue contando en totales |
| sort_order, created_at, updated_at | | |

### `categories`
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | |
| name | TEXT | 1–40, `UNIQUE(kind, name)` |
| kind | TEXT | `income` / `expense`; no cambia si ya se usó |
| emoji | TEXT | |
| archived_at | TEXT? | desactivada: no se ofrece en movimientos nuevos |

### `transactions`
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | |
| type | TEXT | `income`, `expense`, `transfer` |
| date | TEXT | fecha de calendario `yyyy-MM-dd` (índice) |
| description | TEXT? | máx. 200 |
| category_id | TEXT? FK RESTRICT | obligatoria en ingresos/gastos, nula en transferencias |
| deleted_at | TEXT? | borrado lógico (permite "Deshacer") |

### `entries` (fuente de verdad de saldos)
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | |
| transaction_id | TEXT FK CASCADE | índice |
| account_id | TEXT FK RESTRICT | índice; una cuenta con partidas no se puede borrar |
| amount | INTEGER | con signo, `CHECK (amount <> 0)` |
| currency_code | TEXT FK | igual a la moneda de la cuenta |

Saldo de una cuenta (SQL): `opening_balance + SUM(entries.amount)` de operaciones con `deleted_at IS NULL`.

## Tablas de la versión 3 (Fase 3)

Una tarjeta es una cuenta `kind = creditCard`. Su **deuda es el saldo derivado** de la cuenta (negativo = se
debe). La deuda que había al empezar se guarda como saldo inicial negativo.

Nuevos tipos de operación en `transactions.type` (texto, sin cambio de columnas):
`cardPayment` (pago de tarjeta, suma cero) y `cardFee` (cuota de manejo, intereses, comisiones: gasto).

### `card_details`
| Columna | Tipo | Notas |
|---|---|---|
| account_id | TEXT PK FK CASCADE → accounts | |
| credit_limit | INTEGER | cupo total, `>= 0` |
| statement_day, due_day | INTEGER | 1–31; se ajustan a meses cortos |
| fee_amount, fee_frequency, fee_next_date | ? | cuota de manejo: las tres nulas o las tres con valor (CHECK) |

### `installment_plans` (compra diferida)
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | |
| transaction_id | TEXT UNIQUE FK CASCADE | el gasto completo; el plan solo reparte el capital |
| card_id | TEXT FK RESTRICT | |

### `installments`
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | |
| plan_id | TEXT FK CASCADE | `UNIQUE(plan_id, number)` |
| number, due_date | | vencimiento calculado con corte y pago de la tarjeta |
| principal | INTEGER | solo capital, `> 0`; la suma es exactamente el total |
| paid_by_transaction_id | TEXT? FK SET NULL | pago de tarjeta que la cubrió (índice) |
| paid_manually_on | TEXT? | pagada fuera de la app (p. ej. antes de usarla) |

"Pagada" **se deriva**: `paid_manually_on` no nulo, o un pago vinculado que **no** esté eliminado. Eliminar un
pago devuelve sus cuotas a pendientes sin tocar esta tabla; "Deshacer" las vuelve a marcar.

## Tablas de la versión 4 (Fase 4)

### `budgets` (límite mensual por categoría)
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | |
| category_id | TEXT FK CASCADE → categories | `UNIQUE(category_id, currency_code)` |
| limit_amount | INTEGER | `> 0` |
| currency_code | TEXT FK → currencies | |
| alert_percent | INTEGER | 1–100, por defecto 80 |

Lo gastado **no se guarda**: se deriva de los movimientos del mes (ver reglas financieras).

### `recurring_rules`
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | |
| type | TEXT | `expense`, `income` o `transfer` |
| amount, currency_code | INTEGER, TEXT | importe esperado, `> 0` |
| account_id, to_account_id?, category_id? | TEXT FK RESTRICT | una cuenta o categoría usada por una regla no se borra |
| description | TEXT? | máx. 200 |
| frequency | TEXT | `weekly`, `biweekly`, `monthly`, `bimonthly`, `quarterly`, `semiannual`, `yearly` |
| start_date, end_date? | TEXT | |
| next_date | TEXT | próxima ocurrencia sin registrar ni omitir; avanza en la misma transacción que registra |
| is_automatic | BOOL | por defecto `false` (cada ocurrencia espera confirmación) |
| paused_at | DATETIME? | pausada = no genera ni recuerda |
| priority | TEXT | `essential` o `flexible` (v8, D61); por defecto `essential`. Solo se usa en los gastos |

### `notification_log`
| Columna | Tipo | Notas |
|---|---|---|
| key | TEXT PK | p. ej. `budget:<id>:2026-11:warning`; garantiza que un aviso único se envíe una sola vez |
| sent_at | DATETIME | |

Columnas nuevas: `transactions.recurring_rule_id` (FK SET NULL: borrar la regla conserva sus movimientos) y
`user_profile.notifications_enabled` (por defecto `true`).

## Tablas de la versión 5 (Fase 5)

### `debit_cards` (medio de pago de una cuenta, sin saldo propio)
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | |
| account_id | TEXT FK RESTRICT → accounts | cuenta bancaria, de ahorros, corriente o billetera |
| name | TEXT | 1–40 |
| last_digits | TEXT? | exactamente 4 dígitos (CHECK); **nunca** el número completo |
| archived_at | DATETIME? | archivada = no se ofrece para pagos nuevos |

Columna nueva: `transactions.debit_card_id` (FK RESTRICT: una tarjeta usada se archiva, no se borra). La
tarjeta debe ser de la cuenta de origen de la operación; no cambia ninguna partida.

Desde v21 (D104) una tarjeta puede manejarse aparte (`separate_since`): una parte del saldo de su cuenta se
reparte como su bolsillo con `card_pocket_moves`. El saldo de la cuenta se sigue derivando solo de sus partidas;
`CardPocketRules` reparte ese saldo en disponible + bolsillos, siempre con la misma suma. Archivar la tarjeta (o
unificarla) devuelve su bolsillo a lo disponible y pasa sus recurrentes a la cuenta.

## Tablas de la versión 6 (Fase 6)

### `import_batches` (una importación desde un archivo)
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | |
| file_name | TEXT | nombre del archivo (máx. 200); no se guarda su contenido |
| row_count | INTEGER | movimientos que entraron |
| undone_at | DATETIME? | cuándo se deshizo (sus movimientos quedaron eliminados) |

Columna nueva: `transactions.import_batch_id` (FK SET NULL). Deshacer una importación hace borrado lógico
de todos los movimientos del lote en una transacción.

## Tablas de la versión 7 (Fase 7)

Columna nueva: `transactions.refund_of_id` (FK a `transactions`, RESTRICT, índice): una devolución apunta
a su gasto original. Tipos de operación nuevos (texto en `transactions.type`): `refund`, `adjustment`,
`loan`, `debtPayment`, `sharedExpense`.

### `reconciliations` (conciliación de una cuenta o tarjeta)
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | |
| account_id | TEXT FK RESTRICT | cuenta o tarjeta conciliada (índice) |
| date | TEXT | fecha del saldo real |
| app_balance, real_balance | INTEGER | saldo de la app y saldo real a esa fecha (unidad mínima) |
| currency_code | TEXT | |
| adjustment_id | TEXT? FK SET NULL | ajuste registrado; nulo si cuadraba |

### `people` (personas de deudas y gastos compartidos)
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | |
| name | TEXT | 1–60, único sin distinguir mayúsculas |
| note | TEXT? | máx. 200 |
| archived_at | DATETIME? | se archivan si tienen deudas; se borran solo si no |

### `debt_details` (una deuda con una persona)
Cada deuda es una **cuenta interna** (`accounts.kind` = `personReceivable` "me debe" o `personPayable`
"le debo"); su saldo se deriva de las partidas como cualquier cuenta.
| Columna | Tipo | Notas |
|---|---|---|
| account_id | TEXT PK FK CASCADE | la cuenta interna |
| person_id | TEXT FK RESTRICT | (índice) |
| due_date | TEXT? | vencimiento |

### `shared_expense_parts` (partes de un gasto compartido)
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | |
| transaction_id | TEXT FK CASCADE | el gasto compartido (índice) |
| person_id | TEXT? FK RESTRICT | nulo = mi parte |
| share | INTEGER | `CHECK (share >= 0)`; las partes suman el total |
| debt_account_id | TEXT? FK RESTRICT | deuda interna de esa parte; su estado (pendiente/pagada) se deriva de ella |
| is_payer | BOOL | quién pagó la cuenta |
| sort_order | INTEGER | |

### `attachments` (comprobantes)
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | |
| transaction_id | TEXT FK CASCADE | (índice) |
| file_name | TEXT único | archivo en la carpeta privada `comprobantes/` de la app |
| original_name | TEXT | 1–200, solo para mostrar |
| mime_type | TEXT | el de la lista de `AttachmentRules` (D84); según él se elige cómo mostrarlo |
| size_bytes | INTEGER | `CHECK (size_bytes > 0)` |
| created_at | DATETIME | |

El archivo **no** está en la base de datos; la copia de seguridad lo incluye aparte, o dice que va por fuera (D45, D84). La miniatura
tampoco: se rehace (`cache/miniaturas`). D84 no cambió esta tabla.

### `invoices` (facturas electrónicas, v20, D102)
| Columna | Tipo | Notas |
|---|---|---|
| transaction_id | TEXT PK, FK CASCADE | el gasto; si se elimina (borrado lógico) la factura queda y vuelve con él |
| cufe | TEXT | CUFE o CUDE en minúsculas, hasta 96 (índice; no es único: se puede registrar dos veces tras el aviso) |
| nit | TEXT | NIT del comercio, solo dígitos |
| number | TEXT | número de la factura, hasta 40 |
| created_at, updated_at | DATETIME | |

### `installment_plans` (cambios)
`transaction_id` pasa a ser opcional: un plan sin compra es una compra a cuotas **anterior a la app** (D24,
D41). Columnas nuevas, solo para esos planes: `description`, `purchase_date`, `prior_paid_count` (cuotas
pagadas antes de empezar). Como SQLite no cambia la nulabilidad de una columna, la migración reconstruye la
tabla (`TableMigration`) conservando sus filas e ids.

## Tablas de la versión 10 (captura automática, D66)

Columna nueva: `accounts.last_digits` (TEXT?, exactamente 4 dígitos con CHECK; **nunca** el número completo).

### `detected_transactions` (bandeja "Movimientos detectados")
No tiene partidas ni afecta saldos; al confirmar se crea una operación normal (`transaction_id`). La cuenta, la
categoría, el recurrente y el duplicado **sugeridos no se guardan**: se calculan al mostrarlos, así cambian solos
si el usuario corrige una cuenta o enseña un comercio.
| Columna | Tipo | Notas |
|---|---|---|
| id | TEXT PK | |
| sources | TEXT | `sms`, `googleWallet`, `manual`, separadas por coma |
| type | TEXT | `expense`, `income`, `withdrawal`, `cardPayment` |
| amount | INTEGER? | `> 0`; nulo si no se pudo leer |
| currency_code | TEXT FK | |
| merchant, merchant_key | TEXT? | como venía (máx. 60, sin números largos) y su forma para comparar |
| last4 | TEXT? | 4 dígitos |
| occurred_at, received_at | DATETIME | |
| confidence | TEXT | `low`, `medium`, `high` |
| layer | TEXT | `template`, `generic`, `deviceAi`, `learned` |
| template_id | TEXT? | |
| fingerprint | TEXT | para reconocer el mismo pago por dos fuentes |
| status | TEXT | `pending`, `confirmed`, `discarded`, `linkedToRecurring` (índice) |
| recurring_rule_id?, recurring_occurrence? | TEXT FK SET NULL, TEXT | recurrente con el que se vinculó, y de qué fecha |
| dismissed_rule_ids | TEXT | recurrentes que el usuario dijo que no eran |
| duplicate_dismissed | BOOL | el usuario dijo que no es uno que ya registró |
| transaction_id? | TEXT FK SET NULL | operación registrada al confirmar |
| masked_snippet | TEXT? | fragmento tapado (máx. 160), solo con confianza baja |
| resolved_at | DATETIME? | cuándo se confirmó o descartó |

### Las demás
- `parser_templates`: plantillas descargadas (`remote`) o enseñadas (`learned`); `id` + `origin` PK, `definition`
  en JSON. Una enseñada guarda las palabras que rodean cada dato, no el mensaje. Las de la
  app están en `assets/capture/plantillas.json`.
- `keyword_rules`: palabras clave propias, o de la app pero apagadas (`word` PK).
- `merchant_rules`: qué categoría y cuenta recordar de un comercio (`merchant_key` PK).
- `recurring_aliases`: otros nombres con los que llega el cobro de un recurrente (CASCADE con la regla).
- `capture_preferences` (una fila): captura encendida, fuentes, apps escuchadas, tolerancias. Empieza apagada.
- `notification_preferences` (una fila): qué avisos quiere el usuario y cuándo recordar la copia.

## Cambios de la versión 11 (monedas e intereses, D67)

- `transactions` y `recurring_rules`: `original_amount` (unidad mínima), `original_currency` y `exchange_rate`
  (millonésimas). Las tres nulas si no hubo conversión. Son una copia: no apuntan a `exchange_rates`.
- `installment_plans`: `interest_rate` (partes por millón; nula = tasa cero), `interest_basis` (`monthly` /
  `annual`), `interest_from` (primera cuota con intereses, 1 por defecto) y `note`.
- `installments.interest_transaction_id`: el cargo con el que se registraron sus intereses.
- `exchange_rates`: historial de tasas de cambio. `base_code`, `quote_code`, `value` (millonésimas),
  `last_used_at`; única por pareja y valor.
- `interest_rates`: historial de tasas de interés. `value` (partes por millón), `basis`, `note`, `last_used_at`;
  única por valor y base.

## Tablas de la versión 13 (préstamos, D68)

Un préstamo es una cuenta `bankLoan`; lo que se debe **no se guarda**, es su saldo.

### `loan_details` (condiciones)
| Columna | Tipo | Notas |
|---|---|---|
| account_id | TEXT PK FK → accounts | CASCADE |
| principal | INTEGER | lo que prestó el banco |
| interest_rate, interest_basis | INTEGER?, TEXT? | partes por millón y `monthly` / `annual`; nulas = sin intereses |
| term_count | INTEGER | número de cuotas |
| installment | INTEGER | cuota completa, con seguro |
| insurance | INTEGER | seguro de cada cuota |
| first_due | TEXT | vence la primera cuota sin pagar al crearlo |
| prior_paid_count | INTEGER | cuotas pagadas antes de la app |
| priority | TEXT | `essential` / `flexible`, por defecto `essential` |
| disbursement_id | TEXT? FK → transactions | movimiento con el que entró el dinero |

### `loan_payments` (cómo se repartió un pago)
| Columna | Tipo | Notas |
|---|---|---|
| transaction_id | TEXT PK FK → transactions | CASCADE |
| loan_id | TEXT FK → accounts | CASCADE |
| interest, insurance | INTEGER | lo demás es capital |
| kind | TEXT | `installment` / `extra` (abono a capital: interés y seguro en cero) |
| new_installment | INTEGER? | cuota desde un abono; manda la del último abono sin eliminar, y si no hay, `loan_details.installment` |

## Cambios de la versión 15 (más monedas y tasas de referencia, D93)

- `currencies`: 28 monedas (Latinoamérica, Norteamérica y Europa). El orden para formar parejas de tasas está fijo en
  `Currencies._strength` y no se puede cambiar: los movimientos guardan solo la tasa y su moneda original.
- `user_profile.auto_exchange_rates` (BOOLEAN, por defecto 1): si se piden las tasas de referencia.

### `reference_rates` (caché de las tasas de referencia del día)

| Columna | Tipo | Notas |
|---|---|---|
| currency_code | TEXT PK FK → currencies | todas menos USD |
| per_usd | INTEGER | millonésimas de la moneda por 1 USD, `CHECK (per_usd > 0)` |
| rate_date | TEXT | fecha en que la publicó su banco central (AAAA-MM-DD) |
| provider | TEXT? | banco central (p. ej. `BANREP`); nula si es el promedio |
| fetched_at | DATETIME | cuándo se descargó; se reemplaza toda la tabla de una vez |

Es solo una caché: no la usa ningún movimiento, y las tasas que la persona usa siguen en `exchange_rates`.

## Cambios de la versión 16 (llave Bre-B, D96)

| Columna de `accounts` | Tipo | Notas |
|---|---|---|
| payment_key_type | TEXT? | `phone`, `document`, `email` o `alias` (`PaymentKeyType`) |
| payment_key | TEXT? (máx. 101) | ya limpia y validada por `PaymentKey.parse`; solo en bancos y billeteras en COP |

Sirve para recibir dinero: no es una clave. Van las dos o ninguna; no se lee de los SMS ni sale en lo que se comparte.

Ver [Reglas financieras](REGLAS_FINANCIERAS.md) para cómo las partidas (`entries`) representan cada operación.

## Migraciones

1. Modificar tablas y subir `schemaVersion` en `AppDatabase`.
2. `dart run drift_dev make-migrations` → guarda `drift_schemas/app_database/drift_schema_vN.json`
   y genera pruebas de migración en `test/drift/`.
3. Escribir el paso de migración y completar la prueba (datos de vN-1 sobreviven en vN).

## Fuera de la base de datos (Fase 9)

- **Ajustes de seguridad** (huella del PIN, longitud, huella activada, cuándo bloquear, ocultar en recientes,
  intentos fallidos, espera hasta, fecha de la última copia): en `flutter_secure_storage`. No viajan en las
  copias (D46).
- **Copias en Drive** (D77): activadas, cuenta, frecuencia, Wi-Fi, última copia y fallas (`drive_backup`), y la clave derivada
  (`drive_backup_key`), en `flutter_secure_storage`. No viajan en las copias.
- **Copias internas** antes de restaurar: carpeta privada `respaldos/previas` (últimas 3), que no pasa a otro teléfono.
- **Política aceptada** (versión y fecha): en `flutter_secure_storage` (D73).
- **Archivo de copia**: ver D45 (zip con manifiesto, base de datos y comprobantes; cifrado opcional). Formato 2 (D84): el manifiesto
  nombra en `outside` los comprobantes que no van dentro y si están en Drive. Una copia que los lleva todos sigue en formato 1.
