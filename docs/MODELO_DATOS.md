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

## Modelo planificado (Fases 3+)

Se agregará mediante migraciones, en la fase correspondiente.

```
card_details       cuenta (PK/FK), cupo, día de corte, día de pago, cuota de manejo + frecuencia
transactions (+)   devolución_de?, plan_cuotas?, regla_recurrente?, lote_importación?,
                   conversión (importe, moneda, tasa)?
installment_plans  compra, tarjeta, total, nº cuotas, interés
installments       plan, número, vencimiento, capital, interés, estado, pagada_por?
budgets            categoría, periodo, límite, umbral de alerta
recurring_rules    tipo, importe, cuenta, categoría, frecuencia, inicio, fin?, próxima, automático
people             personas para deudas y gastos compartidos
attachments        transacción, ruta, tamaño, hash
reconciliations    cuenta, fecha, saldo app, saldo real, ajuste generado
import_batches     archivo, fecha, filas (permite deshacer una importación)
```

Ver [Reglas financieras](REGLAS_FINANCIERAS.md) para cómo las partidas (`entries`) representan cada operación.

## Migraciones

1. Modificar tablas y subir `schemaVersion` en `AppDatabase`.
2. `dart run drift_dev make-migrations` → guarda `drift_schemas/app_database/drift_schema_vN.json`
   y genera pruebas de migración en `test/drift/`.
3. Escribir el paso de migración y completar la prueba (datos de vN-1 sobreviven en vN).
