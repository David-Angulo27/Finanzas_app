# Decisiones técnicas

Registro breve de decisiones: qué se eligió, por qué y qué se descartó.

## D1 — Flutter + Drift sobre SQLite (no Room)
Room es de Android nativo. Drift 2.35 (nov-2026) es la capa SQLite más madura de Flutter: tipado, consultas
observables (clave para que el modo app y el modo tabla estén sincronizados), migraciones con pruebas.

## D2 — `sqlite3` 3.x en lugar de `sqlite3_flutter_libs`
`sqlite3_flutter_libs` está en fin de vida. `sqlite3` 3.x incluye SQLite mediante *build hooks* y permite
SQLCipher/SQLite3MultipleCiphers para cifrar en la Fase 9. Se usa a través de `drift_flutter`.

## D3 — Dinero como entero en unidad mínima
Evita errores de coma flotante. COP usa 2 dígitos ISO (centavos) aunque normalmente se muestren 0:
si un importe tiene centavos, se muestran (nunca se oculta dinero por redondeo).

## D4 — Libro de operaciones con partidas
Toda operación se representa con partidas por cuenta. Las reglas financieras (transferencia ≠ ingreso, pago
de tarjeta ≠ gasto, tarjeta ≠ disponible) se cumplen por construcción y se verifican con pruebas.

## D5 — Riverpod 3 (sin generador de código)
Gestión de estado e inyección de dependencias probada en el ecosistema; permite sustituir la base de datos por
una en memoria en pruebas. Sin `riverpod_generator` para no añadir más generación de código de la necesaria.

## D6 — go_router 18
Navegación declarativa con pestañas que conservan su estado (`StatefulShellRoute`) y redirección a la
configuración inicial.

## D7 — `material_ui` en lugar de `package:flutter/material.dart`
Flutter 3.50 separó Material en el paquete `material_ui`, y las traducciones de Material también
(`GlobalMaterialLocalizations.delegates`), por lo que no se usa `flutter_localizations`.
Si una dependencia futura aún importa `flutter/material.dart`, se usará `MaterialUiCompatibilityBridge`.

## D8 — UUID v7 + auditoría + borrado lógico
Preparación para sincronización futura sin cambiar el modelo. v7 es ordenado por tiempo (índices eficientes).

