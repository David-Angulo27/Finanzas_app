# Reglas financieras

Cada regla de este documento debe tener una prueba automatizada en `test/domain/`.

## Modelo: operaciones y partidas

Cada **operación** (`transaction`) tiene una o más **partidas** (`entries`). Cada partida afecta una cuenta
con un importe con signo. Tarjetas y deudas con personas también son cuentas.

- **Saldo de una cuenta** = saldo inicial + suma de sus partidas.
- **Efecto en ingresos/gastos** de una operación = suma de sus partidas.
  Si la suma es 0, la operación **no es ingreso ni gasto** (transferencias, pagos de tarjeta, préstamos).

### Clasificación de cuentas

| Grupo | Tipos | Cuenta en… |
|---|---|---|
| Dinero disponible | efectivo, banco, billetera digital, ahorro, corriente | Disponible |
| Deuda | tarjeta de crédito, dinero que debo a una persona | Deuda (aparte) |
| Por cobrar | dinero que me deben | "Te deben" (aparte) |

Un saldo de tarjeta negativo = deuda. **Una tarjeta nunca suma al dinero disponible.**
Los totales se calculan **por moneda**; nunca se suman monedas distintas sin conversión explícita.

## Operaciones

| Operación | Partidas | Suma | Resultado |
|---|---|---|---|
| Ingreso $200.000 a Bancolombia | Bancolombia +200.000 | +200.000 | ingreso |
| Gasto $100.000 desde Bancolombia | Bancolombia −100.000 | −100.000 | gasto |
| Gasto $8.000 en efectivo | Efectivo −8.000 | −8.000 | gasto |
| Compra con tarjeta $500.000 | Visa −500.000 | −500.000 | gasto; disponible **sin cambio**; deuda +500.000 |
| Transferencia Bancolombia → Efectivo $100.000 | Bancolombia −100.000, Efectivo +100.000 | 0 | ni ingreso ni gasto; total disponible igual |
| Pago de tarjeta $500.000 | Bancolombia −500.000, Visa +500.000 | 0 | **no** es un gasto nuevo; deuda −500.000 |
| Cuota de manejo $30.000 | Visa −30.000 (tipo `fee`) | −30.000 | gasto; deuda +30.000 |
| Devolución $50.000 a la tarjeta | Visa +50.000 (vinculada a la compra) | +50.000 | reduce el gasto original, no es "ingreso" |
| Ajuste de conciliación −$50.000 | Bancolombia −50.000 (tipo `adjustment`, con motivo) | −50.000 | queda registrado; nunca se edita el saldo |
| Cena $200.000 pagada por mí, 4 personas | Banco −200.000; Juan, Ana, Pedro +50.000 c/u (por cobrar) | −50.000 | mi gasto real = 50.000 |

### Compra a cuotas

- Al comprar, la deuda de la tarjeta aumenta por el **total** (igual que el cupo usado en el banco).
- El plan de cuotas es un calendario vinculado a la compra: capital e **intereses por separado**.
- El interés se registra como gasto financiero cuando se factura; la compra nunca se cuenta dos veces.
- Modificar o eliminar la compra actualiza o anula su plan y cuotas en la misma transacción de base de datos.

### Ahorro

- Si el dinero va a una **cuenta propia registrada** (p. ej. cuenta de ahorros) → es una **transferencia**.
  Puede etiquetarse "Ahorro" para verlo en informes, sin contarlo como gasto.
- Solo es **gasto con categoría Ahorro** cuando el dinero sale a algo que no se registra como cuenta.

## Pruebas obligatorias (punto 46 del documento de requisitos)

- Gasto: $1.000.000 − $100.000 = $900.000
- Ingreso: $1.000.000 + $200.000 = $1.200.000
- Transferencia: Bancolombia $1.000.000 → Efectivo $100.000 ⇒ Bancolombia $900.000, Efectivo $100.000, total $1.000.000
- Tarjeta: compra $500.000 ⇒ disponible sin cambio, deuda +$500.000
- Pago de tarjeta: cuenta −$500.000, deuda −$500.000, el gasto no se duplica
- Además: edición, eliminación, cuotas, devoluciones, ajustes, importación, exportación.

