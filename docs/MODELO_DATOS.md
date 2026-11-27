# Modelo de datos

Base de datos SQLite local gestionada con Drift. Fechas guardadas como texto ISO-8601.
Claves foráneas activadas en cada conexión (`PRAGMA foreign_keys = ON`).

## Convenciones

- **Importes**: `INTEGER` en unidad mínima de la moneda (centavos). `$25.000` COP = `2500000`.
- **Ids**: texto UUID v7 en las entidades financieras (preparado para sincronizar).
- **Auditoría**: `created_at`, `updated_at`; borrado lógico con `deleted_at` donde haya historial.
- **Enums**: guardados por nombre (`'system'`, `'dark'`…), no por posición.

## Esquema actual — versión 1 (Fase 1)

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

## Modelo planificado (Fases 2+)

Se agregará mediante migraciones, en la fase correspondiente.

```
accounts           id, nombre, tipo, moneda, saldo_inicial, fecha_inicial, archivada
                   tipos: cash | bank | wallet | savings | checking | credit_card |
                          person_payable (debo a…) | person_receivable (me debe…)
card_details       cuenta (PK/FK), cupo, día de corte, día de pago, cuota de manejo + frecuencia
categories         id, nombre, tipo (ingreso|gasto), emoji, archivada
transactions       id, tipo, fecha, descripción, categoría?, devolución_de?, plan_cuotas?,
                   regla_recurrente?, lote_importación?, conversión (importe, moneda, tasa)?
entries            id, transacción, cuenta, importe con signo, moneda      ← fuente de verdad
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