## D9 — Paleta del usuario, sin `ColorScheme.fromSeed`
El `ColorScheme` se construye a mano con la paleta del usuario. Contraste medido: el teal (#4FA095) no se usa
como fondo de texto normal (3,1:1 con blanco). Tonos derivados marcados como preliminares hasta recibir la
imagen de referencia completa.

## D10 — Avatares con derechos fuera del repositorio
*(Sin uso desde D65: los avatares son propios y la carpeta se borró.)*
El repositorio es público: en Git solo hay avatares libres (emoji). Las imágenes de personajes de videojuegos
irán en `assets/avatars_local/` (ignorada por Git), solo para uso personal.

## D11 — Backup básico adelantado a la Fase 2
Reinstalar la app durante el desarrollo borra la base de datos. Como se usarán datos reales desde la Fase 2,
se adelanta una exportación/backup básico; el backup completo y su restauración validada siguen en la Fase 9.

## D12 — Recurrentes con confirmación por defecto
Los pagos recurrentes generan un pendiente que el usuario confirma (el importe real puede variar). Cada regla
podrá marcarse como automática.

## D13 — Fechas de movimientos como fecha de calendario (`LocalDate`)
Un gasto ocurre "un día", no "en un instante". Guardar `DateTime` podría mover un movimiento de día al
cambiar de zona horaria. Se guarda como texto `yyyy-MM-dd`, que además se ordena bien.

## D14 — "Efectivo" y categorías iniciales se crean solos
Para registrar el primer gasto sin configurar nada. Se crean en la instalación y en la migración v1→v2.
"Devolución" no es categoría de ingreso: las devoluciones se vincularán al gasto original (Fase 7).

## D15 — Cuentas archivadas siguen contando en los totales
Archivar oculta la cuenta para movimientos nuevos, pero su dinero existe. Al archivar con saldo distinto
de cero, la app lo advierte.

## D16 — Borrado lógico de movimientos con "Deshacer"
Eliminar marca `deleted_at`; deja de contar en saldos al instante y puede deshacerse. Cuentas y
categorías con historial no se borran (RESTRICT en la base de datos + validación en el repositorio).

## D17 — Registro rápido con botón Guardar fijo
El panel de registro/edición mantiene "Guardar" fijo al pie, visible sobre el teclado. Se recuerdan la
última cuenta y categoría usadas por tipo de movimiento (derivadas del historial, sin tabla extra).

## D18 — Transferencias solo entre la misma moneda (por ahora)
Transferir COP → USD requiere guardar tasa e importes de ambos lados. Se rechaza con un mensaje claro
hasta implementar conversiones explícitas.

## D19 — La tarjeta es una cuenta; su deuda es su saldo derivado
No se guarda "deuda actual": se calcula como en cualquier cuenta. Los datos propios (cupo, corte, pago,
cuota de manejo) van en `card_details`. Así el disponible y la deuda nunca se mezclan y un solo cálculo
sirve para todo.

## D20 — Cuotas = solo capital; intereses como cargo aparte
El interés real depende de la tasa del banco y del saldo de cada mes; calcularlo en la app daría cifras
falsas con apariencia exacta. Las cuotas guardan solo capital (exacto) y los intereses del extracto se
registran como cargo de tarjeta. Así el capital y el costo de financiarse quedan separados en informes.

## D21 — "Pagada" se deriva del pago vinculado
Una cuota pagada con un pago registrado apunta a ese pago. Si el pago se elimina (o se deshace la
eliminación), el estado de la cuota se corrige solo, sin escrituras adicionales que puedan quedar
desincronizadas.

## D22 — La cuota de manejo se cobra al abrir la app, sin servicios en segundo plano
Al abrir o volver a la app se registran los cobros vencidos, en una transacción que avanza la fecha del
próximo cobro. Es idempotente y no requiere permisos de ejecución en segundo plano. Si la app no se abre
en semanas, al abrirla se registran todos los cobros pendientes con su fecha real.

## D23 — Cambiar corte o pago no mueve cuotas ya calculadas
Las cuotas reflejan lo que el banco programó al momento de la compra. Los días nuevos aplican a compras
futuras.

## D24 — Limitación conocida: compras a cuotas anteriores a la app
Se incluyen en la "deuda al empezar" de la tarjeta, pero no tienen calendario. **Resuelta en la Fase 7: ver D41.** Registrarlas como compra
duplicaría la deuda. Se evaluará en la Fase 6 (importación) una forma de cargar planes existentes sin
afectar saldos.

## D25 — Recurrentes: confirmar por defecto, automático como opción
El importe real de un arriendo, un servicio o el salario suele variar. Registrar solo el esperado dejaría
saldos falsos sin que el usuario lo note. Por eso cada ocurrencia espera confirmación con el importe real;
lo que no varía (una suscripción) puede marcarse como automático.

## D26 — Presupuesto: la compra a cuotas cuenta completa en su mes
El gasto ocurre el día de la compra; las cuotas son la forma de pagar la deuda. Repartirla en meses haría
que el presupuesto dependiera de la financiación y no del consumo.

## D27 — Notificaciones locales sin alarmas exactas ni servicios en segundo plano
Se usa `flutter_local_notifications` con recordatorios inexactos (no se piden `SCHEDULE_EXACT_ALARM` ni
`USE_EXACT_ALARM`): un aviso a las 9:00 no necesita precisión de segundos y esos permisos tienen
restricciones en Play Store. Se reprograman al abrir la app (horizonte de 35 días) y tras reiniciar el
teléfono (`RECEIVE_BOOT_COMPLETED`). Requiere desugaring de Java en Android.

## D28 — Presupuestos y reglas recurrentes se eliminan, no se archivan
Son configuración, no historial: lo gastado se deriva y los movimientos generados por una regla se conservan
(`recurring_rule_id` pasa a nulo). Para detener una regla sin borrarla está "Pausar".

## D29 — La tarjeta débito es un medio de pago, no una cuenta
Si fuera una cuenta tendría saldo propio y habría que transferir entre ella y el banco: el mismo dinero
aparecería dos veces o habría que cuadrarlo a mano. Como medio de pago (`transactions.debit_card_id`), el
saldo sigue derivándose solo de la cuenta y la tarjeta únicamente dice con qué se pagó. Solo se guardan los
últimos 4 dígitos.

## D30 — El historial se filtra en memoria
Los filtros y la búsqueda se aplican en Dart sobre la lista observada (`TransactionFilter`, con pruebas),
no en SQL. Para el volumen de una persona (miles de movimientos) es instantáneo, se actualiza en vivo y la
búsqueda sin tildes es más simple y correcta que en SQLite. Si algún día el volumen lo exige, se moverá a
consultas con índices sin cambiar la interfaz.

## D31 — Billeteras digitales en su propia línea
Pedido del usuario: Inicio muestra Bancos, Billeteras y Efectivo por separado, y el total disponible.

## D32 — Edición rápida con "Deshacer" en lugar de confirmación
Cambiar importe, categoría o fecha es un solo paso y se puede deshacer, porque pedir confirmación en cada
cambio pequeño contradice "pocos pasos para modificar algo". Eliminar sí pide confirmación (y también
ofrece "Deshacer").

## D33 — Tabla propia en lugar de una librería
`two_dimensional_scrollables` no estaba disponible (sin conexión) y Syncfusion exige licencia. La tabla es
un `ListView` perezoso de filas de ancho fijo dentro de un desplazamiento horizontal, con el encabezado
fuera de la lista (fijo). Basta para miles de filas y no agrega dependencias. Si hiciera falta fijar
también la primera columna, se reevaluará.

## D34 — Excel, CSV y selector de archivos propios
- **.xlsx** se escribe y lee con `archive` (ZIP) y `xml` (ambos de dart.dev, BSD): el paquete `excel` está
  sin mantenimiento. Se escriben fechas reales y números exactos (texto decimal armado desde enteros,
  sin `double`). Los .xls antiguos no se leen: se pide guardarlos como .xlsx o .csv.
- **CSV** propio (RFC 4180), con `;` y BOM para que Excel en español lo abra en columnas.
- **Selector**: canal nativo `finanzas/files` con `ACTION_OPEN_DOCUMENT` en `MainActivity.kt`. No pide
  permisos de almacenamiento (el usuario concede solo ese archivo) y evita una dependencia. Máximo 20 MB.
  En iOS habrá que implementar el mismo canal.

## D35 — Importación en lotes que se pueden deshacer
Cada importación es un `import_batch`. Si salió mal (cuenta equivocada, archivo repetido), se deshace
completa sin borrar movimientos uno por uno. Todo entra en una transacción: si una fila falla al guardar,
no entra ninguna.

## D36 — Exportar = lo que se ve
La exportación usa la búsqueda, los filtros y el orden actuales de la tabla: así se exporta "todo, un
período, una cuenta, una tarjeta, una categoría o un resultado de búsqueda" sin otra pantalla. Incluye tipo,
cuentas por nombre, moneda e id para poder volver a importarla; las relaciones internas (cuotas, pagos)
solo las conserva la copia de seguridad.

## D37 — Deudas con personas como cuentas internas
Cada deuda es una cuenta (`personReceivable` / `personPayable`) con `debt_details`, igual que una tarjeta
con `card_details`. Así su saldo se deriva de partidas como todo lo demás, los totales "Te deben" y "Deuda"
salen solos, y prestar o cobrar es un movimiento entre cuentas (no ingreso ni gasto). Alternativa
descartada: una tabla de deudas con su propio saldo, que habría sido un segundo lugar donde guardar dinero.
Invariante: una deuda nunca cambia de sentido (si "le debo" quedara positiva, sería un "me debe" mal
registrado).

## D38 — La devolución reduce el gasto, no es un ingreso
Una devolución va ligada a su gasto y resta en su categoría: el presupuesto y los totales muestran lo que
realmente se gastó. Contarla como ingreso inflaría ingresos y gastos a la vez. Por eso el gasto original no
se puede eliminar ni rebajar por debajo de lo devuelto.

## D39 — Ajustes con motivo y registro de conciliación
El saldo nunca se edita: una diferencia con el banco se corrige con un ajuste (operación propia, no
ingreso ni gasto) con motivo obligatorio, y cada conciliación queda guardada (saldo app, saldo real,
ajuste). Si el ajuste se elimina después, la conciliación se ve descuadrada en lugar de desaparecer.

## D40 — Gasto compartido: solo mi parte es gasto
Las partes de los demás son deudas internas (D37), una por persona, cuyo estado (pendiente/pagada) se
deriva de sus pagos. Si pagó otra persona, solo se registra lo que le debo. Así el presupuesto refleja mi
consumo real y los cobros quedan en "Te deben". El sobrante del reparto igual lo pone quien pagó (es quien
adelantó el dinero). Las partes se guardan en `shared_expense_parts` para poder editar el gasto completo.

## D41 — Cuotas anteriores a la app: solo calendario (resuelve D24)
Un plan sin compra (`transaction_id` nulo) guarda las cuotas que faltan y cuántas se pagaron antes. No
genera partidas porque esa deuda ya está en la deuda inicial de la tarjeta; por eso todos esos planes juntos
no pueden superarla. Sus cuotas se pagan y cuentan en el pago sugerido como las de una compra registrada.

## D42 — Comprobantes comprimidos en el teléfono, sin librerías nuevas
El canal propio `finanzas/files` (D34) agrega la cámara del sistema (con un `FileProvider` sobre una carpeta
temporal) y el selector de fotos/PDF. Las fotos se reducen en Android a 1600 px, JPEG 80, con la
orientación corregida; no se piden permisos de cámara ni de almacenamiento. Los archivos van en una carpeta
privada de la app y la base de datos guarda solo su nombre. Desde la Fase 9 entran en la copia de
seguridad (D45).

## D43 — Gráficos propios y colores de gráfico validados
Como la tabla (D33) y Excel (D34), los gráficos se dibujan con `CustomPainter` (barras por mes, línea y barras
horizontales): pocos tipos, control total del aspecto y sin depender de pub sin internet. Cada gráfico se
puede tocar (detalle exacto del mes), tiene leyenda si hay dos series, descripción para lectores de pantalla
y, en los de meses, vista de tabla. Los textos usan siempre el importe exacto; los ejes, el formato compacto
(`$1,2 M`). El teal de marca es demasiado apagado para distinguir series, así que se derivaron
`chartIncome`/`chartExpense` (claro `#008C7A`/`#C9442E`, oscuro `#1FB39E`/`#F26F5E`), validados con
comprobaciones de luminosidad, croma, separación para daltonismo (ΔE ≥ 10) y contraste ≥ 3:1. Se revisarán con
la paleta definitiva en la Fase 10.

## D44 — Informes calculados al vuelo, sin tablas nuevas
Los informes se derivan de los movimientos en memoria (como el historial, D30), con las reglas de
presupuestos y totales: no hay cifras guardadas que puedan quedar desactualizadas ni migración. Si con muchos
años de datos se vuelve lento, se pasará a consultas SQL agregadas manteniendo las mismas pruebas.

## D45 — Copia de seguridad: un archivo completo, verificable y restaurable sin riesgo
**Formato** (versión 1): un `.zip` con `manifest.json`, `finanzas.sqlite` (hecho con `VACUUM INTO`, una foto
coherente aunque la app esté abierta) y `comprobantes/<archivo>`. El manifiesto guarda formato, versión del
formato, versión del esquema, fecha (UTC), tamaño y SHA-256 de cada archivo, y cuántos registros hay de cada
tipo. Se puede proteger con contraseña: el zip entero se cifra en un `.cifrado` con AES-256-GCM y clave
PBKDF2-HMAC-SHA256 (300 000 iteraciones; 600 000 desde D56; sal y nonce aleatorios, cabecera `FINZCIF1` autenticada). Sin la
contraseña no hay forma de recuperarla. Las copias de las Fases 1–8 (`.sqlite` suelto) se siguen pudiendo
restaurar. El tipo se reconoce por los primeros bytes, no por la extensión.

**Restaurar** nunca toca los datos hasta el final:
1. se revisa en una carpeta aparte: descifrar, extraer solo rutas seguras (sin `..` ni rutas absolutas),
   comprobar SHA-256, `integrity_check` y `foreign_key_check`, versión del esquema (una más nueva que la app
   se rechaza; una más vieja se migra) y comprobantes sin archivo;
2. el usuario ve qué trae la copia frente a lo que hay ahora y confirma (escribiendo **RESTAURAR**; desde
   D56, con el diálogo "Restaurar copia");
3. se guarda una copia automática de los datos actuales (se conservan las últimas 3, para deshacer);
4. la base de datos se suspende (la app muestra "Restaurando", se descartan las consultas en vivo y se
   cierra la conexión), se reemplazan base de datos y comprobantes por renombrado, y si algo falla se
   vuelve a lo anterior;
5. la base de datos se reanuda y toda la app se reconstruye con los datos nuevos.

Un comprobante dañado o ausente no bloquea la restauración (se avisa); una base de datos dañada sí.

**Nube (futuro)**: el archivo es autocontenido y el cifrado es del lado del teléfono, así que subirlo a
Drive u otro servicio no exige cambiar el formato: bastaría otra implementación de `BackupExchange`.

**Android Auto Backup** (apagado en D73) queda activo pero sin las claves del almacenamiento seguro ni la carpeta de copias
automáticas (`backup_rules.xml`, `data_extraction_rules.xml`).

## D46 — Bloqueo con PIN y huella, fuera de la base de datos
El PIN (4 a 6 dígitos; se rechazan los repetidos y consecutivos) se guarda solo como huella
PBKDF2-HMAC-SHA256 (120 000 iteraciones, sal aleatoria) en `flutter_secure_storage` (Android Keystore),
junto con los ajustes de seguridad y el contador de intentos. **No va en la base de datos ni en las copias**:
restaurar una copia en otro teléfono no trae el PIN, y un PIN olvidado no se recupera (la salida es borrar
los datos de la app y restaurar una copia).

- Intentos: 5 libres; luego esperas de 30 s, 1 min, 5 min, 15 min y 1 h. El contador se guarda, así que
  cerrar la app no lo reinicia.
- Pedir el PIN al volver: inmediatamente, tras 1 minuto o tras 5 minutos. Abrir la cámara, el selector de
  archivos, "Compartir" o la huella no cuenta como salir de la app (`ExternalActivity`).
- Huella o rostro con `local_auth` (solo biometría fuerte del sistema); si falla o se cancela, queda el PIN.
- "Ocultar en apps recientes" activa `FLAG_SECURE` (también impide capturas de pantalla).
- La pantalla de bloqueo se pinta encima de la app sin desmontarla: lo que estaba a medio escribir se
  conserva.
- Si el almacenamiento seguro no se puede leer, la app abre sin bloqueo (es preferible a dejar al usuario
  fuera de sus datos).

**Cifrado de la base de datos en reposo**: no se hace todavía. Los datos viven en la carpeta privada de la
app, que Android cifra con el cifrado por archivo del teléfono. Cifrar también el SQLite (SQLCipher /
SQLite3MultipleCiphers) queda como mejora posible; complicaría las copias y las migraciones.

## D47 — Paleta definitiva: verdes de la imagen + azul marino (reemplazada por D50)
La imagen de referencia del usuario es toda verde (salvia, menta, oliva), pero los códigos escritos en ella
(#F6F6C9, #BAD1C2, #4FA095, #153462) no coinciden con sus recuadros. Decisión del usuario (Fase 10): la base
son los verdes de la imagen, medidos píxel a píxel, para fondos, tarjetas y acentos; el azul marino #153462
queda para el texto y lo importante, porque los verdes solos no dan contraste para leer. Modo oscuro: verde
oliva muy oscuro (derivado, no invertido), con el azul marino en lo seleccionado para que la identidad siga
reconocible. Contraste WCAG medido: texto 11,3:1, texto secundario 7,8:1, ingresos 5,8:1, bordes 4,0:1 (modo
claro); texto 15,9:1 y secundario 10,1:1 (oscuro). Los colores de gráfico de D43 se volvieron a validar contra
las superficies nuevas y siguen pasando. Todo vive en `lib/app/theme/` (`AppPalette`).

## D48 — Accesibilidad y animaciones medidas, no a ojo
- Pruebas automáticas (`test/app/accessibility_test.dart`): en las 5 pestañas, en modo claro y oscuro, se
  comprueban las pautas de Flutter para Android y WCAG (zonas táctiles de 48 dp, botones con nombre para el
  lector de pantalla, contraste del texto); y con la letra del sistema a 1,3× y 2× nada se desborda.
- Con la letra al 150 % o más, el importe que va a la derecha de una fila pasa debajo del texto
  (`amountSlots`, `lib/shared/widgets/large_text.dart`): se reacomoda en vez de achicar la letra.
- Animaciones discretas: el saldo principal pasa de la cifra anterior a la nueva (solo visual, con
  aritmética entera; el lector de pantalla lee solo el valor final) y las barras y líneas de los gráficos
  crecen al abrir o cambiar de período, no al tocar un mes. Si el sistema pide quitar animaciones, no hay.

## D49 — iOS preparado pero sin probar
En Windows no se puede compilar para iPhone. Se escribió en `ios/Runner/AppDelegate.swift` el equivalente
de los canales propios (`finanzas/files`: selector de documentos, cámara, comprobantes comprimidos, copia de
seguridad a la caché; `finanzas/security`: tapar la app en el selector de apps, porque iOS no permite
bloquear capturas) y en `Info.plist` los textos de permiso de cámara y Face ID. Si el lado nativo falta o
falla al registrarse, la app muestra "Esta función todavía no está disponible en este teléfono" en vez de un
error técnico (`callNative`). Antes de usarla en un iPhone: compilar en una Mac, probar cada canal y revisar
las notificaciones locales (permiso y presentación en primer plano).

## D50 — Identidad Hoymoni: nombre, logo y paleta de la referencia
El usuario dio el nombre (**Hoymoni**), el logo (lupa/moneda verde neón sobre fondo casi negro) y una imagen de
referencia de la interfaz en claro y oscuro. Reemplaza la paleta de D47.
- **Nombre**: visible en el lanzador, iOS, bloqueo, huella, bienvenida y copias de seguridad. El paquete,
  el `applicationId` y las clases internas (`FinanzasApp`) no cambian: renombrarlos no aporta y rompería
  la instalación existente.
- **Ícono**: generado desde el PNG del usuario (`logo app.png`, fuera del repo). Android usa ícono adaptable
  (dibujo recortado sobre `#07070A`, con versión monocroma para Android 13+) y PNG redondeado para versiones
  antiguas; iOS, el dibujo sobre fondo opaco. El logo recortado y transparente queda en `assets/brand/logo.png`
  para el encabezado, el bloqueo y la bienvenida. El logo es del usuario, por eso puede ir en el repo público.
- **Paleta** (medida píxel a píxel en la referencia): claro = crema `#FEF7F2`, tarjetas beige `#F7ECDE`, verde
  hoja `#24631B`, pestaña activa pistacho; oscuro = `#131413`, tarjetas grafito `#242320`, verde neón `#95F347`.
  Los tonos de la imagen que no alcanzan contraste WCAG para texto se oscurecieron o aclararon (el gris del
  texto secundario daba 2,3:1 → 5,3:1). Tarjetas sin borde, radio 20.
- **Inicio**: logo + nombre arriba; el saldo en una tarjeta con degradado verde (el texto queda sobre el
  tramo oscuro, blanco ≥ 5,3:1) con un ojo para ocultar cifras mientras se muestra el teléfono (también los saldos de cuentas y tarjetas
  del inicio, no de otras pantallas; la elección se guarda en el almacenamiento seguro, `hide_amounts`); accesos
  rápidos Gasto, Ingreso, Transferir, Informes (la app no envía ni recibe dinero, así que no se copiaron
  "Enviar/Recibir"); "Mis finanzas" con una dona de gastos del mes (3 categorías mayores + "Otros",
  `ReportRules.topWithOthers`, porcentajes en texto). Se mantienen las 5 pestañas (decisión del usuario).
- **Gráficos**: ingresos/gastos siguen en verde azulado y rojo (D43), porque verde contra rojo no se distingue
  con daltonismo (ΔE 3,5). La dona usa un solo verde de oscuro a claro (escala ordinal validada).

## D51 — Categorías propias más a mano
Crear y editar categorías existía desde la Fase 2 (Ajustes → Categorías), pero estaba lejos del momento en
que se necesita. Se agregó: "+ Nueva" en el registro de un movimiento (crea y deja elegida la categoría, del
tipo del movimiento), un campo para escribir cualquier emoji como ícono (validado: uno solo) y la protección
de "Cuota de manejo" (solo cambia el ícono), porque los cobros automáticos la buscan por nombre. Se prefirió
proteger el nombre a migrar el esquema para buscarla por un id fijo: el resultado para el usuario es el
mismo y no toca la base de datos. Las predeterminadas se conservan y se pueden renombrar.

## D52 — Avatares voxel dibujados en código, sin motor 3D ni archivos
El usuario pidió avatares 3D estilo voxel muy livianos: 4 peinados (hombre crespo y liso, mujer largo y corto),
5 tonos de piel, 5 colores de cabello y 5 de ojos, siempre con el buzo verde de Hoymoni, sin ropa ni
accesorios personalizables.

**Opciones evaluadas.**
- *GLB/glTF con un visor web (`model_viewer_plus`)*: corre dentro de un WebView. Es pesado en teléfonos
  modestos y depende de la versión del WebView.
- *GLB con `flutter_scene`*: es nativo, pero necesita activar Flutter GPU y agrega una dependencia y un flujo de
  modelado (Blender o MagicaVoxel) que este proyecto no tiene.
- *Voxels definidos en datos y dibujados con un renderizador propio en Dart puro*: elegida.

**Cómo funciona.**
- **Un solo cuerpo base.** El buzo, el cuello, la cabeza y el rostro son los mismos para todos. Cada peinado
  solo agrega o reemplaza los voxels del cabello.
- **El color se asigna al dibujar.** Cada voxel dice qué pieza es (piel, iris, cabello…) y la paleta lo
  colorea según la configuración. Así salen 500 combinaciones de 4 modelos pequeños.
- **Sin texturas.** Los mechones (damero en el crespo, rayas en el liso y el largo) son voxels del cabello un
  tono más oscuro.
- **El dibujo cuesta poco.** No se dibujan las caras pegadas a otro cubo ni las que miran hacia atrás. La luz
  es un tono fijo por cara (sin sombras). Todo se dibuja en **una sola llamada** (`drawVertices`) y queda en
  caché por configuración y giro.

**Medidas.**
| Dato | Valor |
|---|---|
| Voxels por modelo | 1.870–2.040 |
| Caras dibujadas | 650–900 (1.300–1.800 triángulos) |
| Llamadas de dibujo | 1 |
| Materiales y texturas | 0 |
| Archivos | 0 (los modelos son código) |
| Dependencias nuevas | 0 |
| Peso en el APK | unos pocos KB de código |

**Dónde se usa.**
- Se edita en la bienvenida y en Ajustes → perfil: vista previa grande que se gira arrastrando (doble toque
  la endereza), 4 peinados y 3 filas de 5 colores, cada uno con nombre para el lector de pantalla.
- En el inicio y en Ajustes se muestra pequeño, en un círculo y enfocado en la cara.

**Qué se guarda.**
- Solo la configuración, en `avatar_key`: `voxel:1:<peinado>:<piel>:<cabello>:<ojos>`. No hubo que cambiar el
  esquema de la base de datos.
- Los avatares emoji ya guardados se siguen mostrando.

**Estilo (ajustado a la referencia del usuario).** Cabeza grande y casi de frente, ojos grandes (blanco + pupila
del color elegido), boca pequeña y recta (sin sonrisa), solo asoman los hombros del buzo con la capucha recogida. Peinados: liso
desordenado, crespo con volumen, largo con raya al medio y moño (el código guardado sigue siendo `female_short`).

**Sin animaciones por ahora.** Una respiración o un saludo cuestan poco, pero obligan a redibujar en cada
cuadro. La prioridad fue identidad > rendimiento > animación.

Para ajustar el diseño: `flutter test tool/avatar_preview_test.dart --dart-define=OUT=hoja.png` genera una hoja
con los avatares.

## D53 — Limpieza: versión release para el uso diario y dependencias sin usar
Revisión de todo el proyecto antes del periodo de prueba.

| Revisado | Resultado |
|---|---|
| Código | Ningún archivo ni tipo sin usar (se buscó cada clase, enum y typedef de `lib/`) |
| Dependencias | `intl` no se usaba: se quitó. `cupertino_icons` se queda: Flutter lo pide en pantallas de iOS y la versión final solo incluye los íconos usados (848 bytes). `cryptography_flutter` se queda aunque no se importe: se registra solo y acelera el cifrado de las copias |
| Recursos | Solo los íconos del lanzador (~280 KB) y el logo (48 KB) |
| APK de depuración | 208 MB: es el que se venía instalando |
| APK release arm64 | 24,2 MB; con `--split-debug-info` **22,8 MB** |

La mayor ganancia es instalar la versión release (comando en `DESARROLLO.md`): 9 veces más liviana y más
rápida, porque el código va compilado y no trae el soporte de *hot reload*. No se ofusca el código (el
repositorio es público, no hay nada que esconder) y R8 ya reduce la parte de Android por defecto.

El aviso "Intent verification failed … will be IGNORED in release builds" que salía en logcat no afecta: solo
ignora datos extra de intents enviados por otras apps; abrir la app desde el lanzador funciona igual.

## D54 — Recurrentes y Categorías también desde Inicio
El usuario pidió hacerlos más fáciles de descubrir, sin quitarlos de Ajustes. Los accesos rápidos de Inicio
pasan a dos filas de tres: Gasto, Ingreso, Transferir / Recurrentes, Categorías, Informes.

- **Misma pantalla, mismos datos:** Inicio abre `CategoriesPage` en `/inicio/categorias` (además de
  `/ajustes/categorias`) para no saltar a la pestaña Ajustes; los proveedores y la tabla son los mismos, así
  que lo que se crea o edita en un lado se ve en el otro. Recurrentes ya vivía en `/inicio/recurrentes`.
- **Categoría nueva desde el editor de recurrentes:** el chip "Nueva" usa el mismo `showCategoryEditor` que
  el registro de movimientos (tipo fijo según el recurrente) y deja la categoría elegida.

## D55 — Presentación de marca al entrar
> Reemplazada por D64: otra animación y solo al abrir la app.

Al abrir la app (con o sin PIN) y tras cada autenticación correcta (PIN, huella o rostro) un círculo verde se expande desde el centro (degradado
`neon → olive → sprout → leaf` de `AppPalette`), aparece el ícono sobre su cuadro oscuro (como el ícono de la
app) y las letras de **Hoymoni** caen una a una, de izquierda a derecha, con un rebote corto
(`Curves.easeOutBack`, ~3 px).

- **Ligera:** widget propio (`BrandIntro`) con dos `AnimationController`, un `CustomPainter` para el círculo
  (el degradado se calcula una vez por tamaño) y `FadeTransition`/`SlideTransition` para las letras, que solo
  repintan, sin reconstruir widgets en cada cuadro. Sin video, 3D, imágenes nuevas ni dependencias. La app
  sigue montada y cargando debajo.
- **Sin espera fija:** termina cuando acaba su propio movimiento (~1,1 s) **y** el inicio tiene sus datos
  (saldos, movimientos y totales cargados o con error); si la app tarda más, el logo se queda quieto hasta que
  esté lista. Luego se desvanece en 240 ms. Un toque la salta.
- **Cuándo:** cada vez que `LockGate` pasa a desbloqueado: al abrir la app (sin PIN, de "cargando" a
  desbloqueado; con PIN, tras autenticarse) y al desbloquear después de volver. Volver a la app sin bloqueo no
  la repite. Con "quitar animaciones" del sistema no se muestra. Con la letra del sistema grande el logo se
  reduce para caber (`FittedBox`), en vez de desbordarse.
- **iOS:** la animación es solo Flutter (igual en ambos sistemas; Face ID pasa por el mismo `LockGate`). La
  pantalla de arranque nativa de iOS era blanca: ahora usa el color `LaunchBackground` (crema / noche, como
  `splash_background` en Android) para que no haya salto de color antes del verde. Sin compilar (no hay Mac).
- **Nombre:** las letras se escriben en código como "Hoymoni" (la imagen de referencia del usuario dice
  "Hoymony"; manda el nombre que él indicó). El ícono es `assets/brand/logo.png`, sin cambios.

## D56 — Cuenta de Google opcional y copias cifradas guardadas por el sistema
**Identificador definitivo**: `com.hoymoni.app` en Android (`applicationId` y `namespace`) e iOS (bundle id).
Se cambió antes de configurar Firebase y de publicar, porque después ya no se puede cambiar: el teléfono la
instala como **otra app**, sin los datos de la anterior (se pasan con una copia).

**Cuenta (Firebase Authentication, solo eso)**: la bienvenida ofrece "Continuar con Google" y "Continuar sin
cuenta". La cuenta solo identifica al usuario (nombre, correo, foto) y propone su primer nombre en la
configuración inicial. **No sube nada**: los datos siguen solo en el teléfono, la app funciona sin conexión y
no hay Firestore, Storage, servidores propios ni sincronización.
- Google con `google_sign_in` 7 (Credential Manager de Android) → `GoogleAuthProvider.credential(idToken)` →
  `signInWithCredential`. Errores traducidos a mensajes claros (`AccountRules.message`); cerrar la ventana de
  Google no es un error.
- Cómo eligió entrar (`google`/`local`) se guarda en el almacenamiento seguro (`account_mode`), por
  teléfono: no va en las copias.
- Sin conexión, con la sesión guardada se entra normal; si Google o Firebase la revocan, vuelve la
  bienvenida.
- **Cerrar sesión no borra datos**: vuelve a la bienvenida y todo sigue en el teléfono. Si algún día se
  agrega borrar datos, será una opción aparte, explícita y con confirmación (decisión del usuario).
- Sin `google-services.json` (o el `.plist` en iOS) la app compila igual: el plugin de Gradle solo se aplica
  si el archivo existe, y "Continuar con Google" explica que no está disponible. Esos archivos **no se suben**
  al repositorio (es público).

**Copias**: la contraseña ahora es **obligatoria** (mínimo 8 caracteres, escrita dos veces); no se guarda,
no se envía a Google, Firebase ni Drive y no aparece en registros (hay prueba). PBKDF2 sube de 300 000 a
**600 000 iteraciones** (mínimo actual de OWASP para PBKDF2-HMAC-SHA256); cada copia guarda las suyas en la
cabecera, así que las anteriores se siguen abriendo. Una cabecera con más de 5 000 000 se rechaza como
incompatible (evita dejar el teléfono pegado con un archivo manipulado). Las copias antiguas sin contraseña
se pueden seguir restaurando.

**Guardar**: "Guardar en Google Drive" abre la pantalla "Guardar en Drive" de la app de Drive
(`ACTION_SEND` dirigido a Drive vía `FileProvider`), y "Guardar en otro lugar" el "Guardar como" del sistema
(`ACTION_CREATE_DOCUMENT`). **Sin API de Drive, sin permisos nuevos ni inicio de sesión extra** (decisión del
usuario: más rápido y liviano). Consecuencia: la app no puede confirmar que Drive terminó de subirla; solo
dice "Si tocaste "Guardar" en Google Drive, tu copia ya está allí". Sin Drive instalado se avisa y se sugiere
la otra opción. En iOS ambas usan la hoja de compartir (sin compilar).

**Restaurar** (como D45, con dos cambios): la confirmación es un diálogo "Vas a restaurar una copia de
seguridad" con "Restaurar copia" / "Cancelar" (ya no se escribe RESTAURAR), y la cabecera se revisa **antes**
de pedir la contraseña (archivo cortado, que no es una copia o incompatible).
**Limitación**: con AES-GCM la integridad del contenido solo se puede comprobar al descifrar, es decir,
después de la contraseña; un archivo alterado se detecta entonces y no toca nada.

## D57 — Recorrido inicial de 10 pasos según la referencia del usuario
Reemplaza la configuración inicial (nombre, avatar y moneda en un formulario) y la bienvenida de D56 por el
recorrido de la imagen de referencia (`icono_app/Pantallas de bienvenida y seguridad de hoymoni.png`):
bienvenida → cuenta de Google → avatar → cuentas → movimientos → pagos → gastos → Excel → copias y sin
internet → PIN. La presentación de marca (D55) sigue antes, sin cambios.

- **Personajes**: los avatares voxel de D52, dibujados en código, con combinaciones que ya existen (nada de
  peinados ni colores nuevos). Se agregó solo un encuadre más cerrado (`AvatarFraming.figure`) para las
  ilustraciones. No se usaron los PNG de la carpeta: `personajes .png` es una miniatura (≈ 320 × 95 px) y
  los avatares ya son esos personajes. Resultado: el APK sube 0,1 MB.
- **Ilustraciones** con íconos del sistema y tarjetas (sin logos de bancos ni el de Excel; la "G" de Google
  sí, en su botón). Se escalan con el alto disponible (`ArtScale`) y se desplazan si no caben.
- **Movimiento**: cambio de paso deslizando 360 ms; título, ilustración y textos aparecen con un fundido y
  subida de 12 px escalonados 60 ms (máximo 240 ms, curva de desaceleración exponencial); el punto activo se
  alarga. Sin temporizadores (un controlador por elemento). Personajes estáticos. Con "quitar animaciones"
  del sistema todo aparece sin movimiento.
- **Navegación**: con botones, no deslizando, para que el paso de la cuenta no se salte sin elegir.
  "Omitir" lleva al siguiente paso que pide decisión (la cuenta si falta; si no, el PIN); en el paso de la
  cuenta equivale a "Continuar sin cuenta". El gesto de volver retrocede un paso.
- **Cuenta**: el mismo componente (`GoogleAccountStep`) sirve en el recorrido y en `/cuenta`, que ahora solo
  aparece si se cerró sesión o Google revocó la sesión después del recorrido. Con Google se toma su primer
  nombre. El texto aclara que Google solo identifica: los datos siguen en el teléfono.
- **PIN**: "Crear un PIN" usa el mismo flujo y almacenamiento de Ajustes › Seguridad (D46); no hay un
  segundo sistema. La huella se activa después en Ajustes.
- **Se quitaron** del primer uso el nombre y la moneda (siguen en Ajustes; la moneda por defecto es COP), y
  el parámetro de moneda de `completeOnboarding`, que ya no se usaba.
- **Diferencias con la referencia, a propósito**: el paso de Excel muestra **XLSX y CSV**, no XLS, porque la
  app no lee `.xls` (lo rechaza con un mensaje; `TableFile.formats`). La nota de Google no dice "protegida
  con los estándares de Google" (los datos no están en Google). El nombre se escribe **Hoymoni**. El tono de
  piel tiene 5 opciones, las que existen. Se mantiene "Continuar sin cuenta" (decisión del usuario en D56).
- **Firebase**: sin `firebase_options.dart` ni FlutterFire CLI. En Android, Firebase se configura con
  `google-services.json` (fuera del repositorio, que es público); ese archivo y el plugin de Gradle son la
  configuración oficial para Android, ya probada en el teléfono. `firebase_options.dart` solo haría falta para
  web/escritorio y llevaría las claves al repositorio.

## D58 — Auditoría de rendimiento en el teléfono
Primera medición en un teléfono real (Redmi Note 13 Pro, Android 16, 120 Hz: 8,3 ms por cuadro), en modo
*profile*, con 9.000 movimientos (5 años de uso intenso) y sin el árbol de accesibilidad (como sin TalkBack).

- **Resultado**: inicio listo en ~230 ms; pestañas Movimientos ~40 ms, Datos ~90 ms, Informes ~90 ms; al
  deslizar, menos del 1 % de los cuadros pasan de 8,3 ms. Registrar 9.000 movimientos de una vez: 1,2 s.
  Apertura en frío de la release: ~0,7 s; memoria ~150 MB. APK 23,8 MB (motor 11 MB, código 10,5 MB; el de
  Hoymoni 1,4 MB; recursos 0,2 MB): nada que recortar.
- **Tema construido una sola vez**: `AppTheme.light()`/`dark()` creaban un `ThemeData` nuevo en cada cambio
  del perfil, y dos temas iguales no son `==`. `MaterialApp` animaba entonces un cambio de tema de 200 ms
  reconstruyendo toda la app en cada cuadro (al terminar el recorrido, guardar el avatar o el nombre).
- **Figuras del avatar preparadas antes**: el paso del avatar del recorrido armaba 4 figuras voxel en el
  primer cuadro de su deslizamiento (58 ms). Se calculan en el paso de la cuenta, cuando terminó de aparecer
  (`AvatarEditor.prewarm`). Peor cuadro del paso: 7-9 ms. No se usó la cola `scheduleTask(Priority.idle)` de
  Flutter: con animaciones en curso nunca se vacía y colgaba las pruebas.
- **Inicio aparece con un fundido después de armarse** (`EnterFade`, ruta de las pestañas sin transición):
  su primer cuadro cuesta 30-45 ms y caía en plena transición. Ahora ocurre con Inicio invisible; los
  cuadros del fundido toman menos de 2 ms. Solo aplica al llegar desde fuera de las pestañas (recorrido,
  cuenta); cambiar de pestaña o abrir subpantallas no cambia.
- **Sin cambiar**: la primera vez que se dibuja cada tamaño de letra el motor arma su atlas de glifos
  (10-20 ms en la GPU); es del motor de Flutter.
- **Dependencias**: actualizaciones menores aplicadas (go_router, local_auth_android, material_ui…).
  `archive` 4 cambia su API y es la librería de las copias: queda para una etapa propia. El aviso de
  "Built-in Kotlin" viene solo de `cryptography_flutter`, ya en su última versión; no se quita porque hace
  rápido el cifrado de las copias (600 000 iteraciones nativas).
- **Medición segura**: `integration_test/perf_test.dart` + `test_driver/perf_driver.dart`, y con
  `HOYMONI_PERF=1` Gradle compila la app como `com.hoymoni.app.perf` sin Firebase. La primera vez se corrió
  `flutter drive` sin el APK ya compilado y desinstaló la app real con sus datos (la herramienta calculó el
  identificador sin el sufijo). Por eso el procedimiento de DESARROLLO.md compila antes, verifica el
  identificador y pasa `--use-application-binary`.
- **Crear la base de datos es todo o nada**: al medir la apertura se cerró la app a la fuerza justo en su
  primer arranque; quedaron tablas e índices sin datos y con la versión en 0. Al reabrir, `createAll`
  chocaba con los índices existentes y la app se quedaba cargando para siempre. Ahora `onCreate` corre en
  una transacción que también marca la versión, y borra antes lo que haya dejado una creación interrumpida
  (seguro: con versión 0 la base nunca se abrió ni tuvo datos). Prueba en
  `test/data/database_creation_test.dart`, que reproduce el estado exacto del teléfono.

## D59 — Arranque que no se queda cargando y recordatorio de copia
Preparación para publicar: dos riesgos de perder o no poder ver los datos.

- **Error de la base visible de inmediato**: Riverpod 3 reintenta en silencio un provider que falla (cada vez
  más espaciado); con la base dañada, la pantalla de error tardaba ~40 s y la app parecía cargar para siempre.
  `profileProvider` (del que depende el arranque) va sin reintentos (`retry: noRetry`): un error de la base
  local no se arregla esperando. La pantalla explica que los datos siguen en el teléfono, advierte no borrar
  los datos de la app sin copia, ofrece **Reintentar** (vuelve a abrir la base) y deja el detalle técnico
  plegado. Restaurar una copia desde esa pantalla queda pendiente: el flujo actual guarda antes una copia
  de los datos actuales, y con la base sin abrir no se puede.
- **Recordatorio de copia en Inicio** (`BackupReminder`, en `lib/domain/backup/`): los datos viven solo en el
  teléfono. Sin movimientos, nunca; sin ninguna copia, desde 10 movimientos (antes estorbaría al empezar);
  con copia, cuando tiene 7 días o más (30 hasta D66). "Más tarde" lo oculta 7 días. La fecha de la última copia y la del
  aplazamiento van en el almacenamiento seguro (no en la base: no viajan en las copias ni se restauran).
  Restaurar no cuenta como copia.

## D60 — Eliminar la cuenta y borrar todos los datos
Lo exige Google Play a las apps que crean cuentas (Hoymoni crea una en Firebase al entrar con Google), y es
lo justo: la persona decide cuándo sus datos dejan de existir. Ajustes › Privacidad y seguridad (D73).

- **Borrar todos mis datos** (siempre visible): deja la app como recién instalada. Borra la base de datos (y
  sus `-wal`, `-shm`, `-journal` y restos de una restauración), los comprobantes, las copias automáticas y la
  copia dejada para guardar fuera (`LocalDataEraser`, solo las rutas de `AppPaths`); el almacenamiento seguro
  completo (PIN, huella, forma de entrar, fechas de copia); cancela los recordatorios y cierra la sesión de
  Google. **No** elimina la cuenta de Google ni las copias que la persona guardó en Drive u otra carpeta.
- **Eliminar mi cuenta** (solo si entró con Google): primero elimina la cuenta en Firebase (necesita
  internet; si Firebase pide una entrada reciente, abre la ventana de Google para confirmar) y quita el
  permiso dado a Hoymoni en Google; luego borra todo lo anterior. **Si eliminar la cuenta falla, no se
  borra nada** y se dice por qué (sin conexión, eligió otra cuenta…).
- **Confirmación fuerte**: hay que escribir BORRAR; el diálogo ofrece "Hacer copia primero" y recuerda que
  las copias guardadas fuera permiten recuperar los datos.
- **Mismo mecanismo que restaurar** (D45): se suspende y cierra la base, se borran los archivos y se
  reanuda; se crea una base nueva y la app vuelve al recorrido inicial (que incluye elegir la cuenta).
- La página web para pedir la eliminación sin la app instalada y el respaldo de Android en la nube: ver D73.

## D61 — Recurrentes: reactivar, esenciales y flexibles, totales
- **Reactivar**: la lista desactivaba las reglas en pausa o terminadas (`ListTile.enabled`), así que no se
  podían abrir y la pausa no tenía vuelta atrás. Ahora se ven atenuadas pero se abren; el editor de una
  regla pausada muestra "En pausa" con el botón **Reactivar** (además del botón ▶ de abajo).
- **Esencial / flexible** en la regla (`recurring_rules.priority`, esquema v8). Columna con valor por
  defecto `essential`: las reglas existentes quedan esenciales, que es lo prudente (sobrestima lo
  obligatorio en lugar de esconderlo). Solo aplica a gastos: un ingreso o una transferencia no es un gasto
  que se pueda recortar.
- **Totales como equivalente mensual**, no la suma cruda: sumar un semanal con un anual no significa nada.
  Se suma el costo anual exacto (entero) y se divide entre 12 una vez por grupo; el total general se
  calcula sumando las dos cifras redondeadas, para que cuadre a la vista.
- **Cuotas de manejo en Recurrentes sin duplicarlas**: no se convierten en reglas (habría dos fuentes que
  cobran lo mismo). Se leen de la tarjeta y se muestran en su propia sección dentro de Recurrentes, siempre
  esenciales; tocarlas abre la tarjeta, donde se configuran. El apartado de la tarjeta no cambia.
- Lo que no se hace: si alguien crea además una regla manual con la misma cuota de manejo, la app no la
  detecta como duplicada (no hay forma segura de saber que es "la misma"); la sección de cuotas lo hace
  visible.

## D62 — Rediseño de la interfaz: blanco y grises, isla, transiciones y ruleta
Pedido del usuario tras probar la app. **Solo visual**: no cambia datos, cálculos ni estructura (única excepción:
tocar la dona del inicio). Reemplaza la paleta clara de D50 y los colores de gráfico de D43.
- **Zonas protegidas** (bloqueo, teclados del PIN en Ajustes, presentación de marca, bienvenida, cuenta de
  Google, recorrido y logo): deben verse exactamente como antes. Como comparten el tema global, usan una copia
  literal del tema anterior (`frozen_theme.dart`: `FrozenTheme`, `FrozenPage`, `FrozenRoute`). **No "limpiar" esa
  copia**: sus cremas son a propósito. Se comprobó comparando píxel a píxel 38 capturas antes y después.
- **Paleta clara**: fondo blanco, tarjetas gris claro, chips/buscador/campos en gris translúcido (`veil`), texto
  gris oscuro. Los verdes no cambian. El modo oscuro conserva su paleta.
- **Barra inferior en isla** (`FloatingNavBar`): el contenido pasa por debajo, así que las listas llevan el
  margen de `pageInsets(context, …)`. Las hojas y menús se abren en el navegador raíz para quedar encima.
- **Transiciones**: pestañas con fundido y 6 % de desplazamiento; pantallas, hojas, diálogos y calendarios con
  `soft_transitions.dart`. Todas respetan "quitar animaciones". Usar `showSoftSheet`, `showSoftDialog`,
  `showSoftDatePicker` y `showSoftDateRangePicker` en lugar de las de Material.
- **Conteo y flecha solo en la tarjeta verde**, una vez por apertura (`homeEntranceProvider`) y cuando termina
  la presentación de marca (`introShowingProvider`, lo único que se tocó en `lock_screen.dart`). El conteo es
  de presentación: el valor final es siempre el `Money` exacto del dominio.
- **Informes en verde y rojo** por decisión del usuario, sabiendo que D43 los evitaba porque con daltonismo
  rojo-verde se distinguen mal: se compensa con leyenda, orden fijo de las barras, cifras y tabla de datos.
  Los gráficos de varias categorías usan tonos de un solo color.
- **Ruleta de gastos** (`spending_wheel.dart`): tocar la dona del inicio la abre encima, en vez de ir a Informes.
  Gira con inercia y siempre se detiene centrada en una porción. Las mismas porciones de la dona (3 + "Otros").
- `cupertino_ui` pasa a dependencia directa (ya venía con `material_ui`) para la transición de pantallas.

## D63 — Identidad propia de cuentas y tarjetas, sin marcas de terceros
Cada cuenta y tarjeta tiene un círculo con iniciales (o un ícono genérico) y un color de la app. Nunca logos,
ni formas, tipografías o colores exactos de una marca: no hay licencia, y Google Play retira apps que sugieren
una afiliación que no existe. Los nombres de las entidades y franquicias van solo como texto.
- **Punto de partida**: el pedido suponía que la app ya mostraba logos, pero no tenía ninguno. Fue una
  función nueva, no una limpieza.
- **Catálogo y detección** (`lib/domain/institutions/`): constante en el código y Dart puro, sin paquetes.
  Solo corre en los formularios (300 ms después de escribir) y en la migración; las listas leen lo guardado.
- **Detección prudente**: los errores de escritura solo se corrigen desde 5 letras (con 4, "David" parecía
  "davi") y las palabras corrientes ("popular", "dale", "bogota") preguntan en vez de suponer. La elección a
  mano siempre gana, y lo que el usuario ya había escrito en "Banco o entidad" cuenta como elegido a mano.
- **Nu y PayPal sin iniciales**: "NU" y "PP" son sus propios logos; usan el ícono genérico.
- **Colores** (`look_palette.dart`): seis de los doce propuestos no llegaban a 4,5:1 con texto blanco y se
  oscurecieron. Hay una prueba de contraste. La banda decorativa se aleja del color del texto por lo mismo.
- **Esquema v9**: columnas en `accounts`, en una sola transacción; no toca nombres ni saldos. Las copias
  antiguas pasan por la misma migración al restaurarse.
- **Modo demo** (`lib/main_demo.dart`): otro punto de entrada, con entidades ficticias y todo en memoria. La
  app publicada sale de `main.dart`, que no lo importa (hay una prueba).
- **No se hizo**: la cuenta "destacada" (no existía y competía con la tarjeta verde). La "G" de Google se
  queda en el inicio de sesión; el ícono de Drive pasó a uno genérico.

## D64 — Marca nueva: moneda, animación de entrada y bloqueo estilo iPhone
Logo, ícono y animación entregados por el usuario. **Solo Android por ahora** (decisión suya): iOS conserva el
ícono y el arranque anteriores. El recorrido inicial no se tocó; muestra la moneda porque usa el mismo
`assets/brand/logo.png`.
- **Dependencia nueva: `lottie`** (3.3.0, la última compatible con las demás). La moneda va en PNG sacado del
  SVG para no sumar otra.
- **Arranque → animación sin salto:** el arranque nativo muestra la moneda a 149 dp sobre `#000F01` y la
  animación empieza igual. Flutter no pinta su primer cuadro hasta tener la animación cargada. Android 12+
  estira el ícono a 288 dp; `drawable-v31/splash_coin.xml` lo compensa.
- **No se usa `BoxFit.cover`:** en pantallas 20:9 cortaba la "H" y la "I" de HOYMONI. `BrandIntro.scaleFor`
  ajusta el ancho y el fondo sigue del mismo color arriba y abajo.
- **Solo al abrir:** antes se repetía tras cada PIN o huella (D55); 2,2 s cada vez cansarían. La huella espera
  a que termine, para no aparecer encima. Si la app ya cargó, sale al completarse el logo (cuadro 118).
- **Bloqueo:** siempre oscuro, con `LockPad` propio. `PinPad` queda solo para Ajustes. La lógica (PIN,
  intentos, esperas, huella) es la de D46. Al desbloquear se desvanece en 200 ms; al bloquear aparece al
  instante. El correo sale solo si se entró con Google y viene de la sesión ya cargada.
- **Textos:** el título es "Ingresa tu código"; lo demás sigue diciendo PIN, como Ajustes.
- **Barra de estado:** esas pantallas ponen los íconos en claro, así que `LockGate` los devuelve a los de la app.

## D65 — Avatares 3D, PIN unificado y recorrido a color
Pedido del usuario, con 4 personajes hechos por él en Blender (`.glb`, 290 KB en total).
- **Avatares 3D sin motor ni dependencia.** Un motor 3D sumaba varios MB y compilación nativa. Los modelos son
  solo bloques rectos: `GlbReader` los lee y `AvatarModel` quita las caras tapadas y las ordena una sola vez
  en un árbol (BSP); `Avatar3d` lo recorre y dibuja con un `drawVertices` (440 a 1.180 caras). Los colores
  cambian al instante porque se aplican al dibujar, por nombre de material. Límite aceptado: sin sombras suaves.
- **Reemplazan a los voxel (D52)**, cuyo código se borró. Sin cambio de esquema: la clave pasa a
  `avatar:2:<personaje>:<piel>:<cabello>:<ojos>` y las de antes se leen y pasan al más parecido (Moño → chica
  crespa; castaño claro → castaño); emojis y desconocidas, al de por defecto.
- **Busto en el perfil y cuerpo completo en el recorrido**: mismo modelo, distinto encuadre; las imágenes PNG
  de la carpeta no hicieron falta.
- **PIN**: crear, confirmar, verificar y cambiar usan el teclado del bloqueo (`LockPad` dentro de `PinEntry`),
  blanco en modo claro y oscuro en oscuro (el bloqueo sigue siempre oscuro). Se borraron `PinPad` y el tema
  congelado (`FrozenTheme`, D62): ya no queda nada beige.
- **Recorrido**: mismos 10 pasos y textos. Un solo avatar pasa de un paso a otro siguiendo el dedo; fondos en
  degradado que se mezclan (`OnboardingPalette`, texto blanco ≥ 4,5:1), paralaje y reacciones. Se puede
  deslizar, pero sin elegir la cuenta el recorrido termina en ese paso (`itemCount` del `PageView`). Con
  "quitar animaciones" todo queda quieto. El movimiento en reposo se apaga en las pruebas (`idleMotionProvider`).
- **Ícono en iOS**: la moneda reemplazó al logo anterior, el último lugar donde quedaba (sin compilar).

## D66 — Captura de gastos por SMS y Google Wallet
Pedido del usuario, en 7 fases; diseño y estado en [CAPTURA.md](CAPTURA.md).
- **Nada se registra solo:** lo detectado espera en una bandeja propia y solo al confirmarlo toca un saldo.
- **El texto del mensaje no se guarda.** Si no se leyó bien queda un fragmento tapado (sin saldos ni números
  largos), que se borra al confirmar o descartar. La tabla no va cifrada porque la base tampoco lo está.
- **Un retiro y el pago de una tarjeta no son gastos**, aunque la lista de palabras del pedido los incluía: por
  las reglas de la app, contarlos como gasto duplicaría lo gastado. Son tipos aparte.
- **SMS personales y publicidad se ignoran:** sin una plantilla, un SMS solo se lee si parece de un banco.
- **Esquema v10 con todas las tablas de la captura de una vez**, para no migrar en cada fase.
- **Las sugerencias no se guardan**: se calculan al mostrar, así un pendiente mejora solo cuando el usuario
  pone los 4 dígitos de una cuenta o enseña un comercio.
- **Con la app cerrada, Dart arranca sin pantalla** para leer cada mensaje. La alternativa era dejarlo escrito
  hasta abrir la app, pero el texto no se puede guardar.
- **El permiso de SMS no va en la app normal**, ni apagado: solo con declararlo, Google Play exige aprobarlo.
- **Un cobro se parece a un recurrente sobre todo por el nombre.** Comparar solo importe y fecha preguntaría por
  cada compra parecida. Si el nombre es otro, se exige casi el mismo importe y día.
- **Al vincularlo se usa la cuenta del mensaje**, no la del recurrente: es la que de verdad pagó.
- **Pegar también es la vía de iOS**, que no deja leer SMS ni notificaciones.
- **Los avisos de la captura son nativos** (Kotlin), no del plugin de los recordatorios: "Confirmar" debe
  funcionar con la app cerrada y con un solo dueño de la base de datos a la vez.
- **"Confirmar" desde el aviso pide desbloquear** y vuelve a revisar el movimiento: registra plata.
- **La copia se recuerda cada semana** (domingo 7:00 p. m., se puede cambiar), repetida por Android para que
  sobreviva a reinicios. La tarjeta de Inicio baja de 30 a 7 días y el mismo interruptor apaga las dos.
- **Un interruptor general** (el de siempre, `notificationsEnabled`) y uno por clase de aviso.
- **La bienvenida va después de "Organiza y analiza tus gastos"**, no al final: ahí el avatar y los colores
  alternan con los vecinos, sin tocar los demás pasos. "Omitir" sigue llevando al PIN.
- **La novedad se anota como vista antes de mostrarla**: más vale que se pierda una vez a que salga siempre.
- **Una plantilla enseñada no guarda el mensaje**, solo las palabras de alrededor, y se prueba antes de guardarla.
  Va antes que las demás: si el usuario la enseñó es porque las otras no servían.
- **Las plantillas nuevas se bajan del propio repositorio**, sin servidor que mantener y sin enviar nada. Un archivo
  con un solo error se rechaza entero.
- **A la IA del teléfono solo se le cree lo que está en el mensaje**, y nunca da confianza alta: se inventa cosas y
  aquí hay plata. Su sugerencia de categoría no se guarda, para que no parezca una regla del usuario.
- **Se le quitó la telemetría a ML Kit** en el manifiesto: nada de la captura habla con Google.
- **Se mantiene Android 7** aunque la librería pida 8: es una ayuda para muy pocos teléfonos.
- **Violeta propio** (`CaptureColors`) y "Google Wallet" solo como texto, sin su logo.

## D67 — Divisas con tasa a mano e intereses en las cuotas
Pedido del usuario: elegir la moneda al registrar, con la tasa editable; cuotas a tasa cero o con tasa desde un mes
y una nota; y que las tasas queden guardadas para elegirlas después o borrarlas. Todo sin internet.
- **"Módulo de créditos" = compras a cuotas con tarjeta de crédito.** Los préstamos de banco no existen como módulo.
- **El saldo sigue en la moneda de la cuenta.** La alternativa, partidas en varias monedas por cuenta, rompía los
  saldos derivados. El movimiento guarda importe original, moneda y tasa.
- **El movimiento copia su tasa** en vez de apuntar al historial: así se puede borrar una tasa sin alterar nada.
- **La tasa se lee siempre igual** ("1 USD = $4.100"): nadie piensa en "1 COP = US$0,000244", y con enteros en
  millonésimas esa cifra perdería precisión.
- **Se puede escribir la tasa o el total**: al usuario le llega el cobro en pesos, no la tasa del banco.
- **Los intereses son un estimado fuera de la deuda.** Sumarlos desde la compra inflaría la deuda y los contaría
  dos veces al registrar el cargo del extracto. Se vuelven gasto al pagar, con el valor corregido a mano.
- **Tasa mensual y efectiva anual**: los extractos colombianos muestran las dos.
- **Las condiciones se editan con cuotas pagadas**, a diferencia del importe: no cambian el capital.
- **Las columnas nuevas de la exportación van al final**: la importación reconoce los encabezados por la palabra
  que contienen y toma el primero; antes habrían suplantado a "Importe" o "Moneda".

## D68 — Préstamos y cuotas en Recurrentes
Pedido del usuario: préstamos de libre inversión, y que ellos y las compras a cuotas salgan en Recurrentes, cada uno
esencial o flexible. Plan aprobado en tres fases: (1) cuotas en Recurrentes, (2) préstamos, (3) préstamos en
Recurrentes, avisos, abonos a capital e informes. Sin UVR ni tasa variable: su saldo depende de datos que la app no
puede conocer sin internet.
- **Las cuotas no son reglas:** se derivan de la compra, como las cuotas de manejo (D61). Copiarlas a reglas las
  registraría dos veces.
- **Suman a "Compromisos al mes", no al gasto.** El recuadro lo explica abajo, porque el mismo total mezcla gastos
  nuevos con compras ya contadas.
- **Esenciales por defecto:** son deudas, pero el usuario decide.
- **Se paga desde la tarjeta**, no desde Recurrentes: un pago suele cubrir varias cuotas a la vez.
- **Un préstamo es una cuenta de deuda**, como las tarjetas: así suma solo en lo que se debe, en la evolución de la deuda
  y en las copias, y su saldo no puede descuadrarse.
- **La cuota no es un gasto completo.** Contarla entera inflaría el gasto del mes: el capital es dinero que ya se había
  recibido prestado (y lo que se compró con él ya contó). Gasto son los intereses y el seguro.
- **El plan de pagos se calcula, no se guarda:** si se corrige una cuota o se concilia, se ajusta solo.
- **Un abono que baja la cuota guarda la cuota nueva en el propio abono**, no en las condiciones: al eliminarlo, todo vuelve
  a como estaba sin tener que recordar nada.
- **El total de cuotas se recalcula solo si hubo abonos.** Sin ellos siempre se muestra el plazo del contrato, aunque la
  cuota del banco no coincida exactamente con la calculada.
- **Los préstamos no son reglas recurrentes**, por lo mismo que las compras a cuotas: se registrarían dos veces.
- **Se dejaron listas en v13 las columnas de la fase 3** (esencial o flexible, abonos) para no migrar dos veces.

## D69 — La captura avisa cuando el teléfono la detiene
Un cobro no se detectó: tras instalar una versión, MIUI no dejó que Android volviera a conectar el servicio, y la app
decía "encendida" porque solo miraba el permiso.
- **Reconectar al abrir la app, y avisar igual si el Autoinicio está apagado.** Reconectar solo sirve hasta la próxima
  vez que el teléfono cierre la app; callarlo repetiría el problema.
- **El ajuste lo cambia el usuario.** Android no deja que una app se lo conceda; el botón lo lleva hasta ahí.
- **Se lee un permiso interno de MIUI** (no hay forma pública). Si falla no se avisa de más.
- **No se lee la bandeja de SMS para recuperar lo perdido**: pide un permiso que Google Play restringe. Solo se miran
  los avisos que sigan a la vista.

## D70 — Sin saldo no se gasta
Pedido del usuario: avisar "saldo insuficiente" en vez de dejar cuentas en negativo, con una restricción en la base de datos.
- **No hay un `CHECK` de "mayor o igual a cero":** los gastos se guardan con signo menos y lo que se debe es un saldo
  negativo. Prohibir los negativos impediría registrar cualquier gasto.
- **Tampoco un disparador de SQLite:** revisa fila por fila, y editar o importar pasa por estados intermedios en negativo
  que al final quedan bien. Los rechazaría sin motivo.
- **Se revisa al final de la transacción** (`guardFunds`): si algo quedó corto, la base de datos deshace todo. Cubre
  cualquier pantalla, porque todas escriben por ahí.
- **Lo que ya estaba en negativo se puede arreglar:** bloquear también los ingresos lo impediría.
- **El cupo de las tarjetas de crédito no se limita:** la app solo avisa cuando se supera, como antes.

## D71 — Widget "Gastos de hoy"
El usuario propuso dos widgets con lista desplazable y un avatar que reaccionara al tocarlo; aceptó uno solo, más simple.
- **Uno que cambia de tamaño** (desde D82, dos aparte): en 4×2, el total, los 3 últimos gastos y el avatar de cuerpo completo; en 2×2, la cabeza y
  el total. El avatar saluda si aún no hay gastos hoy.
- **Solo muestra.** Tocarlo abre la app igual que su ícono, así que pasa por el PIN.
- **Nativo en Kotlin, sin paquetes:** Dart le deja escrito qué mostrar (`TodayWidgetContent`) por el canal
  `finanzas/widget`. El lado nativo no sabe de dinero ni abre la base de datos.
- **El ojo también oculta sus cifras:** la pantalla de inicio se ve sin desbloquear la app.
- **Lo guardado va por fecha** (hoy y los 6 días siguientes): a medianoche cambia de día sin abrir la app.
- **Medianoche con 10 minutos de margen:** la hora exacta exige un permiso especial.
- **El avatar son imágenes** hechas con el mismo dibujo de la app, porque un widget no puede mostrar 3D. Se rehacen al
  cambiarlo; mientras tanto, un personaje genérico.
- **Qué cuenta como gasto:** lo mismo que en Informes. Lo devuelto resta de su gasto y las monedas no se mezclan.
- **Claro u oscuro según el teléfono,** no según el tema elegido en la app: así funcionan los widgets.
- Sus datos quedan en la carpeta privada y fuera del respaldo de Android.

## D72 — Permisos con explicación
Primera fase de la preparación para Google Play (permisos, privacidad, iOS).
- **Una sola hoja antes del diálogo del sistema:** para qué, qué no hace y qué pasa si no se acepta. Solo "Continuar"
  acepta; "Ahora no", tocar afuera o volver atrás no. No se cierra sola. Reemplaza la pantalla propia de la captura.
- **Todos los textos en `permission_texts.dart`**, para revisarlos juntos y repetirlos igual en iOS.
- **Abrir la app nunca pide nada.** Las notificaciones se ofrecen **una vez**, al crear algo que se puede recordar
  (recurrente, tarjeta, préstamo o presupuesto) o al encender la captura. Después, solo si el usuario las busca.
- **La captura se enciende cuando ya tiene el permiso**, no antes, y cada vez que se enciende se vuelve a explicar.
  Su texto es la divulgación que exige Google Play: dice que lee los avisos también con la app cerrada.
- **Android no dice si el permiso quedó negado para siempre.** Se recuerda que ya se preguntó y, si tampoco deja repetir,
  se lleva a los ajustes. Cerrar el diálogo sin responder cuenta igual; los ajustes sirven en los dos casos.
- **Se quitó `READ_GSERVICES`**, que traía reCAPTCHA dentro de Firebase y no hace falta para entrar con Google.
- **Sin alarmas exactas,** a propósito: los recordatorios pueden llegar unos minutos tarde.

## D73 — Política de privacidad, autorización y eliminación de cuenta
Segunda fase de la preparación para Google Play, según la Ley 1581 de 2012 y el Decreto 1377 de 2013.
- **Un solo texto** (`privacy_policy.dart`): la app lo muestra sin internet y `tool/legal_pages.dart` hace con él las
  páginas de `legal/`. Una prueba falla si dejan de coincidir. Los datos del responsable van en
  `legal_info.dart` y son públicos: el usuario autorizó publicarlos.
- **La casilla empieza sin marcar y vale para todos**, también sin cuenta: la app guarda igual datos personales. "Omitir"
  tampoco la salta.
- **Se guardan la versión y la fecha** en el almacenamiento seguro, como prueba de la autorización. No viajan en las copias.
  Al cerrar sesión se borran: quien entre después debe autorizar.
- **Si cambia la versión**, una pantalla muestra qué cambió y pide aceptarla. Quien no acepte no sigue, pero puede hacer una
  copia o borrar sus datos: no se le quita lo suyo.
- **Eliminar pide el PIN**, si hay, además de escribir BORRAR. También se borran los archivos temporales. Las dos opciones
  de borrado pasan a "Privacidad y seguridad".
- **Sin respaldo de Android en la nube** (cambia D46): los datos no salen del teléfono sin que la persona lo pida. Sigue el
  traspaso directo a un teléfono nuevo, sin el PIN. Lo que ya se había subido se borra en Google One.
- **El correo va tapado en el bloqueo** (`an•••@ejemplo.com`): se ve sin desbloquear.
- **La política da el porqué de cada permiso,** uno por uno y con los mismos nombres de la pantalla Permisos (lo comprueba
  una prueba). Incluye el Autoinicio de Xiaomi, que no es un permiso de Android pero la persona lo ve como uno.
- **Se dice que los mensajes personales se revisan y se descartan,** no que se "ignoran": para saber si son un pago hay que
  mirarlos. También que el widget y los avisos se ven sin el PIN, y que lo exportado no va cifrado.

## D74 — iPhone preparado, sin compilar
Tercera fase de la preparación para publicar. No hay Mac, así que solo se dejan los archivos.
- **Los textos de permisos salen de `permission_texts.dart`** y se copian en `Info.plist`; una prueba comprueba que sean
  iguales. Se agregó el de guardar en fotos: sin él, "Guardar imagen" al compartir un comprobante cierra la app.
- **`PrivacyInfo.xcprivacy` declara solo la cuenta de Google,** lo único que sale del teléfono, y el acceso de SQLite a
  sus archivos. Las librerías traen el suyo.
- **La pantalla Permisos cambia en iPhone:** allá la cámara sí se pide y la captura no existe. La política también lo dice.
- **No se agregó código en Swift:** sin compilarlo no hay cómo saber si funciona. Lo que falta, y las tres decisiones
  pendientes (Google, "Ahora no" e iCloud), están en [guia-app-store.md](guia-app-store.md).

## D75 — Periodo de prueba antes de publicar
El usuario prefirió usar la app unos días y dejar la publicación para el final ([LANZAMIENTO.md](LANZAMIENTO.md)).
- **Las páginas legales se publicaron ya** (GitHub Pages): no estorban la prueba y Google Play pide las direcciones.
- **La llave de firma se crea al final.** Cambiarla obliga a desinstalar la app del teléfono; hacerlo en plena prueba
  arriesgaría los datos sin ganar nada.
- **La copia automática en Drive se aplaza**, aunque es lo más recomendable antes de lanzar: hoy los datos solo están en el
  teléfono y Firebase solo identifica a la persona. Frente a guardar todo en Firebase, Drive deja los datos en la cuenta de
  cada quien, sin costo y sin volver al usuario responsable de las finanzas de otros.

## D76 — SMS por el permiso oficial y correcciones para Google Play
Cambia D66 y D72. Pedido por el usuario el 19-dic-2026.
- **Los SMS se leen con `RECEIVE_SMS` y `READ_SMS`**, la excepción de Google para administrar dinero con SMS. Leer las
  notificaciones de la app de mensajes era un rodeo: se quitó y el código lo impide. Hay una sola versión de la app.
- **Las notificaciones quedan para Google Wallet y las apps de bancos** que la persona elija; ninguna viene marcada. Los
  demás chats (WhatsApp y otros) también están bloqueados.
- **`READ_SMS` solo se usa al importar los últimos 90 días**, si la persona lo pide. No abre mensajes de números de teléfono.
- **Al actualizar, los SMS quedan apagados** hasta aceptar el aviso nuevo: el permiso anterior no los cubría. Se invita una
  sola vez. Lo ya capturado se conserva.
- **Un solo filtro antes de todas las capas** (`BankSignal`): antes una plantilla podía leer un mensaje personal. Si el
  remitente es un número de teléfono, se exige una señal más fuerte.
- **Lo eliminado se borra del todo a los 30 días** (`DeletedPurge`), con sus comprobantes, y SQLite escribe ceros encima
  (`secure_delete`). Se prefirió al borrado inmediato para no perder "Deshacer". Los saldos no cambian: lo eliminado ya no
  contaba.
- **Firebase no arranca con la app**, solo al usar la cuenta de Google.
- **Sin servicio en primer plano:** un SMS se termina de leer con WorkManager, que no recibe ni guarda el texto.
- **iPhone:** las finanzas quedan fuera de la copia de iCloud y el archivo de privacidad declara tres funciones. Cambia D74,
  que no tocaba Swift: **escrito pero no compilado ni probado**.

## D77 — Copias automáticas en Google Drive
Reemplaza el plan de D75.
- **Carpeta oculta (`drive.appdata`) y no una visible (`drive.file`):** es el permiso más pequeño y nadie borra la copia por
  error. La contra: si la persona borra los datos ocultos de la app en Drive, pierde las copias; por eso sigue la manual.
- **La contraseña no se guarda.** Se guarda la clave que sale de ella, en el almacén seguro del teléfono, para poder cifrar
  sin preguntar. Cada archivo lleva su propio número aleatorio (nonce), así que repetir la clave es seguro.
- **Sin la contraseña no se restaura en otro teléfono**, y se dice antes de activar.
- **Semanal por defecto, solo con Wi-Fi y sin batería baja.** La frecuencia y el Wi-Fi se pueden cambiar.
- **Se borra una copia vieja solo cuando la nueva quedó arriba y completa** (se compara su huella). Quedan 5 por cuenta de
  Drive.
- **Una app sin movimientos no sube nada:** así una instalación nueva no reemplaza las copias buenas.
- **Se avisa a la tercera falla**, o enseguida si hace falta la persona (permiso quitado, Drive lleno).
- **Desactivar siempre quita el acceso** a Drive; borrar las copias se pregunta.
- **Al borrar los datos, si no se pueden borrar las copias de Drive que se pidieron, no se borra nada:** la persona lo sabe y
  puede intentarlo de nuevo o desmarcar la casilla.
- **Sin librerías de Drive:** `google_sign_in` da el permiso y `HttpClient` sube el archivo.

## D78 — Captura: consejos de seguridad, repetidos y segundo plano
Pedido por el usuario el 19-dic-2026. Ajusta D66 y D76, sin cambiar permisos ni política.
- **Un consejo no es un código.** Antes bastaba la palabra "clave" para descartar, y se perdían compras reales. Ahora hace falta un
  código de 4 a 8 dígitos cerca, o que pidan verificar. Ante la duda se descarta: por eso "código de autorización 004512" en una
  compra también cae.
- **Los pagos rechazados se siguen descartando:** no movieron dinero.
- **Solo se unen fuentes distintas**, en menos de 10 minutos y con los mismos 4 dígitos; entonces el comercio no cuenta, porque el
  banco suele usar la razón social. Si falta un dígito sí cuenta: unir de más perdería un gasto sin avisar.
- **RCS y WhatsApp no se leen:** la pantalla lo dice y ofrece pegar o compartir.
- **La batería se explica, no se pide el permiso**, que Google Play restringe.

## D79 — Política 1.2: qué queda en el teléfono y cómo se protege
Pedido por el usuario el 19-dic-2026. Se comparó la política con el código: no sale nada nuevo del teléfono, pero faltaba decir
algunas cosas.
- **Las copias antes de restaurar** (las últimas 3) van sin contraseña en la carpeta privada. Cifrarlas obligaría a pedir una
  contraseña justo al restaurar; no salen del teléfono y "Borrar todos mis datos" las borra.
- **Una copia guarda lo que había ese día:** lo eliminado puede seguir dentro de ella después de los 30 días. Se dice en vez de
  reescribir copias viejas, que las dañaría como respaldo.
- **La base de datos no lleva cifrado propio** (D46): depende del cifrado y el bloqueo del teléfono. Antes solo lo decían los
  documentos técnicos.
- **También se dice:** los archivos temporales al exportar, el traspaso directo entre teléfonos Android, lo que la app recuerda de
  los comercios, y que mira la marca y el ahorro de batería (D78) sin guardarlos ni enviarlos.
- **Sube la versión**, así que la app vuelve a pedir la autorización: cambia lo que la persona sabe al aceptar.
- Una prueba compara las cantidades del texto (3 copias, 30 días) con las del código.

## D80 — Tipografía, gráficos de Informes y barras de vidrio
Pedido por el usuario el 20-dic-2026 con una especificación propia. **Solo visual:** no cambian textos, navegación, cálculos ni el
verde de la marca.
- **Plus Jakarta Sans en toda la app**, desde `AppTheme` (`app_typography.dart`): títulos 800, importes 700 u 800 con números del
  mismo ancho, textos 500, botones y etiquetas 600. La licencia (OFL) sale en la lista de licencias.
- **Sin el paquete `google_fonts`**, aunque la especificación lo nombraba: descarga la letra de internet al abrir, y la app funciona
  sin conexión y no avisa a nadie. Además crea una familia por grosor, y los `copyWith(fontWeight: …)` saldrían con negrita falsa.
  Van los mismos archivos de Google Fonts en `assets/fonts/` (320 KB).
- **Los gráficos tienen su propia paleta** (`ReportChartColors`), solo para Informes. Reemplaza los colores de gráfico de D43 y D62.
  El usuario dio los del modo claro; los del oscuro se derivaron.
- **El verde de las cifras (`#1DB53C`) no llega a 4,5:1** sobre blanco ni sobre su pastel. Se usa porque lo eligió el usuario: el
  importe exacto está siempre al lado en tinta normal. El selector y el valor destacado llevan un tono más oscuro que sí llega. La
  prueba de contraste exceptúa solo esos porcentajes y variaciones, en modo claro.
- **El riel de una barra es el total:** 50 % llena la mitad. Antes la barra era proporcional a la mayor.
- **Cifras sobre las barras:** en dos renglones si no caben en uno; con más de 6 meses que no caben, solo las del mes elegido.
- **Curva monótona** en las líneas: es suave, pero nunca dibuja un saldo mayor o menor que los reales.
- **Barra superior de vidrio** (`GlassAppBar`) en todas las pantallas. Las listas son `PageListView`: reservan la franja tapada como
  fija, para que un campo con el foco o lo que señale el lector de pantalla no quede detrás. El buscador y los filtros van en
  `header`, sobre el mismo vidrio. Arriba del todo no hay desenfoque, así que no cuesta nada.
- **Un solo desenfoque para las dos barras** (20-dic-2026): en las pestañas, la barra de arriba y la isla de abajo van en un
  `BackdropGroup` (en el shell) con `BackdropFilter.grouped`. Lo de detrás se toma una vez y se difumina junto: el aspecto es el
  mismo y deslizar cuesta menos (dibujo por cuadro en el teléfono: Inicio 8,5 → 7,7 ms, Movimientos 8,4 → 6,1 ms). Fuera de las
  pestañas no hay grupo y cada barra difumina sola.
- **Tarjetas de Informes más livianas** (20-dic-2026): medido quitando una cosa a la vez, lo que pesaba no eran los gráficos
  (degradados y brillo del punto, casi nada) sino la tarjeta: su sombra difuminada y el recorte de sus esquinas. Ahora la sombra
  se difumina una sola vez como imagen (`CachedShadow`, fuera del hilo de la pantalla) y se estira a la medida de cada tarjeta;
  una prueba la compara píxel a píxel con el `BoxShadow` (diferencia máxima 1 de 255). El recorte se quitó: el contenido va con
  margen y nunca llega a las esquinas. Informes pasó de 11,8 a 8,8 ms por cuadro, sin cambiar cómo se ve.

## D81 — Dos momentos del avatar
El usuario quiso que el avatar tuviera más presencia sin robarle protagonismo a la app, y eligió solo estos dos.
- **Se asoma en Inicio** por detrás de la primera tarjeta cuando hay movimientos detectados, saluda y lo dice en un globo que
  lleva a la bandeja (`HomeGreeting`). El globo nunca muestra importes. Sin nada por revisar, el inicio es el de siempre.
- **Saluda una vez por cada detección nueva** y se queda quieto. Lo que ya se vio en la bandeja no se anuncia. No se guarda qué
  se anunció: al abrir la app de nuevo, vuelve a saludar si algo sigue pendiente.
- **Celebra al vaciar la bandeja** (`InboxClearedAvatar`), confirmando o descartando. "Borrar lo no confirmado" no cuenta.
- **No aparece** al registrar cada gasto (cansaría), en Informes (mandan las cifras) ni con errores o presupuestos pasados
  (parecería un regaño).
- **Mismos gestos del recorrido** (`AvatarMove`, antes dentro de `onboarding_hero`): sin modelos ni archivos nuevos. Solo se
  dibuja mientras se mueve. Con "quitar animaciones" aparece quieto, y el lector de pantalla lee el globo, no el avatar.
- De paso, un título de barra que no cabe se achica hasta el 78 % antes de cortarse: con la letra de D80, "Movimientos
  detectados" salía cortado.

## D82 — Dos widgets: largo y cuadrado
El usuario vio la cara pixelada al achicar el widget y, a veces, el avatar sin el brazo que saluda. Propuso dos estilos aparte.
- **La causa no era el tamaño sino el dibujo.** Las imágenes se hacían con la tarjeta gráfica (`Picture.toImage`) y en su
  teléfono cada una salía con bloques de otra: se comprobó comparando por zonas una captura con las poses originales. En el
  emulador no pasa.
- **Ahora se calculan píxel por píxel** (`AvatarRaster`), sin la tarjeta gráfica y aparte, para no frenar la pantalla. Sale igual
  en todos los teléfonos y con los bordes suaves. La figura es la misma de la app (`AvatarPainter.mesh`).
- **Con cabello largo el brazo quedaba tapado:** esos dos personajes saludan girados hacia el otro lado.
- **Dos widgets:** el largo (4×2), como antes, que ya no se achica hasta quedar cuadrado; y el cuadrado (2×2, tamaño fijo), con
  el total y el avatar asomado desde abajo en vez de la cabeza suelta. También saluda si aún no hay gastos hoy.
- **Los ya puestos siguen ahí.** El largo es el mismo de D71; uno que se había achicado se ve como el cuadrado.

## D83 — Emojis propios de Hoymoni
El usuario entregó 87 dibujos (SVG) para que los emojis se vean igual en Android y en iPhone. Pidió usarlos por ahora tal como están.
- **Se sigue guardando el emoji de siempre** en la categoría; `HoymoniEmoji` solo decide con qué dibujo se muestra. Sin cambio de
  esquema: las categorías que ya existen, las copias de seguridad y la importación siguen igual.
- **Lo que no está en el paquete se ve con el emoji del teléfono**, y se puede seguir escribiendo cualquiera. Un emoji compuesto o
  con tono de piel no se parte.
- **Las notificaciones usan el emoji del teléfono**: solo admiten texto.
- **Imágenes WebP, no SVG en la app.** El paquete que lee SVG necesita un compilador incompatible con las versiones del proyecto, y
  su modo normal pinta con la tarjeta gráfica, lo que falló en el Xiaomi (D82). `tool/emoji_images.dart` las genera (1 MB en total).
- **Un borde muy fino**, gris en claro y crema en oscuro, separa del fondo los dibujos negros y los blancos. No cambia el dibujo.
  Dentro de un texto, el juego se elige por el color de la letra: los avisos de abajo van al revés que el tema.
- **También en movimientos y cuentas:** transferencias, pagos de tarjeta, préstamos y las cuentas sin iniciales. Los íconos de
  menús y botones no cambian: toman el color del tema y dicen qué está activo.
- **Las tarjetas usan la azul, no `tarjeta_credito`:** los dos círculos de esa recuerdan el logo de una franquicia (D63).
- **El lector de pantalla lee el nombre**, no el dibujo.

## D84 — Comprobantes: más tipos, en todos los movimientos, y copias en dos partes
El usuario aprobó la propuesta el 20-dic-2026, con sus ajustes.
- **Fotos, PDF, Word, Excel, TXT, XML y ZIP**, hasta 10 MB cada uno. La factura electrónica llega en ZIP o XML. El tipo sale de la
  terminación del nombre, porque el teléfono muchas veces no lo sabe. **Un ZIP nunca se descomprime aquí**: solo se guarda y se abre
  con otra app.
- **El lado nativo elige, copia y comprime** (canal `finanzas/attachments`): así un archivo grande nunca pasa por la memoria de
  Flutter ni frena la pantalla. El selector de fotos del sistema y el de archivos no piden permisos.
- **La sección va justo debajo de la descripción**, con texto en los botones, en todos los tipos de movimiento. Al crear, los
  archivos esperan en una carpeta temporal y se guardan junto con el movimiento (`recordWith`): todo o nada.
- **Si Android cierra la app con la cámara abierta**, la foto no se pierde: se anota antes de abrirla y al volver queda en su
  movimiento o, si era nuevo, se ofrece registrarlo con ella.
- **Repetidos** solo dentro del mismo movimiento, comparando el contenido al momento. No se guarda una huella: no hizo falta cambiar
  el esquema.
- **Los PDF se ven dentro de la app** con lo que trae el sistema (PdfRenderer, PDFKit), sin paquetes nuevos. Uno con contraseña se
  abre con otra app.
- **Miniaturas de 320 px en la caché**, fuera de las copias: se rehacen solas y después de restaurar.
- **Ajustes › Comprobantes y almacenamiento:** por mes del movimiento, en dos pestañas. Los de movimientos eliminados van aparte,
  para poder liberar ese espacio sin esperar los 30 días.
- **Limpieza diaria** de lo que no es de ningún movimiento, con 24 horas de gracia. También cubre los préstamos y deudas que se
  borran completos.
- **Copias en dos partes en Drive:** los datos en cada copia; los comprobantes aparte, cifrados con la misma clave y subidos una
  sola vez. Antes cada copia volvía a subir todas las fotos, hasta 5 veces. Su nombre lleva un identificador al azar y la marca de
  la clave: con otra contraseña se suben de nuevo.
- **Un comprobante sale de Drive** cuando no lo usa ninguna de las 5 copias. Qué usa cada copia se anota en el teléfono, porque no se
  puede leer sin abrirla. Si no se sabe (otro teléfono), no se borra nada hasta que se renueven las copias.
- **Los datos primero:** si los comprobantes no caben en Drive o se corta internet, la copia de los datos se guarda igual y la
  pantalla dice cuántos faltan. Con la app cerrada hay unos 6 minutos: lo que falte sigue en el reintento.
- **Al restaurar de Drive** también van primero los datos. Los comprobantes se bajan después, sin bloquear la app, y siguen donde
  iban si se corta internet o se cierra. La clave se guarda en el almacén seguro solo mientras falten.
- **Restaurar una copia sin comprobantes no borra los del teléfono** que sean de sus movimientos. Al deshacer por un error, vuelven a
  su sitio.
- **De las 3 copias antes de restaurar**, solo la más nueva lleva los comprobantes.
- **Formato 2 de la copia**, solo si algún comprobante va por fuera: una versión anterior de la app la rechaza en vez de
  restaurarla sin avisar. Las copias de antes se siguen abriendo.
- iPhone tiene su código escrito, sin probar: falta una Mac.

## D85 — Próxima fecha de los recurrentes
Error reportado por el usuario el 20-dic-2026: una regla mensual desde el 1 de diciembre tenía su próximo cobro en mayo.
- **Causa:** al cambiar el inicio o la frecuencia, la próxima fecha nunca podía ser anterior a la que ya estaba. Una regla que
  pasó por una fecha lejana se quedaba en ella.
- **Ahora** la decide una sola función, `RecurrenceRules.nextAfterSave`: la primera del calendario nuevo desde hoy, sin repetir lo
  ya registrado. El editor la muestra antes de guardar.
- **Las reglas que ya estaban mal se corrigen solas** al abrir la app (`repairedNext`): ninguna puede ir más allá de la siguiente a
  la primera desde hoy.
- **Volver automática una regla no registra las fechas pasadas.** Registrarlas crearía de golpe gastos viejos que quizá ya se
  anotaron a mano. El editor avisa que, si falta alguno, hay que agregarlo.
- **Lo automático que vence hoy se registra al guardar**, sin esperar a abrir la app otra vez.
- **Al salir de la app se reprograman enseguida los avisos pendientes de actualizar**: antes podía llegar el de confirmar una regla
  que ya era automática.
- Sigue sin haber registro con la app cerrada (D27): al abrirla, el movimiento queda con su fecha.

## D86 — Agregar un pago recurrente al calendario
Pedido por el usuario el 20-dic-2026.
- **Dónde:** en el editor de un recurrente de **gasto** activo, el botón "Agregar al calendario" abre una hoja con el evento y
  "Abrir calendario". Ingresos y transferencias no lo tienen; préstamos y cuotas de manejo quedan para después.
- **Sin permisos de calendario.** La app no lee ni escribe el calendario: abre la app de calendario del teléfono con el evento
  lleno y la persona decide si lo guarda. Android: `ACTION_INSERT` con `CalendarContract` (`CalendarChannel.kt`), con el
  `<queries>` para saber si hay una app de calendario; si no hay, la hoja lo dice. iPhone: `EKEventEditViewController`, que desde
  iOS 17 no pide permiso; en iOS 15 y 16 el botón no aparece (el mínimo sigue en iOS 15). Sin paquetes nuevos: `add_2_calendar`
  pediría permiso en iOS.
- **El evento** (`CalendarEvents.forRule`, en el dominio): "Pago: <nombre>", de todo el día, en la fecha del próximo pago, que se
  repite con la frecuencia de la regla y termina en su fecha final. El monto solo si la persona activa "Incluir monto en el
  evento", apagado cada vez que se abre la hoja (no se guarda). Nunca cuentas, tarjetas ni bancos.
- **Pagos del 29, 30 o 31:** la app los pasa al último día en los meses más cortos (D61). Eso se escribe
  `BYMONTHDAY=28..31;BYSETPOS=-1`, pero el calendario de Xiaomi lo muestra como "cada mes el 28, 29, 30, 31" (probado en el
  Xiaomi el 20-dic-2026). Por decisión del usuario, `CalendarEvents.monthEndRepeats` está en `false`: si algún mes de la regla
  es más corto, el evento va una sola vez y la hoja avisa que se puede repetir desde el calendario. Si los demás meses tienen
  ese día (p. ej. cada 6 meses desde el 31 de enero), se repite normal.
- **El día va siempre escrito** (`BYDAY` en las semanales, `BYMONTHDAY` en las mensuales, `BYMONTH` y `BYMONTHDAY` en las
  anuales): sin él, el calendario de Xiaomi muestra "cada mes el primer domingo". La fecha final (`UNTIL` sin hora) la entiende
  bien.
- **Va a Google Calendar si está instalado**, aunque otra app de calendario sea la predeterminada (en el Xiaomi lo es la de
  Xiaomi): el usuario quiere sus recordatorios ahí. `CalendarChannel.kt` pone el paquete `com.google.android.calendar` en el
  intent; si no está, usa la app de calendario que haya. No pide permisos ni `QUERY_ALL_PACKAGES`: el `<queries>` del INSERT ya
  deja ver Google Calendar. Probado en el Xiaomi el 20-dic-2026: abre "Pago: Gym", todo el día, el 1 ene 2027, "Se repite
  todos los meses", en "Mi calendario" de la cuenta; al tocar la X, Google Calendar queda en su vista del mes y "atrás" vuelve a
  Hoymoni sin PIN. En Google Calendar el evento del 31 con `BYSETPOS` se ve como "Se repite todos los meses" (no se guardó para
  ver los meses cortos); `monthEndRepeats` sigue en `false` porque los teléfonos sin Google Calendar usan otra app.
- Sin modo automático por ahora.
- **Política 1.4:** sección "Recordatorios en el calendario" y "calendario" entre lo que la app no pide.

## D87 — Exportar los movimientos a Google Sheets
Pedido por el usuario el 20-dic-2026, el segundo de cuatro cambios.
- **Dónde:** Ajustes › Copias y almacenamiento › "Google Sheets". Apagada de fábrica. Antes de la primera exportación sale un
  aviso (`PermissionTexts.sheetsExport`): qué se envía, a dónde y que Hoymoni no tiene servidores. Hasta aceptarlo no se pide
  el permiso ni se envía nada.
- **Permiso `drive.file`** (solo los archivos que crea la app), con el mismo cliente de Google de las copias
  (`GoogleDriveAccess(scope:)`). Nunca `drive`, `drive.readonly` ni `spreadsheets`: la API de Sheets acepta `drive.file`
  para los archivos de la app. Una prueba revisa que en el código solo estén `drive.appdata` y `drive.file`.
- **Carpeta visible "Hoymoni" en Mi unidad con la hoja "Hoymoni" adentro**, aparte de las copias (que siguen en la carpeta
  oculta, D77). La app guarda los dos ID en el almacén seguro y nunca busca otros archivos. Si la hoja ya no está (borrada o
  en la papelera), lo dice y ofrece crear otra en la misma carpeta, si sigue.
- **Pestañas:** "Movimientos" (las 13 columnas de la exportación a Excel, en el mismo orden, para poder bajarla e importarla),
  "Resumen" y "Léeme". En cada exportación se limpian y se reescriben solo esas tres; las pestañas de la persona no se tocan.
  Una hoja recién creada trae una pestaña vacía, que se quita solo en la primera exportación.
- **Formato de "Movimientos":** encabezado fijo y en negrita, filtros, fechas como fecha (`dd/mm/yyyy`), montos con el formato
  de la moneda de cada fila, columnas ajustadas, filas alternadas y tipo e importe en verde (ingresos) o rojo (gastos). Todo
  es formato: los valores son los mismos del Excel.
- **"Resumen" con fórmulas** (`SUMPRODUCT` sobre "Movimientos"), por mes y por categoría, **cada moneda por separado**: nunca
  suma pesos con dólares. Gastos = gasto, cargo de tarjeta y gasto compartido, menos devoluciones; transferencias, pagos de
  tarjeta, préstamos, cuotas de préstamo y ajustes no cuentan. El gasto compartido va por el total pagado (la hoja no sabe
  cuál fue la parte de la persona) y la cuota de préstamo no cuenta, aunque sus intereses sí son gasto en la app: por eso los
  totales pueden diferir de Informes en esos casos. "Léeme" lo explica. Colores de marca (`AppPalette`).
- **Textos nunca como fórmulas:** todo texto va como `stringValue`; una descripción o un SMS que empiece con "=" queda como
  texto. Las únicas fórmulas son las del resumen, y las arma la app.
- **Cada semana, en segundo plano** (`SheetsExportWorker.kt`, `sheetsMain`, canal `finanzas/sheets`): una tarea de WorkManager
  propia, no encadenada con las copias. La primera se programa para el día de la próxima copia, si están activas
  (`SheetsExportRules.firstDelay`), y después lleva el mismo ritmo semanal; con las mismas condiciones (Wi-Fi si las copias lo
  piden, batería no baja). Si cambia el horario de las copias, la hoja se vuelve a alinear. Android elige la hora. Si una
  falla o está apagada, la otra sigue igual. "Exportar ahora" sigue a mano.
- **Desconectar:** olvida la hoja y deja de exportar; la hoja y la carpeta se quedan en Drive. Google da un solo permiso por
  app: con las copias activas no se quita el acceso (se avisa); sin ellas, se quita. Al revés igual: desactivar las copias no
  quita el acceso si la hoja sigue conectada. Borrar todos los datos la desconecta, sin borrarla.
- **Errores:** sin conexión, permiso vencido o quitado, hoja borrada, Drive lleno o la API de Sheets apagada en Google Cloud,
  cada uno con su mensaje. A la tercera falla seguida, o enseguida si hace falta la persona, un aviso del teléfono. A los
  registros solo va el tipo de error, nunca datos de la hoja.
- **Política 1.5:** sección "Exportación a Google Sheets (opcional)" con cada columna, la carpeta, la actualización semanal y
  el Uso Limitado; y los arreglos en propósitos, con quién se comparte, permisos, protección, conservación, borrado e iPhone.
  Una prueba revisa que la política y el aviso nombren cada columna que se envía.
- **Google Cloud:** activar la API de Sheets y agregar `drive.file` a la pantalla de consentimiento
  ([pasos](google-cloud-oauth.md)); hecho el 21-dic-2026. Solo Android, como las copias.
- **Pantallas al día:** la tarea en segundo plano guarda su resultado desde otro motor, así que Copias de seguridad y Google
  Sheets releen su estado al abrirse y al volver a la app, si no hay nada en curso (antes mostraban la copia anterior hasta
  reiniciar la app; venía de D77).

## D88 — Compartir una deuda, un gasto compartido o un movimiento
Pedido por el usuario el 21-dic-2026, el tercero de cuatro cambios.
- **Qué se comparte, y nada más:** una deuda (persona, concepto, monto original, abonado, abonos con fecha y monto, saldo
  pendiente), un gasto compartido (concepto, fecha, número de personas, total y la parte de cada una, la mía primero como
  "Yo"), un movimiento (tipo, concepto, categoría, fecha y monto), una compra a cuotas (concepto, categoría, fecha y valor
  de la compra, cuotas pagadas "3 de 12", cuotas que faltan, próxima cuota con su interés y lo que falta por pagar; nunca
  la tarjeta ni la tasa) o un préstamo de un banco (concepto, monto prestado, valor de la cuota, cuotas pagadas y las que
  faltan, próxima cuota con su valor y fecha y saldo pendiente; nunca el banco ni la tasa). Las dos últimas, pedidas por el
  usuario el mismo día. **Con intereses** (pedido por el usuario al probarlo): se agrega "Intereses que faltan: unos $X
  (estimado)" y la última fila pasa a "Capital que falta", porque el saldo es solo capital y sin esa fila se leería como
  todo lo que se debe. A tasa cero queda "Falta por pagar" / "Saldo pendiente" sin la fila de intereses.
- **Modelo con solo esos campos** (`lib/domain/sharing/share_summary.dart`): `ShareRules.ofTransaction` y `ofDebt` copian
  los campos permitidos; el texto y la imagen salen de `ShareSummary.content`, nunca del movimiento ni de la deuda. Así no
  pueden llevar saldos, cuentas, bancos, tarjetas (ni sus últimos dígitos), otra moneda ni el texto de un SMS. Un ajuste no
  se comparte (habla del saldo de una cuenta). Pruebas en `test/domain/share_summary_test.dart` con un movimiento que tiene
  todo eso.
- **Dónde:** "Compartir" en el menú de un movimiento (mantener presionado; si es una compra a cuotas, sale con sus cuotas),
  en el ícono del gasto compartido abierto (lo guardado, no lo que se está editando), en cada deuda de la pantalla de la
  persona, en cada compra a cuotas del detalle de la tarjeta y en la barra del detalle de un préstamo.
- **Leer del repositorio, no de un proveedor:** las cuotas de la compra y los abonos de la deuda se piden al repositorio
  (`watchPlans().first`, `watchTransactions().first`). Riverpod 3 pausa un proveedor que ninguna pantalla mira, y
  `ref.read(proveedor.future)` se quedaba esperando.
- **Vista previa obligatoria** (`SharePreviewPage`): lo que se ve es lo que se envía. Imagen o texto; ocultar el concepto y
  los nombres (sin nombres, "Persona 1", "Persona 2"…). Los comprobantes del movimiento aparecen sin marcar; solo van los que
  se marcan, tal como están.
- **Imagen "Resumen Hoymoni":** logo, degradado verde y letra de la marca, siempre en claro y con el texto a tamaño fijo, y
  la leyenda "Generado con Hoymoni · No es un comprobante de pago". Colores en `ShareCardPalette`. No imita a ningún banco
  ni billetera (nada de "transacción exitosa" ni sellos).
- **Archivo temporal:** la imagen y las copias de comprobantes van a `compartir/resumen` en la caché de la app y se borran
  al compartir otro resumen y al abrir la app; lo que quede, con la limpieza diaria (D84). No se borra apenas se cierra la
  hoja de compartir porque la app que la recibe puede leerla un momento después.
- **Sin permisos nuevos ni registros del contenido:** `share_plus`, que ya estaba.
- **Política 1.6:** punto "Compartir" en "Con quién se comparten". Dice que Hoymoni **no agrega** saldos, bancos ni datos
  de tarjetas, y no "nunca incluye": un comprobante que la persona marque va tal cual, con lo que tenga (pedido del usuario,
  para que la política sea exacta).
- La vista previa se abre en el navegador de la sección y no en el principal: allí chocarían las animaciones de los botones
  flotantes de todas las secciones.

## D89 — Accesos directos a "Agregar gasto"
Pedido por el usuario el 21-dic-2026, el cuarto de cuatro cambios. Él pidió el paquete `quick_actions`; se aprobó la
alternativa sin paquete, con menos piezas y una sola entrada.
- **Atajos al mantener presionado el ícono:** "Agregar gasto" y "Agregar ingreso". En Android se crean desde el código al
  abrir la app (`AppShortcuts.kt`, `ShortcutManagerCompat`, desde la API 25; antes no aparece nada). No van en
  `shortcuts.xml` porque Android abre los atajos fijos con `CLEAR_TASK` y reiniciaría la app. En iPhone, fijos en
  `Info.plist` (`UIApplicationShortcutItems`, íconos SF Symbols) y recibidos por `ShortcutChannel` en
  `AppDelegate.swift` como delegado de la escena de Flutter (`addSceneDelegate`); no en `SceneDelegate`, que
  reemplazaría el método de Flutter que prepara la ventana. Escrito pero no compilado ni probado.
- **Mosaico de los ajustes rápidos (Android):** `AddExpenseTile.kt`, solo "Agregar gasto". Android 14+ con
  `startActivityAndCollapse(PendingIntent)` inmutable; antes, con el Intent. Con el teléfono bloqueado, `unlockAndRun`.
  Ajustes › Accesos directos lo ofrece con `requestAddTileService` (Android 13+); antes, o si el teléfono no lo permite,
  explica cómo agregarlo a mano.
- **Una sola entrada:** todos abren `MainActivity` con la acción `AGREGAR_GASTO` o `AGREGAR_INGRESO` (con
  `SINGLE_TOP | CLEAR_TOP`, sin reiniciar la app). Dart la pide por el canal `finanzas/shortcuts` y abre
  `showTransactionEditor` desde `AppShell._readShortcut`.
- **Seguridad:**
  - El acceso no trae datos: solo `expense` o `income` (`ShortcutAction.parse`). Los extras que otra app ponga en el
    Intent no se leen. Otra app puede abrir Hoymoni en el registro, como puede abrirla sin más, pero no llenarlo.
  - No se registra un esquema `hoymoni://`: ninguna página ni app abre la app por un enlace.
  - El registro se abre solo con la app a la vista, después de la entrada y del PIN o la huella. Al volver, primero decide el
    bloqueo. Sin el recorrido inicial terminado, el acceso se descarta.
  - Volver desde "recientes" no repite el acceso. Con un panel abierto no se abre otro encima: el acceso se descarta.
  - Ni los atajos ni el mosaico muestran montos ni saldos. Solo el sistema puede conectarse al mosaico
    (`BIND_QUICK_SETTINGS_TILE`). No hay permisos nuevos y la política no cambia.
- **Una sola copia de la app:** después de forzar el cierre, "recientes" conserva la tarea vieja (sin la app viva) y un
  acceso abre otra; al tocar la vieja quedaban dos `MainActivity` en el mismo proceso, cada una con su base abierta y sus
  tareas diarias (visto en el Xiaomi). `MainActivity.removeOtherTasks` quita al arrancar las demás tareas de la app. Sin la
  app viva, la tarea no informa `baseActivity`: se reconoce por su `baseIntent`.
- **Probado en el Xiaomi (HyperOS):** atajos con la app cerrada, en segundo plano (mismo proceso) y desde "recientes" (no se
  repite); mosaico ofrecido desde Ajustes ("Añadir recuadro" del sistema), tocado con la app abierta y con el registro ya
  abierto (no abre otro).
- **iOS 18:** queda un TODO en `ShortcutChannel` para un control del Centro de control (necesita una Mac).

## D90 — Pantalla propia de cada cuenta

Pedido por el usuario el 21-dic-2026: al tocar una cuenta en Cuentas (p. ej. Bancolombia) solo se abría el editor. Ahora
las cuentas de dinero (banco, ahorro, billetera, efectivo…) abren `AccountDetailPage` en `/inicio/cuentas/:id`; las
tarjetas de crédito y los préstamos siguen con la suya.

- **Arriba**, la cuenta sobre su color (D63): nombre, tipo, moneda, el saldo en grande y "Conciliada: …".
- **Este mes: "Entró" y "Salió"** (opción C, elegida por el usuario). Suman las partidas de la cuenta, así que cuadran
  con su saldo: saldo al empezar el mes + entró − salió = saldo al terminarlo (lo comprueba una prueba). Incluyen
  transferencias, pagos de tarjeta, cuotas completas y ajustes.
- **Debajo, "De eso, ingresos $X · gastos $Y"**, con las reglas de Informes (`ReportRules`, sin copiarlas): un gasto
  compartido cuenta solo mi parte, una cuota de préstamo solo intereses y seguro, y una devolución resta. Se descartó
  mostrar solo ingresos y gastos (no explica por qué cambió el saldo) y solo entró/salió (no dice cuánto fue gasto).
- Gasto, Ingreso y Transferir con la cuenta ya elegida; una cuenta archivada se ve, sin esos botones.
- Las tarjetas débito, dibujadas con el color de la cuenta (`CreditCardFace` con `kindLabel: 'Débito'`). Tocar una
  muestra solo sus movimientos; tocarla otra vez quita el filtro; mantenerla presionada la edita.
- Movimientos por mes con filtros Todos / Entradas / Salidas, de 40 en 40. Con una tarjeta elegida, el título dice
  "Movimientos de Débito Bancolombia ••1234" y ofrece "Ver todos" (idea del usuario), para no confundirlos con los de la cuenta.
- Dentro de la cuenta, una transferencia o un pago se muestran con signo según la cuenta (−$50.000 si salió, +$1.000 si
  entró), sin color, porque no son ingreso ni gasto. En las demás listas siguen sin signo.
- Cada tarjeta débito es un nodo propio para TalkBack, sin el título de la sección.
- Regla en `lib/domain/accounts/account_flow.dart` (`AccountFlowRules`), con pruebas. Usa los movimientos ya
  cargados: sin consultas, tablas ni permisos nuevos, y la política no cambia. Una dirección con una tarjeta de crédito o
  una cuenta inexistente muestra "La cuenta no existe.".
- Las cifras del mes no se convierten: solo cuentan las partidas en la moneda de la cuenta.

## D91 — Presupuestos con el aspecto de Informes
Pedido por el usuario el 22-dic-2026: que las barras de "Presupuestos del mes" se vean como las de Informes y que esa parte
deslice tan liviana como Informes.
- **La barra es `ReportBar`** en Inicio, en Presupuestos y en Informes: gruesa, redondeada y con degradado sobre su riel.
  Verde mientras va bien, roja al acercarse al límite (80 %) o pasarlo, como ya hacía Informes. El texto del porcentaje
  usa el mismo rojo; antes, al 80 %, era naranja.
- **La tarjeta es la de Informes** (`ChartCard`): su fondo y su sombra suave. Hace falta para que el riel se vea: el gris
  del riel casi no se distingue sobre el gris de las demás tarjetas de Inicio.
- **Liviana, como Informes (D80):** la sombra va ya difuminada como imagen (`CachedShadow`) y la tarjeta no recorta su
  contenido. Antes cada tarjeta de presupuesto se recortaba en cada cuadro. El destello al tocar sí se recorta a las
  esquinas, pero solo mientras dura.
- **En Inicio, toda la tarjeta es un solo botón** que lleva a Presupuestos, como antes cada fila. En Presupuestos, cada
  tarjeta abre su editor.
- Los colores de `ReportChartColors` siguen siendo solo de los gráficos: el verde de la marca, en el resto de la app, no
  cambia. Sin cambios en la base, los cálculos ni los permisos.

## D92 — Sugerencias y versión en Ajustes
Pedido por el usuario el 22-dic-2026: un lugar para recibir sugerencias y, al final de Ajustes, debajo del aviso legal,
solo "Versión 1.0.0", sin nada más.
- **Sale de la app instalada**, no escrita a mano: en Android, `versionName` del paquete; en iOS,
  `CFBundleShortVersionString`. Las dos vienen de `version:` en pubspec.yaml. Va por el canal `finanzas/security`
  (`appVersion`), sin dependencias nuevas. iOS sin compilar (necesita una Mac).
- **Hasta publicar en Google Play, la versión es 1.0.0** (lo decidió el usuario): los cambios de la prueba no la suben.
- Solo el número visible, sin el número de compilación. Si el teléfono no la da, la fila no aparece.
- **Sugerencias con un Google Forms del usuario** ("Envíanos tus sugerencias", en Acerca de): no pide nombre ni correo
  y se responde sin iniciar sesión (revisado el 22-dic-2026). La app solo abre el enlace completo de `docs.google.com`
  (`LegalInfo.suggestionsForm`), fijo y sin datos de la persona, por el mismo camino que la hoja de Sheets (solo https
  de docs.google.com). Sin navegador, lo dice. Sin dependencias ni permisos nuevos.
- **Política 1.7:** Google Forms en "Con quién se comparten": Hoymoni no le pasa datos y solo recibe lo que la persona
  escribe. Páginas rehechas con `tool/legal_pages.dart`.
- **Reseñas, pendiente:** "Califica Hoymoni" abre la ficha de Google Play y se agrega al publicar, cuando esa ficha
  exista. No se usa la ventana de reseña dentro de la app: Google decide cuándo sale y no permite ponerla tras un botón.

## D93 — Más monedas y tasas de referencia automáticas
Pedido por el usuario el 22-dic-2026 (primera de tres entregas: D93 monedas y tasas, D94 bandera en Inicio, D95 recorrido
inicial de siete pantallas). Amplía D67 sin reemplazarlo.
- **28 monedas:** COP, USD y EUR primero; luego Latinoamérica, Canadá y Europa, cada una con bandera (emoji del
  teléfono). CLP, PYG y HUF se muestran sin decimales; CLP y PYG se guardan en unidades enteras.
- **Orden fijo para las parejas de tasas** (`Currencies._strength`, de la más débil a la más fuerte): los movimientos
  guardan solo la tasa y su moneda original, y la pareja se deduce con ese orden; cambiarlo invertiría tasas ya
  guardadas. Una prueba lo fija (COP < USD < EUR).
- **Fuente: Frankfurter v2** (`api.frankfurter.dev`): gratis, uso comercial permitido, sin clave ni cuotas, y con la
  tasa de cada banco central (en Colombia, la TRM del Banco de la República). Se prefiere el banco central del país;
  si no hay (GTQ, PAB, CHF), el promedio. Son de referencia: se publican una o pocas veces al día.
- **Qué sale del teléfono:** una petición https igual para todas las personas (`base=USD` y los códigos del catálogo),
  sin agente de usuario, sin redirecciones, con 15 s de espera y respuesta de 512 KB como máximo. Se valida todo: base
  USD, monedas del catálogo, fechas y números (sin `double` al guardar: se leen como texto). Una respuesta dañada no
  borra las guardadas.
- **Cuándo:** al abrir la app, aparte de las demás tareas; una vez al día si salió bien, y sin reintentar antes de 6 horas
  si falló. Sin internet se usan las guardadas, y si no hay, las manuales como antes. "Actualizar" a mano en Ajustes ›
  Tasas guardadas, con el interruptor para apagarlas (encendidas por defecto). Apagadas, no se piden ni se muestran.
- **Las manuales siguen igual:** el campo de la tasa propone la de referencia, y si no hay, la última usada; nunca
  reemplaza lo escrito. Al guardar el movimiento se guarda la tasa usada, como en D67. La de referencia se marca con
  su fecha y su fuente, y se dice que no es la del banco.
- **Selector de monedas** (`showCurrencyPicker`) con bandera, buscador sin tildes y grupos por región; se usa en el
  importe, las cuentas, las tarjetas, los presupuestos, la moneda principal y las tasas guardadas (antes, una lista de
  todas las parejas, que con 28 monedas serían 378).
- **Base v15:** `reference_rates` (caché), `user_profile.auto_exchange_rates` y las monedas nuevas con
  `INSERT OR IGNORE`. Las pruebas nunca salen a internet (`OfflineRatesSource` en `securityOverrides`).
- **Política 1.8:** Frankfurter en "Con quién se comparten" y en el permiso de Internet. Sin permisos nuevos.

## D94 — Bandera y código de la moneda principal en Inicio
Pedido por el usuario el 22-dic-2026 (segunda de tres entregas; "lo considero importante").
- **Píldora "🇨🇴 COP"** en la barra de Inicio, entre el nombre y la campana; el logo, la campana y el perfil no se
  mueven. Colores del tema (`surfaceContainerHigh`), 48 de alto para tocarla.
- **Al tocarla** se abre el selector de D93 ("Moneda principal"), con la nota de qué cambia: la moneda que se propone
  al registrar y la de los totales de Inicio. Ningún movimiento cambia, así que no pide confirmación: se deshace
  eligiendo la anterior. Ajustes › Moneda principal usa el mismo selector y la misma nota.
- **Lector de pantalla:** "Moneda principal: Peso colombiano"; la bandera no se lee.
- **Letra grande:** la píldora crece como máximo un 30 % (como los íconos de la barra); con la letra al doble, el
  logo y el nombre siguen cabiendo.

## D95 — Recorrido inicial de siete pantallas con configuración
Pedido por el usuario el 22-dic-2026 (tercera de tres entregas). Reemplaza el orden de D57/D65 (11 pasos) sin quitar
contenido; el avatar, los fondos de color, los puntos y Atrás/Siguiente siguen igual.
- **Siete pasos, el máximo pedido:** 1) Bienvenida, 2) Cuenta de Google, 3) Perfil (avatar y "¿Cómo te llamamos?",
  opcional: vacío, el primer nombre de Google), 4) Monedas, 5) Cuentas y saldos, 6) Preferencias, 7) PIN.
