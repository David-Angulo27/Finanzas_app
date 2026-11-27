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

## Presupuestos (Fase 4)

- **Mensuales, por categoría de gasto y moneda** (uno por combinación). No se mezclan monedas.
- **Lo gastado se deriva** de los movimientos del mes calendario: gastos y cargos de tarjeta de esa categoría
  y moneda. Transferencias y pagos de tarjeta no son gasto.
- **Compra a cuotas**: cuenta completa en el mes de la compra (ese día se hizo el gasto; las cuotas son la
  forma de pagar la deuda).
- **Niveles**: "aviso" desde el umbral (80 % por defecto, incluido); "excedido" solo al pasarse del límite.
- **Gasto diario sugerido** = restante ÷ días que quedan del mes (hoy incluido), redondeado hacia abajo a
  unidades visibles. Cero si ya no queda nada.
- Un presupuesto es configuración, no historial: se puede eliminar sin perder movimientos.

## Recurrentes (Fase 4)

- Regla de gasto, ingreso o transferencia que se repite (semanal a anual).
- **Por defecto cada ocurrencia queda pendiente** hasta que el usuario la confirma con el importe y la fecha
  reales, o la omite. Omitir avanza la regla sin registrar dinero.
- **Automáticas**: se registran solas al abrir la app, como la cuota de manejo (D22). Idempotente; un
  automático inválido no bloquea a los demás.
- **Nunca se duplica**: registrar la ocurrencia y avanzar `next_date` van en una sola transacción;
  confirmar dos veces la misma ocurrencia falla.
- **Calendario**: las mensuales conservan el día de inicio (31 → 30 en abril → 31 en mayo, sin arrastrar).
  Se respeta la fecha final. Como máximo se calculan 400 ocurrencias de una vez.
- **Pausar / reactivar / cambiar frecuencia**: al reactivar o cambiar la frecuencia, la próxima ocurrencia es
  la primera desde hoy; no se crean pendientes del pasado.
- **Borrar una regla conserva sus movimientos** (quedan sin regla vinculada).

## Notificaciones (Fase 4)

Son complementarias: un fallo nunca afecta el registro de datos.

- **Recordatorios programados** (a las 9:00, hasta 35 días adelante): próximas ocurrencias de recurrentes no
  automáticos, un solo aviso para todos los vencidos sin confirmar, y pago de tarjeta 3 días antes y el día
  del pago, solo si hay pago sugerido. Nunca en el pasado.
- **Avisos de presupuesto**: inmediatos, una vez por presupuesto, mes y nivel (`notification_log`). Si ya se
  excedió, solo se avisa eso.
- Se reprograman al abrir la app y tras cambios en movimientos, reglas, presupuestos o tarjetas (agrupando
  cambios seguidos en 2 s). El permiso se pide solo cuando hay algo que avisar. Se pueden desactivar en
  Ajustes.

## Saldos por grupo (Fase 5)

El dinero disponible se muestra desglosado y su total es exactamente la suma:

- **Bancos**: cuentas bancarias, de ahorros y corrientes.
- **Billeteras**: billeteras digitales (Nequi, Daviplata…), en su propia línea.
- **Efectivo**.

Las tarjetas de crédito y las deudas no entran en ningún grupo del disponible. Cada moneda por separado.

## Tarjetas débito (Fase 5)

- Una tarjeta débito es un **medio de pago de una cuenta** (bancaria o billetera), no una cuenta: no tiene
  saldo propio. Pagar con ella descuenta del saldo derivado de su cuenta, exactamente igual que sin ella.
- Solo se guardan un nombre y, opcionalmente, los **últimos 4 dígitos** (la base de datos rechaza más).
- Se puede usar en gastos, transferencias (p. ej. retiro en cajero) y pagos de tarjeta de crédito, y debe
  pertenecer a la cuenta de la que sale el dinero. No aplica a ingresos ni cargos de tarjeta.
- Usada → no se borra ni cambia de cuenta; se archiva. Archivada → no sirve para pagos nuevos, pero los
  pagos que ya la usaban se pueden editar. Una cuenta con tarjetas no se borra ni pasa a ser efectivo.
- Cada movimiento muestra **"Pagado con …"** (la tarjeta, o la cuenta si no se usó tarjeta), **"Recibido
  en …"** en ingresos, y **"origen → destino"** en transferencias y pagos.

## Historial, búsqueda y edición (Fase 5)

- **Búsqueda** sin distinguir tildes ni mayúsculas en descripción, categoría, cuentas, tarjeta débito, tipo
  e importe ("45.000" o "45000"). Con varias palabras deben estar todas.
- **Filtros** combinables con la búsqueda: fecha (rango incluido), tipo, categoría, cuenta o tarjeta de
  crédito (como origen o destino), tarjeta débito, moneda e importe. El rango de importe solo coincide con
  movimientos en su moneda: no se comparan monedas.