## Validaciones (implementadas en `LedgerRules`)

- Importe siempre mayor que cero (el signo lo decide el tipo de operación).
- Ingreso: solo a cuentas de dinero disponible.
- Gasto: desde dinero disponible o tarjeta de crédito; nunca desde "me deben".
- Transferencia: entre dos cuentas **distintas** de dinero disponible y de la **misma moneda**.
- La moneda del importe debe ser la de la cuenta (nunca se convierte en silencio).
- Cuentas archivadas y categorías desactivadas no se usan en movimientos nuevos (al editar se conserva la original).
- La categoría debe ser del tipo correcto (ingreso/gasto).
- Toda escritura ocurre en una transacción de base de datos: si una validación falla, no queda nada a medias.

## Tarjetas de crédito (Fase 3)

- **Compra con tarjeta** = gasto. Aumenta la deuda y no toca el dinero disponible. A 1 cuota o diferida a N
  (1–72) cuotas; la deuda aumenta por el **total desde el día de la compra**.
- **Calendario de cuotas**: la compra entra en el corte de ese mes (el mismo día del corte incluido); la
  primera cuota vence en el primer día de pago posterior al corte, y luego cada mes. Los días 29–31 se
  ajustan al último día del mes sin "arrastrar" el ajuste.
- **Reparto del capital** en unidades visibles de la moneda (pesos enteros en COP): $1.000.000 / 3 =
  333.333 + 333.333 + 333.334. La suma siempre es exactamente el total.
- **Capital e intereses separados**: las cuotas son solo capital. Intereses y comisiones del extracto se
  registran como **cargo de tarjeta** (categoría "Intereses y comisiones"): gasto que aumenta la deuda.
- **Pago de tarjeta** ≠ gasto: cuenta −X, deuda −X, suma cero. Solo desde dinero disponible y en la misma
  moneda. Marca las cuotas que cubre; eliminarlo las devuelve a pendientes.
- **Cuota de manejo**: cargo automático el día de corte, según su frecuencia. Se genera al abrir la app, en
  una sola transacción que también avanza la fecha del próximo cobro: nunca se duplica. Tarjetas archivadas
  no generan cobros.
- **Editar una compra a cuotas**: si ninguna cuota está pagada, cambiar importe, tarjeta, fecha o número de
  cuotas recalcula el calendario. Si alguna está pagada, solo se pueden cambiar descripción y categoría.
- **Cupo disponible** = cupo − deuda. Superarlo se advierte, no se bloquea (el registro debe reflejar la
  realidad).
- **Pago sugerido** = deuda − cuotas que vencen después del próximo pago. Es una estimación prudente; el
  extracto del banco manda.
- **Saldo a favor** (pagar de más): no es deuda negativa ni dinero disponible; cuenta como "te deben".

## Estado de las pruebas

| Regla | Prueba |
|---|---|
| Punto 46 (gasto, ingreso, transferencia, tarjeta, ejemplo del punto 4) | `test/domain/ledger_rules_test.dart` y `test/data/ledger_repository_test.dart` |
| Edición recalcula saldos (punto 44) | `test/data/ledger_repository_test.dart` |
| Eliminación + deshacer | `test/data/ledger_repository_test.dart` |
| Atomicidad (nada a medias) | `test/data/ledger_repository_test.dart` |
| SQL = `BalanceCalculator` (200 operaciones aleatorias) | `test/data/ledger_repository_test.dart` |
| Tarjeta: compra, pago, cuota de manejo, saldo a favor, calendario, reparto | `test/domain/card_rules_test.dart` |
| Cuotas, pagos, "Deshacer", atomicidad, cuota de manejo sin duplicados | `test/data/card_repository_test.dart` |
| Migración v2 → v3 conserva datos | `test/drift/app_database/migration_test.dart` |
| Devoluciones, ajustes | Fase 7 |