- **Nada se perdió:** los seis pasos que solo mostraban la app pasan a secciones desplegables de la bienvenida
  (incluidos los formatos de Excel, que salen de `TableFile.formats`); la captura de SMS (D66) pasa a Preferencias,
  con el mismo "Activar" y las mismas explicaciones del permiso.
- **Monedas:** tarjetas COP, USD y EUR (y la principal si es otra), "Ver las 28 monedas" con el selector de D93 y el
  interruptor de tasas automáticas. Elegir cambia la moneda principal y la del "Efectivo" que trae la app solo si sigue
  sin usarse (en cero); si tiene movimientos, el repositorio lo impide y conserva su moneda.
- **Cuentas:** aviso fijo "Hoymoni no se conecta con tu banco ni ve tus datos bancarios…"; se crean y editan con los
  mismos editores de cuentas y tarjetas (solo nombre, entidad y, si quiere, los últimos 4 dígitos).
- **Preferencias:** captura de SMS, recordatorios (con el permiso de notificaciones de siempre), copias (solo
  explica: se activan en Ajustes) y apariencia, cada una en su sección desplegable.
- **Omitir:** antes de la configuración lleva a Monedas (si falta la cuenta, la deja "sin cuenta", como antes); dentro de
  ella pasa al paso siguiente. Lo elegido se guarda al momento, así que omitir no deja nada a medias. Cada paso dice
  dónde completarlo después.
