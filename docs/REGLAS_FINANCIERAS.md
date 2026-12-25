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

### Saldo insuficiente (`LedgerRules.checkFunds`, D70)

**Ninguna cuenta de dinero disponible queda en negativo por un cambio.** Vale al registrar, editar, eliminar, deshacer,
importar y al bajar el saldo inicial: si al final de la transacción el saldo es menor que cero, no se guarda nada y se
dice cuánto hay y en cuánto quedaría (con tarjeta débito, se nombra la tarjeta).

- Se mira el **saldo final**, no la fecha de cada movimiento: importar un gasto antes que su ingreso es válido.
- Una cuenta que **ya estaba en negativo** admite cambios que la acerquen a cero, no que la alejen.
- Un **recurrente automático** sin saldo queda pendiente, sin frenar a los demás, y se reintenta al abrir la app.
- Tarjetas de crédito, préstamos y deudas con personas no entran: su saldo negativo es lo que se debe.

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
- El interés se registra como gasto financiero cuando se factura; la compra nunca se cuenta dos veces. Cuánto
  es se estima con la tasa de cada compra ([Intereses de las cuotas](#intereses-de-las-cuotas-installmentterms-d67)).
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
- Transferencia: entre dos cuentas **distintas** de dinero disponible. Si son de monedas distintas, con su tasa.
- La moneda del importe debe ser la de la cuenta (nunca se convierte en silencio).
- Si lleva tasa de cambio, importe original × tasa debe dar el importe (± una unidad visible).
- Cuentas archivadas y categorías desactivadas no se usan en movimientos nuevos (al editar se conserva la original).
- La categoría debe ser del tipo correcto (ingreso/gasto).

## Monedas y tasa de cambio (`ExchangeRate`, `Conversion`, D67)

- **El saldo se mueve siempre en la moneda de la cuenta.** El movimiento guarda además una copia de lo que se
  pagó en la otra: importe original, moneda y tasa.
- El importe se puede escribir en pesos (lo normal), dólares o euros. Si no es la moneda de la cuenta, hace
  falta la **tasa, que escribe el usuario**. La app no la busca: funciona sin internet.
- La tasa es un entero en **millonésimas** y siempre dice cuánto vale 1 unidad de la moneda más fuerte
  (EUR > USD > COP): "1 USD = $4.100", sin importar el sentido de la conversión.
- El total convertido se redondea a la unidad visible (pesos enteros). Si el banco cobró otro total, se corrige
  el total y **la tasa sale de él**.
- **Entre dos cuentas** (transferencia, pago de tarjeta, préstamo o pago de una deuda) cada una se mueve en su
  moneda. El importe del movimiento es el de la cuenta de donde sale (o la propia, en una deuda) y el original,
  el de la otra. No es ingreso ni gasto, aunque las cifras sean distintas.
- **Una deuda va en su moneda:** si Ana debe US$100 y paga $210.000 a 4.200, quedan US$50. Nunca se comparan los
  pesos con los dólares.
- Corregir solo el importe de un gasto corrige su tasa. Entre dos cuentas eso no se puede: se usa "Editar todo".
- Un **recurrente** puede estar en otra moneda; cada cobro se confirma con la tasa de ese día. Si el cobro
  detectado llega en pesos, la tasa sale de ahí.
- Devoluciones y ajustes van siempre en la moneda de la cuenta.

### Tasas guardadas
- Cada tasa de cambio o de interés que se usa queda guardada, sin repetirse, la más reciente primero. Se eligen al
  registrar o se agregan y borran en Ajustes › Tasas guardadas.
- **Borrar una no cambia ningún movimiento.** Al editar un movimiento, su tasa solo se vuelve a guardar si cambió.

## Categorías propias (`CategoryRules`, D51)

- El usuario crea, renombra y cambia el ícono de cualquier categoría, también de las predeterminadas (que
  siguen existiendo). Con movimientos no se puede cambiar el tipo ni eliminar: se desactiva.
- Se puede crear desde el registro de un movimiento ("+ Nueva"): sale del tipo del movimiento y queda elegida.
- El ícono es **un solo emoji** (de la lista o escrito con el teclado). Cuentan como uno los compuestos
  (👨‍👩‍👧), con tono de piel (👍🏽) y las banderas (🇨🇴); se rechazan letras, números y varios emojis.
- **"Cuota de manejo" está protegida**: los cobros automáticos la buscan por nombre y como gasto, así que solo
  se le puede cambiar el ícono. Si se renombrara, el siguiente cobro crearía otra y quedarían dos.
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
- **Pago de tarjeta** ≠ gasto: cuenta −X, deuda −X, suma cero. Solo desde dinero disponible; si la cuenta está
  en otra moneda, con su tasa (D67). Marca las cuotas que cubre; eliminarlo las devuelve a pendientes.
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

### Intereses de las cuotas (`InstallmentTerms`, D67)

- Cada compra a cuotas es a **tasa cero** (por defecto) o a una **tasa propia desde cierto mes**: las cuotas
  anteriores quedan a tasa cero. Lleva una **nota** opcional (200 letras) para explicar cómo funciona. Sirve para
  tarjetas en cualquier moneda y para los planes anteriores a la app.
- La tasa es mensual o **efectiva anual**, en partes por millón (1,85 % = 18.500). La anual se pasa a mensual con
  `(1 + EA)^(1/12) − 1`; no se divide entre 12.
- El interés de una cuota = lo que falta por pagar de capital al llegar a ella × la tasa mensual, redondeado a la
  unidad visible. Es un **estimado**: no incluye días exactos, seguros ni cuotas pagadas por adelantado.
- **No es parte de la deuda** hasta que se registra. Al pagar la tarjeta, la app propone los intereses de las
  cuotas elegidas (se pueden corregir o apagar) y los registra como **cargo de tarjeta**, en la misma operación del
  pago. Una cuota con sus intereses registrados no los vuelve a proponer; si se borra el cargo, sí.
- Las condiciones se pueden cambiar cuando sea, aunque haya cuotas pagadas: no tocan el capital.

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
- **Quincenal** (D101): el 15 y el último día de cada mes (28 o 29 en febrero). Si se elige otro día de inicio, la
  primera fecha es el siguiente 15 o fin de mes. Cuenta 24 veces al año; "Cada 2 semanas" sigue siendo cada 14 días.
- **Cada fecha decidida queda en `recurring_occurrences`** (D101): registrada (con su movimiento) u omitida. Lo que
  impide registrar dos veces sigue siendo `next_date`; el registro es el historial.
- **Por defecto cada ocurrencia queda pendiente** hasta que el usuario la confirma con el importe y la fecha
  reales, o la omite. Omitir avanza la regla sin registrar dinero.
- **Automáticas**: se registran solas al abrir la app, como la cuota de manejo (D22), y al guardarlas si vencen hoy. Quedan
  con la fecha que tocaba, aunque la app se abra después. Idempotente; un automático inválido no bloquea a los demás.
- **Al crear una automática o volver automática una regla, las fechas anteriores a hoy no se registran** (D85): el editor lo
  dice y muestra la próxima fecha.
- **Nunca se duplica**: registrar la ocurrencia y avanzar `next_date` van en una sola transacción;
  confirmar dos veces la misma ocurrencia falla.
- **Calendario**: las mensuales conservan el día de inicio (31 → 30 en abril → 31 en mayo, sin arrastrar).
  Se respeta la fecha final. Como máximo se calculan 400 ocurrencias de una vez.
- **Pausar / reactivar / cambiar frecuencia o inicio**: la próxima ocurrencia es la primera desde hoy en el calendario
  nuevo, aunque la de antes fuera más lejana (D85); no se crean pendientes del pasado, lo que ya estaba por confirmar sigue
  ahí y lo ya registrado no se repite. Una regla en pausa o terminada se ve atenuada en
  la lista, pero se abre igual: desde el editor se reactiva ("Reactivar"), se edita o se elimina (D61).
- **Una próxima fecha más lejana de lo posible se corrige al abrir la app** (D85, `RecurrenceRules.repairedNext`).
- **Borrar una regla conserva sus movimientos** (quedan sin regla vinculada).
- **Un cobro detectado que es un recurrente se registra una sola vez** (D66): al decir "Sí, es el mismo" se crea el
  pago del recurrente y no otro gasto. Si ya estaba confirmado, falla en lugar de duplicar. Ver
  [CAPTURA.md](CAPTURA.md).
- **Esencial o flexible** (D61): cada gasto recurrente es *esencial* (hay que pagarlo sí o sí) o *flexible*
  (se puede reducir o quitar). Se elige al crear y se cambia al editar; las reglas anteriores quedaron como
  esenciales. Ingresos y transferencias no se clasifican.
- **Totales de Recurrentes** (D61, `RecurringTotalsRules`): *esenciales*, *flexibles* y *total* = esenciales
  + flexibles, como **equivalente mensual**:
  - solo gastos **activos** (ni en pausa ni terminados); ingresos y transferencias no cuentan;
  - las **cuotas de manejo** de las tarjetas no archivadas cuentan siempre como esenciales. No son reglas:
    se derivan de la tarjeta (que sigue generando el cargo), así que cada una cuenta **una sola vez**;
  - semanal = 52 al año, cada 2 semanas = 26, las demás 12 / meses; se suma el costo anual exacto en
    unidades mínimas y se divide entre 12 **una vez por grupo** (redondeo al centavo más cercano), así el
    total es exactamente la suma de las dos cifras que se muestran;
  - una línea de totales **por moneda**; nunca se suman monedas distintas.
- **Aporte fijo a ahorros** (D101): una transferencia entre cuentas propias con nombre, cantidad, frecuencia (semanal,
  quincenal o mensual), primera fecha, cuenta de origen y de destino. Sin meta ni monto final.
  - **Nunca automático**: cada fecha espera en "Por confirmar"; mientras tanto ningún saldo cambia. Se confirma (con
    otra cantidad o fecha si hace falta) o se omite, una sola vez.
  - Confirmado: el origen baja, el destino sube y el patrimonio no cambia. No es gasto ni ingreso, así que no entra en
    presupuestos ni en los totales de Recurrentes. En Informes suma en "Destinado al ahorro" (solo lo confirmado).
  - Se pausa y se reanuda como cualquier regla. **Terminar** (en lugar de eliminar) deja de generar fechas, descarta
    lo que faltaba confirmar y conserva lo ahorrado y el historial; uno sin nada decidido se elimina. Un aporte con
    historial no se elimina.
- **Compras a cuotas en Recurrentes** (D68): salen solas, la que vence primero arriba, hasta terminar de pagarse.
  - Cada una se marca **esencial o flexible** (esencial por defecto) y suma en ese total **su próxima cuota**: capital
    más el interés estimado que falte por registrar.
  - Los totales son lo que hay que **tener listo**, no lo gastado: la compra ya contó completa como gasto el día que se
    hizo. Por eso no entran en informes ni presupuestos.
  - No cuentan las de una tarjeta que ya no debe nada, aunque sus cuotas no se hayan marcado como pagadas.

## Notificaciones (Fase 4)

Son complementarias: un fallo nunca afecta el registro de datos.

- **Recordatorios programados** (a las 9:00, hasta 35 días adelante): próximas ocurrencias de recurrentes no
  automáticos, un solo aviso para todos los vencidos sin confirmar, y pago de tarjeta 3 días antes y el día
  del pago, solo si hay pago sugerido. Nunca en el pasado.
- **Avisos de presupuesto**: inmediatos, una vez por presupuesto, mes y nivel (`notification_log`). Si ya se
  excedió, solo se avisa eso.
- Se reprograman al abrir la app y tras cambios en movimientos, reglas, presupuestos o tarjetas (agrupando
  cambios seguidos en 2 s). El permiso se ofrece una vez, al crear algo que se puede recordar (D72). En Ajustes → Notificaciones
  se apagan todos o cada clase por separado (D66).
- **Copia de seguridad** (D66): cada semana, el día y la hora elegidos, si hay algo que valga la pena guardar
  (10 movimientos o una copia anterior).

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
  fechas reales en Excel. El archivo se vuelve a importar sin perder datos, salvo lo pagado en otra divisa y su
  tasa, que van en las dos últimas columnas solo para consulta.
- La exportación es para el usuario; la **copia de seguridad** (Ajustes) es la que guarda todo.

## Funciones avanzadas (Fase 7)

### Devoluciones (§21)
- Una devolución apunta a su gasto original (`refund_of_id`); solo se devuelven **gastos y cargos de
  tarjeta** no eliminados. Partida: +importe en la cuenta o tarjeta de destino (disponible o tarjeta de
  crédito, en la moneda del original).
- Total o parcial, varias veces, pero **nunca más que lo que falta por devolver**; no antes de la fecha del
  gasto.
- **Reduce el gasto** de la categoría original (presupuesto y totales); no es un ingreso.
- El gasto no se puede eliminar mientras tenga devoluciones activas, ni bajar su importe por debajo de lo
  devuelto. Una devolución no cambia de gasto ni de tipo.

### Conciliación y ajustes (§26)
- Se compara el saldo de la app **a una fecha** (partidas hasta ese día) con el saldo real. En una tarjeta
  se escribe la deuda del extracto (positiva) y se convierte al signo interno.
- Si cuadra, se guarda la conciliación sin ajuste. Si no, la diferencia se registra como **ajuste**
  (+ o −) con **motivo obligatorio**; nunca se edita el saldo. El ajuste no es ingreso ni gasto.
- Si el ajuste se elimina después, la conciliación queda marcada como descuadrada.

### Deudas con personas (§22)
- Cada deuda es una cuenta interna: "me debe" (`personReceivable`, en "Te deben") o "le debo"
  (`personPayable`, en Deuda). Su saldo se **deriva** como el de cualquier cuenta.
- Prestar / recibir prestado (`loan`): mueve dinero entre una cuenta disponible y la deuda. Le presto
  $100.000 → banco −100.000, "me debe" +100.000. No es gasto ni ingreso.
- Deuda que ya existía al empezar: es el saldo inicial de la deuda; no mueve dinero.
- Pagos parciales (`debtPayment`): nunca más que lo pendiente. Una deuda **nunca cambia de sentido**: "me
  debe" no queda negativa ni "le debo" positiva (se revisa al registrar, editar, eliminar y deshacer).
- Saldada = pendiente cero; vencida = pendiente y pasó su vencimiento. Totales por persona y moneda (neto).
- Las cuentas internas de deudas no aparecen en listas de cuentas, filtros ni importación.

### Avances de tarjeta (`CashAdvanceDraft`, D100)
- **Recibir el avance** (`cashAdvance`): la deuda de la tarjeta sube y la cuenta de destino (cualquier cuenta de dinero
  disponible) recibe lo mismo. Suma cero: **no es ingreso ni gasto** y el patrimonio no cambia. Avance de $500.000 a
  Bancolombia → tarjeta −500.000 (cupo −500.000), Bancolombia +500.000.
- **Otra moneda**: el importe va en la moneda de la tarjeta y lo que llega, con su tasa explícita; sin tasa no se registra.
- **Comisión**: siempre gasto en "Intereses y comisiones", en su propio movimiento ligado (`fee_of_id`), una sola vez:
  - *la cobra la tarjeta*: cargo de la tarjeta (`cardFee`); la deuda queda en avance + comisión ($515.000);
  - *la descuentan del dinero*: gasto desde la cuenta de destino; la cuenta recibe avance − comisión ($485.000) y la deuda
    es el avance. No se permite con otra moneda ni por todo el avance.
- **Cuotas**: siempre crea su plan, también a 1 cuota, con el mismo reparto (capital fijo, el residuo en la última) e
  interés (sobre lo que falta, desde la cuota elegida) de las compras a cuotas. Vencen el día de pago de la tarjeta.
- Un pago de la tarjeta marca solo las cuotas elegidas; los intereses se registran al pagar, con lo que diga el extracto.
- Con cuotas pagadas no cambian el importe, la fecha ni las cuotas; sí la tasa, la nota y la descripción.
- Eliminar el avance elimina su plan y su comisión; deshacer los devuelve (no una comisión eliminada antes por su cuenta).

### Préstamos del banco (`LoanRules`, D68)
- Un préstamo es una cuenta de deuda (`bankLoan`). Lo que se debe es **solo capital** y se deriva, como en una tarjeta.
- **Recibir el dinero** (`bankLoan`): entra a una cuenta y sube la deuda por lo mismo. No es ingreso. Si ya se venía
  pagando, o el dinero no llegó a una cuenta de la app, lo que se debe es el saldo inicial.
- **Pagar una cuota** (`bankLoanPayment`): de la cuenta sale todo; la deuda baja por el capital. **Solo los intereses y
  el seguro son gasto** (en "Intereses y comisiones"): el capital es dinero que ya era prestado. Cuota de $400.000 con
  $150.000 de intereses y $10.000 de seguro → banco −400.000, préstamo +240.000, gasto $160.000.
- **Cuota fija** = P · i / (1 − (1 + i)^−n), en enteros y al peso, más el seguro. La tasa E.A. se pasa a mensual (no se
  divide entre 12). Se puede cambiar por la del banco, siempre que alcance para los intereses y el seguro del mes.
- **Plan de pagos**: no se guarda. Interés = lo que se debe × tasa del mes; capital = cuota − seguro − interés; la última
  cuota paga lo que falte. Cuotas pagadas = las de antes de la app + las registradas sin eliminar. Vencen el mismo día de
  cada mes (o el último, si no existe).
- La app propone el reparto y el usuario lo corrige con su extracto. Nunca se paga más capital del que se debe.
- El dinero recibido no se elimina suelto: se elimina el préstamo, si no tiene pagos. Con pagos, se archiva.
- **Abono a capital** (`LoanPaymentKind.extra`): todo baja la deuda; no lleva intereses, no es gasto y no cuenta como
  cuota pagada. Dos opciones:
  - *terminar antes*: misma cuota, menos meses; desde ahí el total de cuotas es el que resulte del cálculo;
  - *pagar menos al mes*: los meses que faltaban y una cuota recalculada, nunca mayor que la de antes ni con más cuotas.
  - Lo que se ahorra = intereses y seguros que faltaban − los que faltarán. Si se elimina el abono, vuelve la cuota
    anterior.
- **En Recurrentes** suma la próxima cuota completa, como esencial o flexible, en "Compromisos al mes" (es lo que hay que
  tener listo, no el gasto). **Por confirmar** desde el día en que vence. No cuentan los archivados ni los pagados.
- Avisos: 3 días antes y el mismo día; la vencida, una vez más. Se apagan con "Recurrentes por confirmar".
- Se concilia como una tarjeta: se escribe la deuda del extracto y la diferencia queda como ajuste.

### Gastos compartidos (§23)
- Un gasto (`sharedExpense`) con un total, una categoría y partes por persona (incluida la mía, que puede
  ser cero si pagué por otros). Las partes suman **exactamente** el total; cada persona una sola vez y con
  parte mayor que cero.
- **Pagué yo**: mi cuenta −total; cada persona +su parte en su deuda "me debe". **Pagó otra persona**: solo
  mi parte, en la deuda "le debo" con quien pagó. En ambos casos **mi gasto real es mi parte**: es lo único
  que cuenta en presupuestos y totales.
- Reparto en partes iguales en unidades visibles de la moneda (pesos enteros); lo que sobra lo pone quien
  pagó: $200.000 / 3 = 66.667 + 66.667 + 66.666.
- El estado de cada parte (pendiente/pagada) es el de su deuda: los pagos se registran como pago de deuda.
  Si alguien ya pagó su parte, el gasto no se puede eliminar sin quitar antes ese pago.
- Editar total, partes o personas conserva las mismas deudas; quitar a alguien deja su deuda en cero (deja
  de mostrarse). No cambia de tipo; la edición rápida no cambia el total.

### Comprobantes (§24)
Decisión D84; reglas en `AttachmentRules` y `AttachmentStorage` (`lib/domain/attachments/`).
- **Qué:** fotos, PDF, Word, Excel, TXT, XML y ZIP. Un ZIP se guarda y se abre con otra app; Hoymoni nunca lo descomprime.
- **Cuánto:** 10 por movimiento, de hasta 10 MB cada uno. El peso se revisa antes de leer el archivo.
- **Fotos:** JPEG calidad 80 y 1600 px de lado mayor, sin bajar de 1080 px de ancho si es alargada (una factura larga), con la
  orientación corregida y sin ubicación. La original no se conserva.
- **En todos los tipos de movimiento**, al crear y al editar. Al crear, el movimiento y sus archivos se guardan juntos: todo o
  nada. Si se cancela, se descartan.
- **Repetidos:** el mismo archivo no se guarda dos veces en un movimiento; en movimientos distintos sí, sin preguntar.
- Adjuntar o quitar no cambia ningún saldo. Se conservan al eliminar y deshacer el movimiento.
- **Limpieza diaria:** un archivo que no es de ningún movimiento se borra a las 24 horas.

### Compras a cuotas anteriores a la app (D24)
- "Iba en la cuota 4 de 12 y faltan $800.000": se crea solo el **calendario** de las cuotas que faltan (5 a
  12), sin compra ni partidas: esa deuda ya está en la deuda inicial de la tarjeta.
- Todos los planes anteriores de una tarjeta juntos no pueden superar su deuda inicial.
- Sus cuotas se pagan igual que las demás (marcándolas en un pago de tarjeta) y cuentan en el pago
  sugerido. Se pueden quitar sin tocar saldos.

## Informes (Fase 8)

Todo se calcula en `ReportRules` (`lib/domain/reports/`) a partir de los movimientos, con las mismas reglas
que el resto de la app. Cada informe es de **una moneda** (se elige si hay varias); nunca se suman monedas.

- **Qué es ingreso y qué es gasto**: ingreso = operaciones de ingreso. Gasto = gastos y cargos de tarjeta,
  menos devoluciones (D38), más solo **mi parte** de los gastos compartidos (D40) y los intereses y el seguro
  de las cuotas de préstamos (D68). Transferencias, pagos de tarjeta, préstamos, pagos de deuda y ajustes no son ninguno de los dos. Mismo criterio que presupuestos y
  totales del historial.
- **Períodos**: este mes, 3, 6 o 12 meses, o el año actual; siempre meses completos que terminan en el mes
  actual. Los meses sin movimientos salen en cero.
- **Por categoría**: gastos o ingresos, de mayor a menor, con porcentaje del total. Una categoría devuelta por
  completo no aparece. Una compra a cuotas cuenta completa en el mes de la compra (D26).
- **Dona del inicio** (D50): gastos del mes actual por categoría, las 3 mayores y el resto sumado en "Otros"
  (si sobra una sola categoría, se muestra tal cual). El porcentaje de "Otros" sale de su monto, no de sumar
  porcentajes ya redondeados (`ReportRules.topWithOthers`).
- **Por medio de pago**: cuentas (efectivo, bancos, billeteras; una compra con débito cuenta en su banco; lo
  que pagó otra persona en un gasto compartido va en "Pagado por otras personas") y tarjetas (de crédito por
  tarjeta, con sus devoluciones y cargos; y cada tarjeta débito).
- **Comparación de meses**: el último mes del período frente al anterior: ingresos, gastos y las categorías
  que más cambiaron (importe y porcentaje; sin porcentaje si el mes anterior fue cero).
- **Evolución del saldo y de la deuda**: al cierre de cada mes (el actual, hasta hoy) = saldo inicial de las
  cuentas que ya existían + partidas hasta ese día; es la misma derivación de siempre, no un saldo guardado.
  Saldo = efectivo, bancos y billeteras. Deuda = tarjetas de crédito + préstamos + lo que debo a personas, en
  positivo.
  Los meses en que no existía ninguna cuenta del grupo no se muestran (no es lo mismo que cero). Mínimo 6
  meses aunque el período sea más corto.
- **Presupuestos**: estado del último mes del período (`BudgetRules`).
- **Cuotas pendientes**: capital por mes de vencimiento en los próximos 12 meses; las vencidas sin pagar se
  suman al mes actual. Incluye los planes anteriores a la app (D41).

### Cuatro por mil (D106)
- Opcional y manual, apagado por defecto. Solo gastos, ingresos y transferencias en COP, sin otra moneda.
- Se calcula al 0,4 % redondeado al peso y se puede corregir. Se guarda aparte del valor original y ya va en las
  partidas: gasto y transferencia descuentan valor + impuesto (el destino recibe el valor); un ingreso suma valor −
  impuesto; con tarjeta de crédito, la deuda sube por el total.
- En los informes es gasto una sola vez, en su propia porción "4×1.000"; no cuenta en el presupuesto de la categoría.

## Calendario, Google Sheets y compartir (D86 a D88)

- **Calendario (`CalendarEventDraft`, D86):** solo recurrentes de gasto activos. El evento lleva "Pago:" y el nombre, la
  fecha del próximo cobro y la misma repetición de la regla; el 31 cae el último día en los meses cortos, como en la app. El
  monto va solo si se pide, en la moneda de la regla. Nunca la cuenta, la tarjeta ni el banco.
- **Resumen de Google Sheets (`SheetsExport`, D87):** ingresos y gastos por mes y por categoría, sumados con enteros (`Money`)
  y cada moneda por separado. Un gasto compartido cuenta por lo que salió de la cuenta y las devoluciones lo restan.
  Transferencias, pagos de tarjeta, préstamos, cuotas de préstamo y ajustes no son ingreso ni gasto.
- **Compartir (`ShareSummary`, D88):** lo que sale tiene solo los campos permitidos. Una compra a cuotas o un préstamo dice
  cuántas cuotas van y cuántas faltan. Con intereses, "Intereses que faltan: unos $X (estimado)" y "Capital que falta"; la
  tasa nunca sale.

## Cuentas, deudas, facturas y logros (D90 a D111)

- **Entró y salió del mes (`AccountFlowRules`, D90):** suman las partidas de la cuenta, así que saldo al empezar + entró −
  salió = saldo al terminar. "De eso, ingresos y gastos" usa las reglas de Informes. No se convierte otra moneda.
- **Tasas de referencia (D93):** se leen como texto y se guardan como enteros, sin `double`. Solo proponen el valor del
  campo; el movimiento guarda la tasa usada (D67). El orden de las monedas de una pareja es fijo.
- **Préstamos en Inicio (D99):** un total por moneda (`LoanRules.pendingByCurrency`); monedas distintas nunca se suman.
  Solo muestra: no crea otra cuenta ni otro saldo.
- **Aporte a ahorros (D101):** es una transferencia que nunca se registra sola; lo pendiente sale de `next_date`, que impide
  registrar dos veces. El historial guarda cada fecha confirmada u omitida.
- **Facturas y recibos (D102, D103):** lo leído solo llena el registro, la persona guarda. Un CUFE ya registrado en un gasto
  vigente se avisa antes. Sin "total" el recibo no adivina el valor. Un retiro en cajero es una transferencia a efectivo.
- **Bolsillo de la tarjeta débito (`CardPocketRules`, D104):** no es un movimiento; disponible + bolsillos = saldo,
  siempre. Un pago con la tarjeta sale de su bolsillo y, si no alcanza, de lo disponible.
- **Desglose de la deuda (`DebtOverviewRules`, `DebtHistoryRules`, D105):** suma lo mismo que el total de Inicio, con las
  mismas reglas de `BalanceCalculator`. Los pagos de la historia suman lo pagado.
- **Logros (`AchievementRules`, D109, D111):** se calculan con los datos; solo se guarda cuáles, cuántas veces y cuándo.
  Nunca bajan. Ninguno premia gastar ni usar crédito, y ninguno muestra importes.

## Copias de seguridad y seguridad (Fase 9)

Reglas en `BackupRules` y `PinRules` (`lib/domain/backup/`, `lib/domain/security/`); decisiones D45 y D46.

- **Una copia incluye todo**: base de datos completa (cuentas, movimientos con sus partidas, tarjetas,
  cuotas, presupuestos, recurrentes, personas, lotes de importación…) y los comprobantes. Las relaciones se
  conservan porque se copia la base de datos entera, no tablas sueltas.
- **Bloquean la restauración**: archivo que no es una copia, manifiesto ilegible o de otro formato, versión
  de formato o de esquema más nueva que la app, base de datos ausente, de otro tamaño, con otro SHA-256, con
  `integrity_check` distinto de `ok` o con claves foráneas rotas, ruta insegura en el zip, contraseña
  incorrecta o archivo cifrado alterado.
- **Comprobantes de la copia** (D84): se pueden dejar por fuera. Al restaurar, los que ya están en el teléfono y son de un
  movimiento de la copia se conservan. Los de una copia de Drive se bajan después de los datos.
- **Solo avisan**: comprobantes ausentes o dañados (se descartan) y comprobantes registrados sin archivo. Si el archivo ya
  no está en el teléfono, se avisa también al crear la copia.
- **Antes de la contraseña** se rechaza un archivo que no es una copia, cortado o incompatible (más de
  5 000 000 iteraciones en la cabecera). Un contenido alterado se detecta al descifrar (AES-GCM).
- **Confirmación** (D56): diálogo "Vas a restaurar una copia de seguridad" con "Restaurar copia" /
  "Cancelar". Antes de reemplazar se crea una copia automática; se conservan las 3 más recientes. Cancelar o
  cualquier error deja los datos actuales intactos.
- **Copias automáticas en Drive** (D77, D84): los datos en cada copia y cada comprobante aparte, cifrado y subido una sola vez.
  Sin movimientos no se sube nada; una copia vieja se borra solo cuando la nueva quedó completa. Un comprobante sale de Drive
  cuando no lo usa ninguna de las 5 copias y lleva más de 2 días.
- **Un movimiento eliminado** deja de contar enseguida y se borra del todo a los 30 días (D76). Borrarlo no cambia ningún
  saldo. Una devolución se borra antes que su gasto.
- **Contraseña de la copia** (D56): obligatoria, mínimo 8 caracteres, escrita dos veces; clave con
  PBKDF2-HMAC-SHA256 de 600 000 iteraciones (cada copia guarda las suyas). Nunca se guarda, se envía ni se
  escribe en registros.
- **Cuenta** (D56): iniciar o cerrar sesión no sube ni borra datos financieros.
- **PIN**: 4 a 6 dígitos, no todos iguales ni consecutivos (1234, 9876). Esperas tras 5 fallos: 30 s,
  1 min, 5 min, 15 min, 1 h (y 1 h en adelante). Un PIN correcto o la huella reinician el contador.
- **Pedir el PIN al volver**: si no se sabe cuándo salió la app, o el reloj retrocedió, se pide.
- Nunca se guardan números completos de tarjeta o cuenta, contraseñas ni credenciales bancarias; el PIN y
  la contraseña de la copia solo existen como huella o como clave derivada, nunca en texto.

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
| Cobro detectado que parece un recurrente; un solo gasto | `test/domain/capture/recurring_matcher_test.dart`, `test/data/detected_repository_test.dart`, `test/app/recurring_match_flow_test.dart` |
| Confirmar recurrente desde Inicio; aviso de presupuesto una sola vez | `test/app/planning_flow_test.dart` |
| Saldo insuficiente: ninguna cuenta queda en negativo (D70) | `test/data/funds_guard_test.dart` |
| Préstamos: cuota, plan de pagos, reparto, qué es gasto | `test/domain/loan_rules_test.dart` |
| Préstamos: crear, pagar, corregir, eliminar, conciliar | `test/data/loan_repository_test.dart`, `test/app/loan_flow_test.dart` |
| Totales de recurrentes esenciales y flexibles, equivalente mensual, cuotas de manejo, monedas | `test/domain/recurring_totals_rules_test.dart` |
| Reactivar una regla pausada, cambiar esencial/flexible, cuotas y cuota de manejo en Recurrentes | `test/app/recurring_flow_test.dart` |
| Migración v3 → v4 conserva datos y activa notificaciones | `test/drift/app_database/migration_test.dart` |
| Saldos por grupo, tarjetas débito, búsqueda, filtros, totales, edición rápida | `test/domain/history_debit_rules_test.dart` |
| Tarjetas débito: vínculo a la cuenta, archivar, borrar, cuentas con tarjetas | `test/data/debit_card_repository_test.dart` |
| Inicio por grupos, historial, edición rápida con Deshacer, débito recordada | `test/app/history_flow_test.dart` |
| Migración v4 → v5 conserva datos; CHECK de 4 dígitos | `test/drift/app_database/migration_test.dart` |
| Tabla (orden, celdas), edición directa, valores importados, columnas, vista previa, duplicados | `test/domain/table_import_rules_test.dart` |
| CSV y Excel de ida y vuelta, importación atómica, deshacer, exportar → importar | `test/data/import_export_test.dart` |
| Tabla: ordenar, editar celdas, exportar lo filtrado, importar con errores y duplicados | `test/app/data_grid_flow_test.dart` |
| Migración v5 → v6 conserva datos | `test/drift/app_database/migration_test.dart` |
| Devoluciones (límite, fecha, gasto eliminado), ajustes, conciliación | `test/domain/refund_reconciliation_rules_test.dart`, `test/data/refund_reconciliation_repository_test.dart` |
| Deudas: préstamo, pagos parciales, sentido de la deuda, totales por persona | `test/domain/debt_rules_test.dart`, `test/data/debt_repository_test.dart` |
| Gastos compartidos: reparto, partes = total, mi parte en presupuesto, quién pagó, edición | `test/domain/shared_expense_rules_test.dart`, `test/data/shared_expense_repository_test.dart` |
| Comprobantes: tipos, peso, nombre y agrupación por mes | `test/domain/attachment_rules_test.dart` |
| Comprobantes: todo o nada, repetidos, miniaturas, limpieza de huérfanos | `test/data/attachment_repository_test.dart` |
| Comprobantes en las copias: con y sin ellos, Drive en dos partes, descarga que se retoma | `test/data/backup_attachments_test.dart` |
| Comprobantes en pantalla: crear, editar, ver, compartir, borrar desde Ajustes, foto recuperada | `test/app/attachments_flow_test.dart` |
| Cuotas anteriores a la app: calendario, tope de deuda inicial, pagos | `test/domain/card_rules_test.dart`, `test/data/card_repository_test.dart` |
| Devolución, conciliación, deuda y gasto compartido desde la interfaz | `test/app/advanced_flow_test.dart` |
| Migración v6 → v7 conserva datos y reconstruye `installment_plans` | `test/drift/app_database/migration_test.dart` |
| Migración v7 → v8 conserva los recurrentes (también los pausados) y los deja esenciales | `test/drift/app_database/migration_test.dart` |
| Informes: períodos, ingresos/gastos, categorías, cuentas, tarjetas, comparación, evolución, cuotas, formato compacto | `test/domain/report_rules_test.dart` |
| Pantalla de informes: totales, tocar un mes, tabla, cambiar período, secciones | `test/app/reports_flow_test.dart` |
| Categorías propias: un solo emoji, "Cuota de manejo" protegida | `test/domain/category_rules_test.dart` |
| Crear categoría desde el registro con emoji escrito, emoji inválido, nombre protegido | `test/app/categories_flow_test.dart` |
| Manifiesto, rutas seguras, esquema, problemas que bloquean o avisan, copias automáticas, PIN, esperas, bloqueo al volver | `test/domain/backup_security_rules_test.dart` |
| Copia ida y vuelta con comprobantes y con todas las tablas llenas, cifrado (contraseña, alteración), base dañada, zip-slip, copia antigua, esquema nuevo, reversión si falla, relaciones intactas | `test/data/backup_service_test.dart` |
| PIN guardado solo como huella, esperas persistentes, ajustes | `test/data/security_repository_test.dart` |
| Crear copia, cambiar datos, revisar y restaurar con confirmación desde la interfaz | `test/app/backup_flow_test.dart` |
| Copia cifrada: archivo cortado o incompatible antes de la contraseña, iteraciones anteriores, contraseña equivocada sin cambios, contraseña fuera de los registros | `test/data/backup_service_test.dart` |
| Contraseña obligatoria, Drive, "Guardar en otro lugar", Drive ausente, cancelar guardar o restaurar, sin conexión | `test/app/backup_flow_test.dart` |
| Cuenta: cuándo mostrar la bienvenida, nombres, mensajes de error | `test/domain/account_rules_test.dart` |
| Registro e inicio con Google, sin cuenta, errores, cerrar sesión sin perder datos, sesión revocada, sin conexión | `test/app/account_flow_test.dart` |
| Activar PIN, bloqueo al volver, PIN incorrecto, esperas, huella, ocultar contenido | `test/app/security_flow_test.dart` |
| Zonas táctiles, nombres para lector de pantalla y contraste (claro y oscuro); letra a 1,3× y 2× sin desbordes | `test/app/accessibility_test.dart` |
| Canal nativo ausente → mensaje claro | `test/data/native_channel_test.dart` |
| Tasa de cambio, conversión, partidas en dos monedas, recurrente en dólares | `test/domain/exchange_rules_test.dart` |
| Intereses de las cuotas: tasa cero, desde un mes, efectiva anual | `test/domain/installment_terms_test.dart` |
| Tasas guardadas, gasto en dólares, transferir, deuda y tarjeta en otra moneda, intereses al pagar | `test/data/rates_repository_test.dart` |
| Comprar en dólares a cuotas con interés, pagar los intereses, agregar y borrar tasas | `test/app/rates_flow_test.dart` |
| Migración v10 → v11 conserva los datos y deja las cuotas a tasa cero; v11 → v12, como esenciales | `test/drift/app_database/migration_test.dart` |
| Evento del calendario: título, fecha, repetición, fin de mes, monto solo si se pide (D86) | `test/domain/calendar_event_rules_test.dart` |
| Resumen de Google Sheets: tipos que cuentan, una moneda por mes, cuándo toca, solo `drive.file` (D87) | `test/domain/sheets_export_rules_test.dart` |
| Compartir: solo campos permitidos, cuotas que van y faltan, intereses estimados sin tasa (D88) | `test/domain/share_summary_test.dart` |
| Entró y salió de una cuenta cuadran con su saldo (D90) | `test/domain/account_flow_rules_test.dart` |
| Tasas de referencia: validación, banco central primero, sin `double` (D93) | `test/domain/reference_rates_test.dart` |
| Llave Bre-B: tipos, validación y vista a medias (D96) | `test/domain/payment_key_test.dart` |
| Calendario de préstamos y tarjetas (D98) | `test/domain/calendar_payments_test.dart` |
| Avances: cuotas de capital fijo, comisión, simulación (D100) | `test/domain/cash_advance_test.dart` |
| Aporte a ahorros: nunca automático, historial, quincenal (D101) | `test/domain/savings_contribution_test.dart` |
| QR de la DIAN y recibos sin QR (D102, D103) | `test/domain/dian_invoice_test.dart`, `test/domain/receipt_reader_test.dart` |
| Recurrentes por cuenta y tarjeta; bolsillo de la tarjeta (D104) | `test/domain/recurring_totals_rules_test.dart`, `test/domain/accounts/card_pocket_test.dart` |
| Desglose e historia de una deuda (D105) | `test/domain/debt_history_test.dart` |
| Cuatro por mil: sugerido, corregido, en partidas e informes (D106) | `test/domain/gmf_test.dart` |
| Logros: los 20, en silencio la primera vez, nunca bajan (D109, D111) | `test/domain/achievement_rules_test.dart` |