- **Totales del resultado** por moneda: transferencias y pagos de tarjeta no son ingreso ni gasto.
- **Edición rápida** (mantener presionado): cambiar importe, categoría o fecha en un paso, con "Deshacer".
  Conserva cuentas, tarjeta y cuotas, y pasa por las mismas reglas que la edición completa (p. ej. una
  compra con cuotas pagadas no cambia de importe).
- **Eliminar** siempre pide confirmación y explica qué se recalcula (cuentas, deuda, cuotas). Si el
  movimiento lo generó un recurrente, se advierte que esa fecha no volverá a quedar pendiente.

## Vista de tabla, importación y exportación (Fase 6)

- **Tabla**: Fecha, Tipo, Categoría, Descripción, Cuenta, Tarjeta, Importe. Una compra con tarjeta de
  crédito no tiene cuenta (—) y su tarjeta es la de crédito; un pago con débito muestra el banco y la débito.
- **Orden** por cualquier columna (tocar el encabezado). Los importes de monedas distintas no se comparan:
  se agrupan por moneda.
- **Edición directa**: tocar una celda cambia fecha, importe, descripción, categoría, cuenta o tarjeta, con
  "Deshacer". El tipo solo cambia entre gasto e ingreso (eligiendo una categoría del tipo nuevo) y sin
  cuotas; lo demás abre la edición completa. Siempre pasa por `LedgerRules`: los saldos se recalculan.
- **Importar** (CSV o Excel .xlsx): se elige la cuenta, qué columna es cada dato y cómo leer signos y
  fechas. Nada se guarda hasta confirmar la vista previa.
  - Fechas: 26/11/2026, 26-11-26, 2026-11-26 o número de serie de Excel. Una fecha imposible (31/02) es
    error, nunca se "corrige".
  - Importes: `$25.000`, `-25.000`, `(25.000)`, `25.000-`, `25.000,50`, `25,000.50`. Tres cifras tras el
    único separador = miles. Más decimales de los que admite la moneda = error (no se redondea).
  - Signo → tipo: negativo = gasto (o "todos son gastos/ingresos"), o columna Tipo. Débito y crédito en
    columnas separadas también.
  - Categoría desconocida → la elegida por defecto ("Otros gastos"/"Otros ingresos"), con aviso. Cuenta
    desconocida o archivada → error. Pagos y cargos de tarjeta no se importan (necesitan cuotas).
  - **Duplicado** = misma fecha, cuenta, importe con signo y descripción (sin tildes ni mayúsculas) que un
    movimiento existente. No se importa salvo que el usuario lo pida.
  - Las filas con error **nunca** se importan. Lo demás entra **todo junto o nada** (una transacción) y se
    puede deshacer como lote.
- **Exportar** lo que se ve en la tabla (todo, o filtrado por período, cuenta, tarjeta, categoría o
  búsqueda) a Excel o CSV (`;` y coma decimal para Excel en español). Importes exactos desde enteros,
  fechas reales en Excel. El archivo se vuelve a importar sin perder datos.
- La exportación es para el usuario; la **copia de seguridad** (Ajustes) es la que guarda todo.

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
| Presupuestos, recurrentes (calendario, pendientes) y recordatorios | `test/domain/budget_recurring_rules_test.dart` |
| Recurrentes sin duplicados, automáticos, borrar conserva movimientos; registro de avisos | `test/data/planning_repository_test.dart` |
| Confirmar recurrente desde Inicio; aviso de presupuesto una sola vez | `test/app/planning_flow_test.dart` |
| Migración v3 → v4 conserva datos y activa notificaciones | `test/drift/app_database/migration_test.dart` |
| Saldos por grupo, tarjetas débito, búsqueda, filtros, totales, edición rápida | `test/domain/history_debit_rules_test.dart` |
| Tarjetas débito: vínculo a la cuenta, archivar, borrar, cuentas con tarjetas | `test/data/debit_card_repository_test.dart` |
| Inicio por grupos, historial, edición rápida con Deshacer, débito recordada | `test/app/history_flow_test.dart` |
| Migración v4 → v5 conserva datos; CHECK de 4 dígitos | `test/drift/app_database/migration_test.dart` |
| Tabla (orden, celdas), edición directa, valores importados, columnas, vista previa, duplicados | `test/domain/table_import_rules_test.dart` |
| CSV y Excel de ida y vuelta, importación atómica, deshacer, exportar → importar | `test/data/import_export_test.dart` |
| Tabla: ordenar, editar celdas, exportar lo filtrado, importar con errores y duplicados | `test/app/data_grid_flow_test.dart` |
| Migración v5 → v6 conserva datos | `test/drift/app_database/migration_test.dart` |
| Devoluciones, ajustes | Fase 7 |