- **"Termina de configurar" en Inicio** (`SetupProgress.needsAccounts`): sale mientras solo exista el Efectivo en cero
  y no haya movimientos ni tarjetas, con "Agregar una cuenta". Se va solo en cuanto hay saldo, una cuenta o un movimiento.
- Sin cambios en la base, en los permisos ni en la política de privacidad.

## D96 — Bancos según el país y llave Bre-B
Pedido por el usuario el 22-dic-2026: sugerir los bancos más conocidos de cada país sin quitar "Otra entidad", con
entidades pequeñas como el Fondo Nacional del Ahorro, y anotar la llave Bre-B en las cuentas.
- **El país sale de la moneda principal** (`homeCountryProvider`, `Countries.forCurrency`: USD → Estados Unidos, EUR →
  España; se puede cambiar en el chip del selector). Sin ajuste ni columna nuevos.
- **35 países** (`country.dart`) y unos 290 bancos y billeteras de fuera (`institution_catalog.dart`), con su país; los
  colombianos e internacionales siguen en `institution.dart`. Colombia suma FNA, GNB Sudameris, Itaú, Pichincha,
  Serfinanza, Finandina, Bancoomeva, Bancamía, Banco W, Mundo Mujer, Mibanco, Coopcentral, Confiar, Ualá y Powwi.
  Scotiabank Colpatria y DAVIbank son alias de Davivienda (integrados en 2026). Sin logos: solo texto, iniciales y color.
