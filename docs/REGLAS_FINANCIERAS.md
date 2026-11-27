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

## Estado de las pruebas

| Regla | Prueba |
|---|---|
| Punto 46 (gasto, ingreso, transferencia, tarjeta, ejemplo del punto 4) | `test/domain/ledger_rules_test.dart` y `test/data/ledger_repository_test.dart` |
| Edición recalcula saldos (punto 44) | `test/data/ledger_repository_test.dart` |
| Eliminación + deshacer | `test/data/ledger_repository_test.dart` |
| Atomicidad (nada a medias) | `test/data/ledger_repository_test.dart` |
| SQL = `BalanceCalculator` (200 operaciones aleatorias) | `test/data/ledger_repository_test.dart` |
| Pago de tarjeta, cuotas, devoluciones, ajustes | Fases 3 y 7 |
