# Modelo de datos

Base de datos SQLite local gestionada con Drift. Fechas guardadas como texto ISO-8601.
Claves foráneas activadas en cada conexión (`PRAGMA foreign_keys = ON`).

## Convenciones

- **Importes**: `INTEGER` en unidad mínima de la moneda (centavos). `$25.000` COP = `2500000`.
- **Ids**: texto UUID v7 en las entidades financieras (preparado para sincronizar).
- **Auditoría**: `created_at`, `updated_at`; borrado lógico con `deleted_at` donde haya historial.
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
| avatar_key | TEXT? | `emoji:🍄`; futuro `local:<nombre>` |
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
| kind | TEXT | `cash`, `bank`, `savings`, `checking`, `wallet` (+ `creditCard`, `personPayable`, `personReceivable` reservados) |
| currency_code | TEXT FK → currencies | no cambia si la cuenta tiene movimientos |
| opening_balance | INTEGER | unidad mínima; el saldo actual se **deriva** |
| opening_date | TEXT | `yyyy-MM-dd` |
| institution | TEXT? | banco/entidad; nunca el número de cuenta |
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

## Modelo planificado (Fases 7+)

Se agregará mediante migraciones, en la fase correspondiente.

```
transactions (+)   devolución_de?, conversión (importe, moneda, tasa)?
people             personas para deudas y gastos compartidos
attachments        transacción, ruta, tamaño, hash
reconciliations    cuenta, fecha, saldo app, saldo real, ajuste generado
```

Ver [Reglas financieras](REGLAS_FINANCIERAS.md) para cómo las partidas (`entries`) representan cada operación.

## Migraciones

1. Modificar tablas y subir `schemaVersion` en `AppDatabase`.
2. `dart run drift_dev make-migrations` → guarda `drift_schemas/app_database/drift_schema_vN.json`
   y genera pruebas de migración en `test/drift/`.
3. Escribir el paso de migración y completar la prueba (datos de vN-1 sobreviven en vN).