- **El reconocimiento por nombre mira el país** (`detectInstitution(country:)`): "Banco Popular" es otro banco en
  República Dominicana. El selector busca en todos los países cuando se escribe ("Otros países").
- **Los SMS siguen igual:** `BankSignal` solo busca Colombia y las internacionales (`Institutions.forMessages`), para
  no confundir remitentes con bancos de otros países.
- **Llave Bre-B** (`PaymentKey`, v16): opcional, en bancos y billeteras en COP. Tipos celular, documento, correo y
  alfanumérica (@); se valida y limpia al guardar. En el editor va plegada; en la pantalla de la cuenta se ve a medias
  (últimos 4, o inicial y dominio del correo), con "Ver" y "Copiar". Solo sirve para recibir dinero; se guarda en el
  teléfono y en las copias cifradas, no se lee de los SMS ni sale en `ShareSummary`. Política 1.9.

## D97 — El avatar presenta "Movimientos detectados" en Inicio
Pedido por el usuario el 22-dic-2026: después del recorrido, que el avatar salude en Inicio y explique en corto que en
"Movimientos detectados" se revisan los pagos que llegan por SMS, para que llame la atención.
- **Mismo momento de D81** (`HomeGreeting`): se asoma, saluda y lo dice en un globo. Sin modelos ni dibujos nuevos; el
  avatar es el elegido, o el predeterminado si no eligió.
- **Texto:** "En Movimientos detectados verás los pagos que llegan por SMS de tu banco. Tú los revisas y confirmas." En
  iPhone (no se leen SMS): "Pega el mensaje de tu banco en Movimientos detectados y lo dejo listo para que lo confirmes."
- **Tocar el globo** abre la bandeja (allí está cómo activar la automática); la "×" lo cierra. Las dos lo terminan.
- **Como máximo 3 veces** (`capture_preferences.home_intro_shows`, v17): cuenta una vez por apertura de la app y, una vez
  que sale, se queda hasta cerrarlo. No sale si ya abrió la bandeja, ni cuando hay movimientos por revisar (entonces el
  globo los cuenta, como en D81, y la presentación termina por esa vez).
- Mismas reglas de D81: nunca muestra importes, con "quitar animaciones" aparece quieto, el lector de pantalla lee el
  globo y no sale con la app bloqueada. Sin cambios en permisos ni en la política de privacidad (el contador no sale del
  teléfono).

## D98 — "Agregar al calendario" en todos los pagos que se repiten
Pedido por el usuario el 22-dic-2026: el botón de D86 no salía al crear un recurrente, y lo quiso en todo pago que se repite.
- **Recurrente nuevo:** "Guardar y agregar al calendario" guarda el gasto (con las mismas validaciones de "Crear") y abre la
  hoja con el pago ya guardado, para que la fecha sea la que calculó el repositorio. Ingresos y transferencias no lo tienen.
- **Préstamo** (`CalendarEvents.forLoan`): "Cuota: <nombre>", cada mes el día de la primera cuota, hasta la última. El monto,
  la cuota de ahora, solo con el interruptor. La última cuota va como un solo evento.
- **Tarjeta de crédito** (`CalendarEvents.forCard`): "Pago: <nombre>", cada mes su día de pago, sin fecha final y sin monto
  (cambia cada mes). Cubre las compras a cuotas y la cuota de manejo, que se pagan con la tarjeta.
- Mismas reglas de D86: sin permisos, la persona decide si lo guarda, nunca números de cuenta ni de tarjeta, y los días 29,
  30 y 31 van como un solo evento con aviso (`monthEndRepeats`). Las deudas con personas no se repiten: no lo tienen.
- La hoja es una sola para los tres (`calendar_event_sheet.dart`). Política 1.10.

## D99 — Préstamos siempre a la vista en Inicio
Pedido por el usuario el 22-dic-2026: tener en Inicio la función de préstamos de Cuentas, solo para verla mejor y sin duplicar
dinero. La sección ya existía, pero solo con algún préstamo activo.
- **Siempre visible, como "Personas".** Sin préstamos, "Agregar préstamo" abre el mismo editor y flujo de Cuentas
  (`addLoan`, compartido).
- **Solo muestra** los préstamos de `loansProvider`, los mismos de Cuentas: no se crea otra cuenta ni otro saldo.
- **Total arriba:** "Debes $X en N préstamos", un total por moneda (`LoanRules.pendingByCurrency`): monedas distintas
  nunca se suman. Con los saldos ocultos dice solo "Tienes N préstamos".
- **"Cuota vencida"** con ícono en la fila del préstamo, no solo el color. Lo pagado en intereses ya se veía en su pantalla.

## D100 — Avances de tarjeta de crédito
Pedido por el usuario el 22-dic-2026, con la indicación de elegir lo que mejor encaje en la arquitectura sin romper nada.
- **Tipo propio `cashAdvance`** ("Avance"), no transferencia ni ingreso: el dinero lo prestó el banco. Suma cero entre la
  tarjeta y cualquier cuenta de dinero disponible; otra moneda solo con la tasa escrita (`CurrencyExchange`).
- **Reutiliza las compras a cuotas**: el avance crea su `installment_plan` (siempre, también a 1 cuota, para seguir lo
  que falta). Así ya sale en Recurrentes (esencial/flexible), en el pago de la tarjeta (cuotas elegidas, intereses del
  extracto) y en las cuotas pendientes, sin registros duplicados. Amortización de capital fijo, como cobran las tarjetas
  en Colombia; frecuencia mensual (el día de pago); seguros u otros cargos, como cargo de la tarjeta.
- **Comisión** en su propio movimiento ligado (`transactions.fee_of_id`, base v18): cobrada por la tarjeta (`cardFee`)
  o descontada del dinero (gasto desde la cuenta de destino). Se elimina y se restaura con el avance.
- **Simulación** antes de guardar (`CashAdvanceSimulation`): cada cuota con capital, interés y fecha, la comisión y el
  total; usa el mismo cálculo que se registrará.
- **Dónde**: sección "Avances" en la pantalla de la tarjeta (registrar, editar, eliminar, cada cuota, comisión) y, en
  Recurrentes, marcado "Avance"; "Agregar al calendario" (D98) desde la tarjeta y desde Recurrentes. Informes: tarjeta
  "Avances" (recibido, lo que falta, comisiones, cuotas, por tarjeta), fuera de los ingresos.
- Copias y Sheets lo incluyen solos; la exportación lo marca "Avance" con su cuenta de destino. La importación de
  extractos (gasto/ingreso/transferencia) no lo crea, así que no duplica. No se comparte (D88 sigue igual). Política 1.11.

## D101 — Aporte fijo a ahorros
Pedido por el usuario el 22-dic-2026, con la indicación de elegir lo que mejor encaje sin romper nada.
- **Reutiliza el recurrente de transferencia** (marcado `is_savings`, base v19) y "Por confirmar": no hay módulo nuevo
  ni metas. Recurrentes programa las fechas y "Por confirmar" las autoriza; es el mismo registro.
- **Nunca automático** (lo valida `RecurrenceRules.validate`): nada se descuenta sin confirmación.
- **Historial por fecha** (`recurring_occurrences`) para todos los recurrentes: confirmado (con su movimiento) u
  omitido. Lo pendiente se deriva de `next_date`, que sigue siendo lo que impide registrar dos veces.
- **"Quincenal" de verdad** (el 15 y el último día del mes), además de "Cada 2 semanas". En el calendario del teléfono
  va como un solo evento con aviso, porque el de Xiaomi no entiende "último día del mes" (D86).
- **Terminar en lugar de eliminar** un aporte con historial, para conservar lo ahorrado y lo omitido.
- **Dónde se ve**: sección "Aportes a ahorros" en Recurrentes (con la explicación de lo que hará, con los datos del
  formulario, y el historial), "Por confirmar" con "Confirmar aporte" / "Omitir este aporte", la alcancía en los
  movimientos, "Destinado al ahorro" en Informes y "Aporte a ahorros" en la exportación y Sheets.
- Copias cifradas: incluidas (tabla y columna nuevas en la base). Política 1.12.

## D102 — Escanear el QR de la factura electrónica (DIAN)
Pedido por el usuario el 23-dic-2026, junto con D103 (recibos con OCR), que va después.
- **Dónde:** un botón con el ícono de QR al lado del importe, en el registro de un gasto nuevo ("Escanear factura
  electrónica"), así sirve desde el botón +, los accesos directos (D89) y donde se abra el registro. Al lado y no encima,
  para no bajar las categorías del registro rápido. No hay un registro aparte.
- **Lector:** `mobile_scanner` (CameraX + ML Kit con el modelo **dentro de la app**, no el de Google Play), así lee sin
  internet. También "Elegir imagen o PDF" (selector del teléfono; de un PDF se miran hasta 3 páginas, que se borran al
  terminar). La pantalla de la cámara ocupa todo y por eso no usa `PageListView` (excepción a D80).
- **Tiquetes de papel:** el QR de la DIAN es muy denso; en papel térmico borroso o pequeño puede no leerse (desde una
  pantalla sí lee). La cámara usa zoom automático y tocar para enfocar, y la pantalla lo dice (pedido del usuario): "En
  facturas de papel, el QR debe verse nítido…", con la linterna y la galería como alternativa.
- **ML Kit arranca al abrir el escáner** (`prepareScanner`), no con la app: su arranque automático sigue quitado del
  manifiesto (D66). Arrancarlo dos veces no hace nada, así la IA del teléfono y el escáner no chocan.
- **Galería y "Archivo o PDF"** en el escáner: el selector de fotos del sistema no pide permiso (Google Play no permite
  pedir acceso a todas las fotos para esto).
- **Permiso de cámara por función** (regla del usuario): el escáner y "Tomar foto" de Comprobantes la piden al usarlos,
  con su explicación, solo si falta; si ya se concedió en una, la otra no pregunta. Si el teléfono ya no pregunta, se
  ofrece abrir los ajustes. Sin permiso, el escáner abre en modo archivo. Declarar CAMERA obliga también a "Tomar foto":
  Android no deja abrir la cámara del sistema a una app que la declara sin tenerla.
- **Qué se lee** (`DianQr.parse`, dominio puro): número, fecha, hora, NIT, valor, IVA, otros impuestos, total y CUFE/CUDE,
  con los nombres de campo que usan los facturadores y tolerando el orden y el formato de los números. Si solo trae el
  enlace de la DIAN, se sabe el CUFE pero no el valor: la persona lo escribe (consultarlo pediría internet). Un QR que
  no es de factura se explica y no llena nada.
- **Nada se guarda solo:** el gasto llega lleno al registro y la persona revisa y toca Guardar. El archivo elegido queda
  como comprobante (se puede quitar). Lo que ve la cámara no se graba.
- **Factura con el gasto** (tabla `invoices`, base v20): CUFE, NIT y número, todo o nada con el gasto. Si el CUFE ya
  está en un gasto vigente, se avisa antes de llenar ("Registrar otra vez" o cancelar).
- **Recuerda el comercio por NIT** con las reglas de comercios existentes (clave `nit:<NIT>`): el nombre que la persona
  escribió y la categoría. Se ven y se olvidan en "Comercios que recuerda"; no se mezclan con los comercios de los SMS.
- Copias cifradas: incluidas. Política 1.13. Solo Android por ahora (iOS: el texto de la cámara ya está en Info.plist).

## D103 — Leer recibos y pantallazos sin QR (OCR)
Pedido por el usuario el 23-dic-2026, después de D102.
- **Dónde:** en el mismo escáner del gasto (el botón ahora dice "Escanear factura o recibo"), con "Foto del recibo"
  (cámara del sistema), "Galería" y "Archivo o PDF". La cámara en vivo sigue siendo para el QR. Con una imagen o un PDF
  se busca primero el QR de la DIAN y, si no hay, se lee el texto: un solo lugar, no un registro aparte.
- **Lector de texto:** ML Kit con el modelo latino **de Google Play** (`play-services-mlkit-text-recognition`), por un
  canal propio (`TextChannel.kt`, "finanzas/text") y sin otra librería de Flutter. Elegido por el usuario: el modelo
  dentro de la app sumaba 12 MB al APK. Google Play lo descarga una vez (al instalar desde la tienda, por
  `com.google.mlkit.vision.DEPENDENCIES`; con un APK a mano, al primer uso, y la app lo pide y avisa que lo intente en un
  momento); la lectura es en el teléfono, sin internet, y la imagen no se envía. Devuelve cada línea con su caja; el dominio
  las une por altura (`ReceiptText.rows`), porque en un tiquete "TOTAL" y su valor quedan en columnas distintas. ML Kit
  se arranca a mano (D66, como en D102). De un PDF, el texto se lee solo de la primera página.
- **Qué se lee** (`ReceiptReader`, dominio puro): en un tiquete, el **TOTAL** (no subtotal, IVA, efectivo, cambio ni
  descuentos; "total a pagar" manda sobre otro "total"; el valor puede estar en la fila siguiente), la fecha, el NIT y
  el comercio (primeras filas que no son dirección, teléfono ni NIT). Sin "total" no adivina el valor. Los pantallazos
  de Nequi, Daviplata y bancos se leen con el lector de "Pegar mensaje" (`GenericExtractor`): "Recibiste…" abre un
  **ingreso**.
- **Nada se guarda solo:** el movimiento llega lleno, con el aviso "Leído del recibo" o "Leído del comprobante" (y "No
  encontramos el total: escríbelo" si falta). El texto leído no se guarda; la imagen queda como comprobante y se puede
  quitar. Un recibo no tiene CUFE: no va a la tabla `invoices`, pero si trae NIT se recuerda el comercio como en D102.
- **Cámara:** "Foto del recibo" usa el mismo permiso de D102, pedido por función y solo si falta.
- **Arreglo tras probarlo (23-dic-2026):** con algunos pantallazos el lector de QR fallaba con un error de otra familia
  (`MobileScannerBarcodeException`) que cortaba la lectura del texto y mostraba el error técnico completo. Ahora un
  fallo del QR solo significa "sin QR" y se sigue con el texto. En toda la app, un error inesperado muestra "Algo salió
  mal. Inténtalo de nuevo." y nunca el detalle (al registro del teléfono solo va su tipo). En Nequi y Daviplata el
  nombre se toma de la fila después de "Para", "De" o "¿A quién?".
  La causa de fondo en el teléfono: con la librería de Google Play, `MlKit.initialize` falla si ML Kit ya estaba
  arrancado ("MlKitContext is already initialized"), y eso cortaba la lectura. Ahora todos lo arrancan por
  `MlKitStarter.ensure`, una vez y sin fallar si ya estaba (corrige lo dicho en D102).
- **Retiros en cajero:** un comprobante de retiro ("retiro", "retiraste") no es un gasto: abre una transferencia de la
  cuenta que nombra ("Nequi", "Daviplata", si hay una con ese nombre) a efectivo, si hay una sola cuenta de efectivo
  posible, como los retiros detectados por SMS (D66). Descripción "Retiro en cajero".
- **También en la detección automática (SMS, avisos, "Pegar mensaje"):** el tipo ya no lo decide solo la primera palabra
  clave. Las que dicen qué pasó ("recibiste", "transferencia recibida", "pago recibido", "te enviaron", "retiro",
  "sacaste", "enviaste"…) mandan sobre las que solo nombran algo ("pago", "transferencia", "compra", "débito", "cargo",
  "abono"), aunque vayan después. Antes "Transferencia recibida por $…" quedaba como gasto. La IA del teléfono también
  arranca ML Kit por `MlKitStarter` (antes podía fallar si el escáner lo había arrancado primero).
- **Revisión del resto de la app (23-dic-2026, pedido del usuario):** Movimientos y la tabla de Datos mostraban "Error:" con
  el detalle técnico si la lista no cargaba; ahora el aviso de la app con el resumen corto. Lo demás ya estaba bien: los
  avisos pasan por `errorMessage`; la pantalla de error al abrir la base deja el detalle plegado; Firebase, Google
  Sign-In y las notificaciones se arrancan una vez; los canales propios solo lanzan `PlatformException`, ya atrapada; la
  huella atrapa cualquier error.
- Base sin cambios (v20). Política 1.14. Solo Android por ahora.

## D104 — Recurrentes con tarjeta débito, bolsillo de la tarjeta y pagos de cada cuenta

Pedido por el usuario el 23-dic-2026: asociar los recurrentes a las tarjetas de su cuenta, verlos al entrar a la cuenta,
poder manejar una tarjeta con saldo aparte (por defecto todo unificado) y un resumen en Recurrentes.

- **Tarjetas de crédito: siguen aparte** (decisión del usuario): son una cuenta propia, no se ligan a una cuenta del banco
  ni aparecen dentro de ella. Un recurrente se les cobra como antes, eligiéndolas como cuenta: sube su deuda y no toca el
  banco; el pago de la tarjeta sigue igual, sin contar dos veces.
- **"Se cobra en"** en el recurrente de gasto: la cuenta o una de sus tarjetas débito. Al registrarse, el gasto sale de la
  cuenta una sola vez y lleva la tarjeta, como un movimiento hecho con ella. Si esa vez se paga con otra cuenta, no se
  usa la tarjeta. Los recurrentes de antes quedan sin tarjeta.
- **Bolsillo de la tarjeta, como en Nequi** (opción del usuario "Bolsillo de la tarjeta"): "Manejar aparte" en la tarjeta
  débito, apagado por defecto. "Pasar" aparta dinero de lo disponible (nunca más de lo que hay) y "Devolver" lo regresa.
  No es un movimiento: el saldo de la cuenta, el total de Cuentas, los informes y las copias de los movimientos no
  cambian. Un pago con la tarjeta sale de su bolsillo y, si no alcanza, de lo disponible; si lo disponible queda en
  negativo, se cubre con los bolsillos. Regla pura `CardPocketRules.split`: recorre en orden de registro lo que pasó
  desde que se activó; disponible + bolsillos = saldo, siempre (lo comprueban las pruebas).
- **Horas:** `created_at` lo pone SQLite (UTC, al segundo); `separate_since` y los pasos se guardan igual y se comparan
  en SQL, texto con texto. En el mismo segundo, los pasos al bolsillo van antes que los pagos.
- **Al archivar o unificar** una tarjeta, su bolsillo vuelve a lo disponible; al archivarla, sus recurrentes pasan a la
  cuenta (si no, no se podrían registrar). Una tarjeta con recurrentes o con bolsillo no se elimina: se archiva.
- **En la pantalla de la cuenta:** bajo el saldo, "Disponible … · en tarjetas …" solo si hay alguna aparte; cada tarjeta
  aparte muestra su bolsillo con "Pasar" y "Devolver"; "Pagos recurrentes" con los de la cuenta y los de cada tarjeta
  débito (nombre ••1234), con su frecuencia y próxima fecha. Los préstamos no van: cada cuota se paga desde la cuenta que
  se elija ese día.
- **En Recurrentes, "Por cuenta y tarjeta"**, debajo de las reglas (para no mover lo de arriba): cuánto se cobra al mes en
  cada cuenta, tarjeta débito y tarjeta de crédito (gastos recurrentes, cuotas de manejo y cuotas de compras). Regla
  `RecurringTotalsRules.byPayer`; su suma cuadra con el total de recurrentes sin préstamos.
- Base v21. La política no cambia: no se usan datos nuevos ni sale nada del teléfono.

## D105 — Desglose de la deuda y pantalla de cada deuda con una persona

Pedido por el usuario el 23-dic-2026: ver de qué cuenta salió el dinero de una deuda y con qué cuenta o persona tiene que
ver, sin quitar el total de deuda de Inicio. Aprobó incluir también las tarjetas de crédito y los préstamos del banco.

- **El total "Deuda" de Inicio no cambia**; ahora se toca y abre "Deudas" (`/inicio/deudas`). "Te deben" abre la misma
  pantalla en "Me deben". Cada total se arma con `DebtOverviewRules`, con las mismas reglas que
  `BalanceCalculator.summarize` (saldo negativo de tarjetas, préstamos y deudas con personas; lo que te deben más el saldo
  a favor de una tarjeta; las archivadas siguen contando), así que suma lo mismo que Inicio (lo comprueban las pruebas).
- **Agrupado** en tarjetas de crédito (pago sugerido y fecha), préstamos del banco (próxima cuota y la cuenta a la que
  entró el dinero) y personas (con quién y de dónde salió). Cada fila abre su pantalla: la de la tarjeta, la del préstamo
  o la nueva de la deuda. Se abren encima, para volver a donde se estaba.
- **Pantalla de la deuda** (`/inicio/deudas/:id`): lo que falta, lo pagado de cuánto y el vencimiento; "Con quién" (abre la
  persona); "De dónde salió" (la cuenta y la fecha del préstamo, "ya existía, no movió dinero" o la parte de un gasto
  compartido); y el historial (préstamo, préstamos de más y pagos, cada uno con su cuenta). Pagar, Prestar más, Compartir
  y Editar usan los paneles de siempre. En la pantalla de la persona, tocar una deuda abre esta pantalla (antes, el
  editor, que ahora está en el lápiz).
- **Regla pura `DebtHistoryRules.of`**: sale de las partidas de la deuda, así que los pagos suman lo pagado y lo demás
  suma el total. Solo lee: no hay tabla nueva, la base sigue en v21 y la política no cambia. Compartir sigue saliendo
  solo de `ShareSummary`.

## D106 — Cuatro por mil (4×1.000) en gastos, ingresos y transferencias

Pedido por el usuario el 24-dic-2026: registrar el GMF a mano, solo en pesos colombianos y **apagado por defecto**.

- **Dónde se guarda**: `transactions.gmf_amount` (v22), en la moneda del movimiento. El impuesto ya va dentro de las
  partidas: gasto `-(valor + 4×1.000)`, ingreso `valor − 4×1.000`, transferencia: sale `valor + 4×1.000` y llega `valor`.
  El valor original y el total se derivan (`TransactionView.amount` y `.total`), no se guardan: editar, recalcular o
  restaurar una copia no lo duplica. No es otro movimiento ni una categoría. Los movimientos de antes quedan en nulo.
- **Reglas** (`LedgerRules._gmf`): solo `IncomeDraft`, `ExpenseDraft` y `TransferDraft`; moneda COP, sin otra moneda
  (en una transferencia, las dos cuentas en pesos); mayor que cero y menor que el valor. Lo valida también la importación.
- **Cálculo** (`Gmf.suggest`): 0,4 % redondeado al peso. Si la persona escribe otro valor, se respeta: al cambiar el
  importe solo se recalcula el que era el calculado (`Gmf.rescale`).
- **Tarjeta de crédito**: la deuda sube por el total. En una compra a cuotas, el plan es del valor original y los $400
  quedan en el próximo pago sugerido (deuda menos cuotas futuras).
- **Informes**: el impuesto es gasto una sola vez (`ReportRules.spendingOf`). Por categoría va aparte, en la porción
  "4×1.000"; los presupuestos de la categoría cuentan solo el valor original. Un ingreso cuenta por su valor original y
  su impuesto como gasto, así el neto cuadra con el saldo. "Ingresos y gastos" dice cuánto 4×1.000 se pagó.
- **Excel, CSV y Google Sheets**: "Importe" pasa a llamarse "Valor original" y se agregan "4×1.000" (cero si no se
  aplicó) y "Total". En Sheets el gasto de cada mes suma la columna del 4×1.000; por categoría no. Al importar, la
  columna se reconoce ("4×1.000", "GMF", "cuatro por mil") y solo se lee en filas en pesos.
- **Política 1.15**: nombra las dos columnas nuevas de Sheets y el 4×1.000 guardado con el movimiento.
- Fuera por ahora: recurrentes, pagos de tarjeta, préstamos y deudas no llevan el interruptor.

## D107 — Cada notificación abre lo suyo

Pedido por el usuario el 24-dic-2026, como regla importante: al tocar una notificación, la app abre el lugar donde
está el error o lo que hay que cambiar; si no es práctico, la pestaña más cercana (Inicio, Movimientos, Datos,
Informes o Ajustes). El aviso de que no se encontró la hoja de Google Sheets abría Presupuestos: los avisos
inmediatos salían todos como de presupuesto.

- Cada aviso lleva su destino (`ReminderTarget`, en `reminder_planner.dart`) y `reminderRoute` (`router.dart`)
  lo convierte en la pantalla:

  | Aviso | Abre |
  |---|---|
  | Recurrentes por confirmar | Recurrentes |
  | Cuota de un préstamo | Ese préstamo ("Pagar cuota") |
  | Pago de una tarjeta | Esa tarjeta |
  | Presupuesto al 80 % o pasado | Presupuestos |
  | Recordatorio semanal de copia | Copias de seguridad |
  | Copias en Drive que fallan | Copias de seguridad (sección de Drive) |
  | Hoja de Google Sheets que no se actualiza | Google Sheets |
  | Movimiento detectado (SMS) | Ese pendiente en Movimientos detectados (ya era así, D66) |

- Sin la tarjeta o el préstamo (avisos de la versión anterior), la lista de cuentas; lo que no se entienda, Inicio.
  Solo se acepta un id con forma de id, para que el aviso nunca cambie la ruta que se abre.
- Los avisos ya programados por la versión anterior siguen abriendo algo con sentido.
- El aviso de Sheets tiene su propio canal ("Hoja de Google Sheets") y el de Drive va en "Copia de seguridad";
  antes salían como "Avisos de presupuesto".

## D108 — Un solo archivo para los cuatro avatares, con esqueleto y animaciones

Pedido por el usuario el 24-dic-2026, con la versión mejorada de los avatares hecha por él: un solo
`avatares_compartidos.glb` (223 KB) en lugar de los cuatro de D65 (290 KB).

- El archivo trae un esqueleto de 13 huesos, 13 animaciones (reposo, caminar, saludar, celebrar y nueve con el
  objeto en la mano) y 14 variantes: cada avatar solo, con teléfono o con trofeo, y el teléfono o el trofeo solos.
- Se sigue dibujando con el visor propio (D65), sin motor 3D: `AvatarRig` (`avatar_rig.dart`) lee el archivo, pone
  cada triángulo en el hueso que más lo mueve y arma, por variante y una sola vez, las partes ya ordenadas. Cada
  cuadro reproduce la animación y dibuja las partes de atrás hacia adelante.
- La sonrisa, que en el archivo es una imagen, se dibuja con polígonos sacados de esa imagen: el visor no usa texturas.
- La cabeza va en dos mitades, la de atrás y la de adelante: el cabello largo cuelga detrás o delante del cuerpo y
  así no lo tapa al verlo de espaldas.
- "Asentir", "saltar" y "girar" no vienen en el archivo: se hacen en el código sobre "reposo" (`AvatarMove`).
- Cada persona conserva su avatar y sus colores: la clave guardada no cambia. Los widgets rehacen sus imágenes
  (versión 3).
- Un solo visor animado a la vez: el círculo del perfil, la bienvenida y los widgets usan cuadros quietos.
- "Saludar" del archivo deja la mano a la altura del pecho: donde el avatar se asoma (Inicio) y en la imagen quieta de
  los widgets no se veía. Al saludar, el brazo derecho sube por encima del hombro y se mece (`AvatarPose.rightArm`);
  lo demás es la animación del archivo. Con el cabello largo, el cuerpo gira un poco para que el pelo no tape la mano.
- Se borraron los cuatro modelos anteriores, `glb_reader.dart` y `avatar_model.dart`.
- Las seis imágenes de respaldo del widget y de su vista previa (`res/drawable-nodpi`), que se ven antes de que la app
  dibuje el avatar de la persona, se rehicieron con el modelo nuevo y los mismos nombres (`tool/today_widget_images_test.dart`,
  24-dic-2026): no queda ninguna imagen del modelo anterior.

## D109 — Logros

Pedido por el usuario el 24-dic-2026, segundo de tres cambios (D108–D110): solo los 8 logros que se le propusieron,
pocos y sin agobiar.

- **Los 8**: 🌱 Primer paso (el primer movimiento; un ajuste de saldo no cuenta), 🛡️ Datos a salvo (la primera copia),
  📅 Mes completo (algo registrado en cada semana del mes: 1–7, 8–14, 15–21 y del 22 al final), ✅ Todo al día
  (movimientos detectados y pagos por confirmar en cero, después de haber revisado alguno), 🎯 Dentro del presupuesto
  (un mes terminado sin pasarse de ninguno, con al menos uno que ya existía en ese mes), 💚 Mes en verde (un mes
  terminado con más ingresos que gastos, en la moneda principal), 🐷 Primer ahorro (el primer aporte confirmado, D101)
  y 🏁 Deuda saldada (una deuda con una persona, un préstamo o una compra a cuotas pagados del todo en la app).
- Se repiten, con ×2, ×3…: Mes completo, Dentro del presupuesto, Mes en verde y Deuda saldada. Sin rachas diarias, sin
  contar movimientos, sin premiar el uso del crédito y sin importes.
- **Se calculan con lo que ya hay** (`AchievementRules`, `lib/domain/achievements/`); solo se guarda cuáles se ganaron,
  cuántas veces, cuántas se celebraron y cuándo (`achievements`, base v23). Un logro nunca baja: borrar un movimiento
  no lo quita. Se calcula al cambiar los datos, con una espera corta, y solo con todo cargado.
- **La primera vez se reconocen en silencio** los que ya tenía, sin fecha ("Ya lo tenías"); los siguientes esperan su
  celebración.
- **Dónde se ven**: "Logros" en Ajustes, junto al perfil ("3 de 8"), abre la pantalla Logros. Al ganar uno, una sola vez:
  el avatar sube con el trofeo en el lugar del globo de los movimientos detectados ("objeto_levantar") y el globo
  lleva a Logros. Si son varios, una sola celebración. Los movimientos por revisar van primero.
- **Sin notificaciones del sistema.** "Celebrar en Inicio" (`user_profile.celebrate_achievements`, encendido) las
  apaga; los logros se siguen ganando.
- Van en las copias de seguridad. Política 1.16.

## D110 — Recorrido inicial con lo que hace la app
Pedido por el usuario el 24-dic-2026, tercero de tres cambios (D108–D110). Reemplaza el límite de siete pantallas de D95
("no hay límite de pantallas") y las secciones desplegables de la bienvenida.
- **Seis pantallas por tema** después de la bienvenida, cada una con su color, su ilustración, el avatar y dos o tres
  funciones en frases cortas (`OnboardingFeatures`): registrar sin escribir (SMS, factura con QR, recibos y
  pantallazos), nunca olvidar un pago (recurrentes, Google Calendar, préstamos, tarjetas y avances), entender el dinero
  (presupuestos e informes, deudas con personas, compartir), más control (28 monedas, ahorro fijo y bolsillos, cuatro
  por mil), siempre a mano y seguro (widget y acceso directo, copias cifradas, Google Sheets y Excel con los formatos
  que se leen) y logros. Solo funciones que ya funcionan. Si no caben, la pantalla se desliza hacia abajo y
  "Siguiente" queda al pie.
- **El avatar con el teléfono** en registrar, pagos y "a mano" (lo enseña al llegar, "objeto_mostrar", y luego lo usa,
  "objeto_usar"), y **con el trofeo** en logros ("objeto_levantar" al llegar, "objeto_sostener" después). Lo toma o lo
  guarda a mitad del deslizamiento. Es el mismo avatar y el mismo visor de todo el recorrido.
- **Se mantienen** los colores, el saludo, "Omitir" (desde estas pantallas lleva a la cuenta o a la configuración,
  como antes) y los siete pasos de configuración de D95, que ahora van del 8 al 13.
- **Los números de los pasos** están en un solo lugar (`OnboardingSteps`); la cuenta y la presentación de la captura
  los leen de ahí, para no quedar con su color o su lugar de antes.
- Se reutilizan las ilustraciones de pagos, gastos y copias; se agregan la de más control y la de los logros, y se
  borraron la de movimientos y la de importar, que no se usaban. Sin imágenes nuevas.
- Sin cambios en la base, en los permisos ni en la política de privacidad.

## D111 — Logros de Descubre Hoymoni y el trofeo en Inicio

Pedido por el usuario el 24-dic-2026: más logros para dar a conocer lo que se puede hacer en la app (todos los que se le
propusieron menos "Viajero") y los logros también en Inicio, con un trofeo en 3D llamativo, sin quitarlos de Ajustes.

- **Dos grupos** (`AchievementGroup`): Hábitos (los 8 de D109) y **Descubre Hoymoni**, 12 que se ganan una vez, la
  primera vez que se usa la función: 📸 Sin teclear (una compra con el QR de una factura o la foto de un recibo),
  📩 Te avisé (confirmar un movimiento detectado), 🔁 Piloto automático (el primer pago que se repite), 📝 Con un
  plan (el primer presupuesto), 🏛️ Cuentas claras (una conciliación), 🤝 Entre amigos (una deuda o un gasto
  compartido), 📎 Con soporte (un comprobante), 🔒 Bajo llave (el PIN), 📱 A un toque (el widget, un acceso directo o
  el mosaico), 📆 En tu calendario (agregar un pago), 📈 Hoja lista (Google Sheets, Excel o CSV) y 📣 Compartido
  (compartir un resumen). 20 en total.
- **Cómo se saben, sin cambiar la base de datos.** Los que dejan rastro salen de los datos (factura, comprobante,
  conciliación, gasto compartido, deuda, recurrente, presupuesto, PIN, hoja de Sheets), solo si existen, nunca qué
  son (`AchievementTraces`). Los que no dejan rastro (calendario, compartir, accesos directos, Excel/CSV y un recibo
  leído sin QR) se ganan al hacerlo: `AchievementRepository.unlock` escribe en la misma tabla `achievements` y el
  cálculo nunca los baja. El widget cuenta como un dato más: se pone fuera de la app, así que se mira al abrirla y al
  volver a ella (`hasWidget` en `TodayWidget.kt`, `widgetPinnedProvider`).
- **Lo hecho antes de esta versión se reconoce en silencio**, como la primera vez en D109: un logro que aún no estaba
  guardado queda con lo que ya tenía, sin celebración ni fecha. Así no salta una lluvia de celebraciones.
- **"Probar"** en cada logro de Descubre Hoymoni que falta, con una pista corta, abre donde se usa la función
  (`AchievementTry`). En Sin teclear abre el gasto con el lector de facturas, que pide la cámara como siempre.
- **La tarjeta de Inicio** (`AchievementsHomeCard`), después de los pagos por confirmar (más urgentes): el trofeo en 3D, "9 de 20",
  la barra y el siguiente por descubrir con su pista y "Probar"; al tocarla abre Logros, que sigue en Ajustes. El trofeo
  es la variante "solo_trofeo" del archivo de los avatares con su animación "objeto_solo" (unos 70 triángulos, sin
  imágenes nuevas), en el mismo componente del avatar (`Avatar3d(alone: true)`). Gira dos veces al aparecer y se
  queda quieto; al tocarlo gira otra vez: no anima todo el tiempo junto al avatar del saludo. Colores: el índigo del
  recorrido (`OnboardingPalette.indigo`), donde el trofeo dorado resalta.
- La política no cambia: ya dice que se guarda cuáles logros se ganaron, cuántas veces y cuándo, en el teléfono.

## Pendientes de decidir (en su fase)
- Tarjeta débito en el panel de pago de tarjeta: hoy se puede indicar al editar el movimiento (en los recurrentes ya
  está, D104).
- Importar pagos de tarjeta y compras a cuotas desde archivos (hoy son error): requieren elegir tarjeta y
  cuotas por fila.
- Fijar la primera columna (Fecha) de la tabla al desplazarse horizontalmente.
- Recordatorios de vencimiento de deudas con personas (hoy se marcan como vencidas en la pantalla).
