# Historial del proyecto, fase por fase

Qué se construyó en cada etapa de **Hoymoni**, en orden. El detalle técnico de cada punto está en:
- las reglas: [REGLAS_FINANCIERAS.md](REGLAS_FINANCIERAS.md);
- las tablas: [MODELO_DATOS.md](MODELO_DATOS.md);
- el porqué de cada elección: [DECISIONES.md](DECISIONES.md) (D1–D75).

| Etapa | Fecha | Esquema | Commit |
|---|---|---|---|
| Fase 1 — Base | 26-nov-2026 | v1 | `012aadf` |
| Fase 2 — Núcleo financiero | 26-nov-2026 | v2 | `f825698` |
| Fase 3 — Tarjetas de crédito | 26-nov-2026 | v3 | `0edb8de` |
| Fase 4 — Presupuestos y recurrentes | 27-nov-2026 | v4 | `f4a77d9`, `a55b15d` |
| Fase 5 — Historial y edición | 27-nov-2026 | v5 | `d769308` |
| Fase 6 — Vista tipo Excel | 27-nov-2026 | v6 | `561cb3e` |
| Fase 7 — Funciones avanzadas | 30-nov-2026 | v7 | `6033e3c` |
| Fase 8 — Informes | 30-nov-2026 | v7 | `0b7af2f` |
| Fase 9 — Copias y seguridad | 30-nov-2026 | v7 | `b78ca14` |
| Fase 10 — Pulido | 30-nov-2026 | v7 | `32b7dad` |
| Identidad Hoymoni | 30-nov-2026 | v7 | `3e55ead` |
| Categorías propias | 30-nov-2026 | v7 | `a91ffd0` |
| Avatares voxel | 30-nov-2026 | v7 | `55de653` … `298c21f` |
| Limpieza y versión liviana | 30-nov-2026 | v7 | `84cdda7` |
| Recurrentes y Categorías desde Inicio | 1-dic-2026 | v7 | `3589ffa` |
| Presentación de marca al entrar | 1-dic-2026 | v7 | `f0d0ab7` |
| Cuenta de Google y copias cifradas | 1-dic-2026 | v7 | `807deb8` |
| Recorrido inicial de 10 pasos | 1-dic-2026 | v7 | `87de7d6`, `032d239` |
| Auditoría de rendimiento | 1-dic-2026 | v7 | `968ee89` |
| Base a medias reparada | 1-dic-2026 | v7 | `874a18d` |
| Arranque sin carga infinita y recordatorio de copia | 1-dic-2026 | v7 | `5be4a81` |
| Eliminar la cuenta y borrar todos los datos | 1-dic-2026 | v7 | `cd4812b` |
| Recurrentes esenciales y flexibles | 1-dic-2026 | v8 | `48ce398` |
| Rediseño de la interfaz | 9-dic-2026 | v8 | `a298cb1` |
| Identidad de cuentas y tarjetas | 9-dic-2026 | v9 | `ccc12da` |
| Marca nueva | 9-dic-2026 | v9 | `e2f92b7` … `03a4bdd` |
| Avatares 3D, PIN y recorrido a color | 9-dic-2026 | v9 | `529e84b` … `d359528` |
| Captura automática, 7 fases | 9 y 10-dic-2026 | v10 | `b7c4f75` … `d91e802` |
| Divisas, tasas e intereses | 10-dic-2026 | v11 | `cdc5874` |
| Cuotas en Recurrentes y préstamos, 3 fases | 10-dic-2026 | v12, v13 | `73341e1`, `b090f16`, `97d6b12` |
| Arreglos de teclado y fechas | 10-dic-2026 | v13 | `bb34550`, `f551297`, `2c1576b` |
| La captura se reconecta y avisa | 10-dic-2026 | v13 | `61d4c4b` |
| Sin saldo no se gasta | 10-dic-2026 | v13 | `8641e89` |
| Widget "Gastos de hoy" | 10-dic-2026 | v13 | `2695681` |
| Permisos con explicación | 11-dic-2026 | v13 | `b302dbf` |
| Política de privacidad y eliminación de cuenta | 11-dic-2026 | v13 | `e419f02` |
| iPhone preparado | 11-dic-2026 | v13 | `bfb07a2` |
| Política con datos y páginas publicadas | 11-dic-2026 | v13 | `dc788b5` |
| Limpieza antes de la prueba | 11-dic-2026 | v13 | `mantenimiento/limpieza` |
| **Periodo de prueba** | desde el 11-dic-2026 | v13 | |
| SMS oficial y copias en Drive | 19-dic-2026 | v14 | `2431dbd`, `395cccf` |

---

## Fase 1 — Base técnica
- Proyecto Flutter (Android primero, preparado para iOS) con arquitectura por capas:
  - **dominio:** reglas en Dart puro, sin interfaz;
  - **datos:** Drift sobre SQLite;
  - **aplicación:** Riverpod;
  - **presentación:** las pantallas.
- **Base de datos local** con monedas y perfil, claves foráneas y restricciones. Cada versión del esquema
  queda guardada para probar las migraciones.
- **`Money`:** el dinero siempre es un entero en la unidad mínima, nunca un decimal. Sin conversiones
  silenciosas entre monedas. Formato colombiano: `$1.250.000`.
- **Navegación** con go_router: bienvenida opcional y pestañas.
- **Privacidad del repositorio público:** `.gitignore` excluye bases de datos, copias y exportaciones.
- 27 pruebas.

## Fase 2 — Núcleo financiero
- **Libro de operaciones con partidas:** ingreso, gasto y transferencia.
- **Saldos derivados:** nunca se editan a mano; salen del saldo inicial más las partidas. Se calculan por
  separado:
  - dinero disponible;
  - deuda;
  - por cobrar.
- **Reglas que protegen los datos:**
  - una tarjeta no es dinero disponible;
  - una transferencia no es ingreso ni gasto;
  - no se mezclan monedas;
  - las cuentas archivadas y las categorías desactivadas no se pueden usar.
- **Cuentas, efectivo y categorías:** "Efectivo" y las categorías iniciales se crean solas.
- **Registro rápido** con el botón Guardar fijo; recuerda la última cuenta y categoría usadas.
- **Borrar** un movimiento se puede deshacer.
- **Primera copia de seguridad**, compartible desde Ajustes.
- 79 pruebas. Entre ellas, 200 operaciones aleatorias para comprobar que SQL y las reglas dan lo mismo.

## Fase 3 — Tarjetas de crédito
- **Pago de tarjeta:** no es gasto; baja la cuenta y la deuda.
- **Cargos de tarjeta** (cuota de manejo, intereses): son gasto y suben la deuda.
- **Compras a 1–72 cuotas:**
  - la deuda queda por el total desde el día de la compra;
  - el calendario sigue el día de corte y el de pago, también en meses cortos;
  - el capital se reparte exacto, sin perder centavos.
- **Datos de la tarjeta:** cupo disponible, pago sugerido y saldo a favor.
- **Cuota de manejo** automática el día de corte, sin duplicados.
- **Cuota pagada:** se deduce del pago vinculado. Si se borra el pago, la cuota vuelve a quedar pendiente.
- 128 pruebas.

## Fase 4 — Presupuestos, recurrentes y notificaciones
- **Presupuestos** mensuales por categoría:
  - aviso al llegar al 80 %;
  - gasto diario sugerido;
  - una compra a cuotas cuenta completa en el mes en que se hizo.
- **Movimientos recurrentes** (semanales a anuales):
  - esperan confirmación con el importe real, o se registran solos si así se elige;
  - nunca se duplican.
- **Notificaciones locales**, sin servicios en segundo plano:
  - recordatorios a las 9:00 de recurrentes y pagos de tarjeta;
  - avisos de presupuesto.

## Fase 5 — Historial, búsqueda y edición
- **Historial** con búsqueda que ignora tildes.
- **Filtros** por fecha, tipo, categoría, cuenta, tarjeta, moneda e importe, con totales del resultado.
- **Edición rápida** de importe, categoría y fecha, que se puede deshacer.
- **Tarjetas débito** como medio de pago de una cuenta: solo nombre y últimos 4 dígitos, nunca el número
  completo.
- **Disponible desglosado** en Bancos, Billeteras y Efectivo.

## Fase 6 — Vista tipo Excel, importar y exportar
- **Tabla de movimientos:**
  - encabezado fijo;
  - orden por columna;
  - edición directa de cada celda, que se puede deshacer.
- **Importación de CSV y Excel (.xlsx):**
  - se eligen qué columnas corresponden a qué dato;
  - vista previa con errores y posibles duplicados;
  - todo o nada;
  - cada importación se puede deshacer completa.
- **Exportación** a Excel o CSV de lo que se ve filtrado.

## Fase 7 — Funciones avanzadas
- **Devoluciones** ligadas al gasto original: reducen el gasto, no son ingreso.
- **Conciliación** con el saldo real del banco o del extracto: la diferencia queda como ajuste con su motivo.
- **Deudas con personas:**
  - préstamos;
  - pagos parciales;
  - vencimiento;
  - totales por persona.
- **Gastos compartidos:** solo tu parte cuenta como gasto; el resto queda como deuda de cada persona.
- **Comprobantes** con la cámara o desde un archivo, comprimidos y guardados solo en el teléfono.
- **Compras a cuotas hechas antes de usar la app:** solo el calendario de cuotas.

## Fase 8 — Informes
- **Pestaña Informes:**
  - ingresos y gastos por mes, por categoría y por cuenta o tarjeta;
  - comparación con el mes anterior;
  - evolución del saldo y de la deuda;
  - presupuestos;
  - cuotas pendientes.
- **Gráficos propios:**
  - al tocar, muestran el detalle;
  - tienen vista de tabla y descripción para lectores de pantalla;
  - sus colores están validados para daltonismo y contraste.

## Fase 9 — Copias de seguridad y seguridad
- **Copia completa en .zip:**
  - incluye la base de datos, los comprobantes y una huella de integridad;
  - se puede cifrar con contraseña (AES-256-GCM).
- **Restaurar una copia:**
  1. se revisa antes de aplicarla;
  2. se confirma escribiendo RESTAURAR;
  3. se hace una copia automática previa;
  4. si algo falla, se revierte.
- **Bloqueo:**
  - PIN, huella o rostro;
  - esperas tras varios intentos fallidos;
  - se bloquea al volver a la app;
  - se oculta en las apps recientes.

## Fase 10 — Pulido
- **Accesibilidad probada:**
  - zonas táctiles de 48 dp;
  - lector de pantalla;
  - contraste en claro y oscuro;
  - letra grande sin cortes.
- **Animaciones** discretas, que respetan "quitar animaciones".
- **Rendimiento** probado con 9.000 movimientos (5 años de uso intenso): la evolución del saldo pasó de
  96 ms a 2 ms.
- **iOS preparado** (canales nativos y permisos), pero aún sin compilar.

## Después de la Fase 10

### Identidad Hoymoni (D50)
- **Nombre e ícono:** nombre Hoymoni e ícono hecho desde el logo, adaptable y monocromo en Android.
- **Paleta** de la imagen de referencia, en modo claro y oscuro.
- **Inicio rediseñado:**
  - tarjeta de saldo en degradado, con un ojo para ocultar las cifras;
  - accesos rápidos (Gasto, Ingreso, Transferir, Informes);
  - gráfico de dona con los gastos del mes.

### Categorías propias (D51)
- "+ Nueva" categoría desde el registro del movimiento.
- Cualquier emoji como ícono.
- "Cuota de manejo" protegida: solo se le puede cambiar el ícono.

### Avatares voxel (D52)
- **Personalización:**
  - 4 peinados: crespo, liso, largo y moño;
  - 5 tonos de piel, 5 colores de cabello y 5 de ojos;
  - siempre con el buzo verde de Hoymoni.
- **Dibujo:**
  - hechos con código: sin motor 3D, sin archivos y sin dependencias nuevas;
  - entre 650 y 900 caras por avatar, en una sola llamada de dibujo.
- **Qué se guarda:** solo la configuración, nunca el modelo.
- **Diseño:**
  - se ajustó a la imagen de referencia del usuario;
  - se probó un rostro pixelado plano y se descartó;
  - quedó la boca recta, sin sonrisa.
- **Dónde se edita:** en la bienvenida y en Ajustes, con una vista previa que se gira arrastrando.

### Limpieza y versión liviana (D53)
- **Revisión de todo el proyecto:**
  - no había código sin usar;
  - se quitó la librería `intl`, que no se usaba.
- **Versión release para el uso diario:** pesa **22,8 MB** frente a los 208 MB de la de depuración, y es
  más rápida. El comando está en [DESARROLLO.md](DESARROLLO.md).

### Recurrentes y Categorías desde Inicio (D54)
- **Accesos rápidos en dos filas:** Gasto, Ingreso, Transferir / Recurrentes, Categorías, Informes.
- **Mismas pantallas que en Ajustes:** no hay datos duplicados; lo creado en un lado se ve en el otro.
- **Editor de recurrentes:** botón "Nueva" para crear una categoría sin salir y dejarla elegida.

### Presentación de marca al entrar (D55)
- **Qué se ve:** verde que se expande desde el centro, el ícono y las letras de Hoymoni cayendo una a una con
  un rebote corto.
- **Cuándo:** siempre al abrir la app (con o sin PIN) y después del PIN, la huella o el rostro; termina
  cuando la app está lista, sin espera fija. Un toque la salta.
- **iOS:** la pantalla de arranque nativa pasa de blanco al fondo de la app, como en Android.
- **Ligera:** animaciones nativas de Flutter, sin video ni dependencias.

### Cuenta de Google y copias cifradas (D56)
- **Identificador definitivo** `com.hoymoni.app`: en el teléfono es una app nueva (los datos se pasan con una
  copia).
- **Bienvenida:** "Continuar con Google" (Firebase Authentication) o "Continuar sin cuenta". La cuenta no
  sube datos; la app sigue funcionando sin conexión.
- **Ajustes › Cuenta:** iniciar sesión después o cerrarla; cerrar sesión no borra nada.
- **Copias:** contraseña obligatoria, 600 000 iteraciones, "Guardar en Google Drive" (app de Drive, sin
  permisos) o "Guardar en otro lugar"; restaurar con diálogo de confirmación y la cabecera revisada antes de
  pedir la contraseña.

### Recorrido inicial de 10 pasos (D57)
- **Como la referencia del usuario:** bienvenida, cuenta de Google, avatar, cuentas, movimientos, pagos,
  gastos, Excel, copias y sin internet, y PIN; "Atrás", "Siguiente", "Omitir" e indicador de pasos.
- **Personajes:** los avatares voxel de la app, sin opciones nuevas y sin imágenes nuevas (+0,1 MB).
- **Movimiento ligero:** deslizamiento entre pasos y aparición suave de cada elemento; personajes quietos.
- **PIN:** "Crear un PIN" usa el de Ajustes › Seguridad; "Continuar sin PIN" entra directo.
- **Excel:** muestra XLSX y CSV, los formatos que la app lee de verdad.

### Auditoría de rendimiento (D58)
- **Medido en el teléfono** con 9.000 movimientos: todo abre en menos de 0,3 s y se desliza fluido a 120 Hz.
- **Entrar a Inicio sin salto**: el tema ya no se reanima en cada cambio del perfil, e Inicio aparece con un
  fundido después de armarse.
- **Paso del avatar sin trabarse**: sus figuras se preparan en el paso anterior.
- **Dependencias** menores al día; prueba de rendimiento repetible en `integration_test/`.

### Base a medias reparada
- Si la app se cerraba en su primer arranque, la base quedaba a medias y no volvía a abrir. Ahora crearla es
  todo o nada y, si quedó a medias, se rehace al abrir.

### Arranque sin carga infinita y recordatorio de copia (D59)
- **Si la base falla, se ve de inmediato** (antes ~40 s de reintentos silenciosos) con un botón Reintentar.
- **Inicio recuerda hacer copia**: desde 10 movimientos sin ninguna copia, o si la última tiene 30 días (7 desde D66);
  "Más tarde" lo oculta 7 días.

### Eliminar la cuenta y borrar todos los datos (D60)
- **Ajustes › Borrar**: "Borrar todos mis datos" deja la app como recién instalada; "Eliminar mi cuenta"
  (con Google) elimina además la cuenta en Firebase. Hay que escribir BORRAR; si eliminar la cuenta falla,
  no se borra nada.

### Recurrentes: reactivar, esenciales y flexibles, totales (D61)
- **Reactivar**: una regla en pausa se abre desde la lista y se reactiva; antes no se podía tocar.
- **Esencial o flexible** al crear o editar un gasto recurrente; las reglas anteriores quedaron esenciales
  (esquema v8).
- **Totales** arriba de Recurrentes: esenciales, flexibles y total, como equivalente mensual de lo activo.
- **Cuotas de manejo** de las tarjetas también en Recurrentes, como esenciales y sin duplicarse.

### Ojo del inicio que sí oculta
- Al ocultar las cifras y desplazarse, volvían a aparecer. Ahora se mantienen ocultas hasta tocar el ojo de
  nuevo, también al reabrir la app, y ocultan además los saldos de las cuentas y la deuda de las tarjetas
  del inicio (las demás pantallas siguen mostrando los montos, por decisión del usuario).

### Rediseño de la interfaz (D62)
- **Modo claro** en blanco y grises, sin crema; barra inferior en isla, bordes más redondeados, separadores en
  las listas y transiciones suaves. El modo oscuro conserva sus colores.
- **Inicio**: el saldo sube desde 0 con una flecha al abrir la app; tocar la dona abre una ruleta de gastos en
  vez de ir a Informes.
- **Informes** solo en verde y rojo.
- El bloqueo, la presentación, la bienvenida y el logo se ven igual que antes.

### Identidad de cuentas y tarjetas (D63)
- **Cuentas** con un círculo de iniciales o un ícono genérico y uno de 12 colores propios; **tarjetas de
  crédito** a color en Inicio. Sin logos de bancos ni franquicias: sus nombres van solo como texto.
- **Detección**: al escribir el nombre de una cuenta se reconoce su entidad; si no es seguro, pregunta. Lo que
  se elige a mano no se cambia solo.
- Las cuentas que ya existían tomaron su entidad y color solas (esquema v9).
- **Ajustes › Acerca de** con el aviso legal, y un modo demo para las capturas de la tienda.

### Marca nueva (D64)
- **Ícono y logo**: la moneda de Hoymoni, en Android.
- **Animación de entrada**: la moneda salta y arma el nombre; se ve una vez al abrir, ya no tras cada PIN.
- **Bloqueo** estilo iPhone: teclado circular, círculos que se sacuden al fallar y el correo de la cuenta.
  El PIN, los intentos y la huella funcionan igual que antes.

### Avatares 3D, PIN y recorrido (D65)
- **Avatares 3D** hechos por el usuario: cuatro personajes con piel, cabello y ojos a elegir; reemplazan a los
  voxel sin perder la elección de cada quien.
- **PIN**: crear, confirmar, verificar y cambiar con el teclado del bloqueo, en blanco u oscuro según el tema.
- **Recorrido inicial** a color: se desliza, y un mismo avatar acompaña los diez pasos.
- La moneda reemplaza el último ícono viejo (iOS).

### Captura automática de gastos (D66)
- **Movimientos detectados**: una bandeja violeta en Inicio, aparte de "Por confirmar". Se pega (o se comparte
  desde otra app) un SMS del banco y la app lee el valor, el comercio, la fecha y la tarjeta.
- **Nada se registra solo**: cada movimiento se confirma, se corrige o se descarta. Se pueden confirmar varios.
- **Últimos 4 dígitos** opcionales en cuentas y tarjetas, para saber de cuál es cada mensaje.
- **Detección automática**: lee los avisos de Google Wallet y de las apps de mensajes (Ajustes › Captura
  automática). Empieza apagada y explica el permiso antes de pedirlo.
- El mismo pago por SMS y por Wallet queda como uno solo, y avisa si ya se había anotado a mano.
- **Reconoce tus recurrentes**: si un cobro parece ser uno, pregunta y registra un solo gasto.
- La app recuerda la categoría de un comercio si se le pide. El texto de los mensajes no se guarda.
- La bandeja explica cómo llegan los movimientos (automática o manual), y el avatar de Inicio abre Ajustes.
- **Enseñar formato**: si un mensaje no se lee bien, se toca cuál es el valor y el comercio, y el siguiente se lee
  solo. Los formatos de los bancos también se actualizan sin cambiar de versión, y en teléfonos con IA propia
  (Gemini Nano) ella ayuda sin sacar nada del teléfono.

### Divisas, tasas e intereses en las cuotas (D67)
- **Moneda** en cada registro: pesos, dólares o euros, con la tasa de cambio escrita a mano (o el total, y la app
  saca la tasa). También al transferir, pagar tarjetas, en deudas y en recurrentes.
- **Cuotas a tasa cero o con interés** desde el mes que se elija, con una nota. La app estima los intereses y los
  propone al pagar.
- **Tasas guardadas**: las de cambio y de interés quedan para elegirlas otra vez, y se pueden borrar.

### Préstamos y cuotas en Recurrentes (D68)
- **Compras a cuotas en Recurrentes**: salen solas con su próxima cuota y se marcan como esenciales o flexibles. El
  recuadro de arriba pasa a ser "Compromisos al mes".
- **Préstamos de libre inversión**: nuevos o ya empezados. Con el valor, la tasa y el plazo, la app calcula la cuota (o
  se escribe la del banco), muestra el plan de pagos y, al pagar, separa lo que baja la deuda de lo que es gasto.
- **Cuotas a tiempo**: los préstamos salen en Recurrentes (esenciales o flexibles), en "Por confirmar" cuando vence su
  cuota y en los avisos, tres días antes y el mismo día. Informes muestra cuánto falta y cuánto se ha ido en intereses.
- **Abonos a capital**: antes de abonar, la app compara terminar antes con pagar menos al mes y cuánto ahorra cada uno.
- **Escribir números**: en tasas, dólares y euros el punto del teclado vale como coma (en pesos sigue siendo de miles), y
  al corregir una cifra el cursor se queda en su sitio.

### Arreglos (D69)
- **La captura se reconecta sola** al abrir la app y avisa si el teléfono (sobre todo Xiaomi) la detiene, con un botón
  para arreglarlo. Recupera los avisos de la última hora que sigan a la vista.
- El teclado ya no reaparece al elegir una fecha, y lo atrasado dice "venció".

### Sin saldo no se gasta (D70)
- **"Saldo insuficiente"**: ninguna cuenta queda en negativo; la app dice cuánto hay y no guarda el movimiento.
- Al elegir la tarjeta en "Medio de pago", el chulo ya no tapa el ícono.

### Widget "Gastos de hoy" (D71)
- En la pantalla de inicio del teléfono: cuánto se lleva gastado hoy, los últimos gastos y el avatar. Se actualiza solo,
  oculta las cifras si el ojo está activo y abre la app pidiendo el PIN.

### Permisos con explicación (D72)
- Antes de que el teléfono pida un permiso, la app explica para qué es, qué no hace y qué pasa si no se acepta.
- **Ajustes › Privacidad y seguridad › Permisos**: todos los que usa la app y cómo cambiarlos.
- La app ya no pide las notificaciones al abrirla.

### Política de privacidad y eliminación de cuenta (D73)
- **Para entrar hay que aceptar la política** con una casilla sin marcar. Si cambia, la app dice qué cambió y la vuelve a
  pedir; quien no acepte puede hacer una copia o borrar sus datos.
- **Ajustes › Privacidad y seguridad** reúne la política, los permisos, el contacto y eliminar la cuenta, que ahora pide el
  PIN.
- Páginas web de la política y de eliminar la cuenta, y guía para Google Play.
- El respaldo de Android en la nube queda apagado y el correo sale tapado en la pantalla de bloqueo.

### iPhone preparado (D74)
- Los textos de los permisos, el archivo de privacidad de Apple y la guía para App Store. **Sin compilar:** falta una Mac.

### Política publicada
- La política lleva los datos del responsable y, con la de eliminar la cuenta, se puede abrir en internet (GitHub Pages).
  Google Play pide las dos direcciones.

### Limpieza antes de la prueba (11-dic-2026)

- Se quitó el código sin uso (muy poco) y el generado de `managers` de Drift, que la app no utiliza: el archivo
  generado pasó de 34.987 a 17.966 líneas (`build.yaml`). El esquema no cambió.
- Sin cambios visibles: 139 capturas idénticas antes y después, 1010 pruebas y `flutter analyze` sin avisos.
- `integration_test/perf_test.dart` al día: 11 pasos del recorrido (D73), saldo suficiente (D70) y sin captura (D66).
- Medición en el Redmi Note 13 Pro con 9.000 movimientos: Inicio 331 ms, Movimientos 69 ms, Datos 84 ms, Informes
  70 ms; registrarlos todos, 1,7 s. Al recorrer las cuatro pestañas, 1 de 1.176 cuadros pasó de 16 ms.

### Periodo de prueba (D75)
- El usuario usa la app unos días antes de publicarla. Todo lo que falta, en [LANZAMIENTO.md](LANZAMIENTO.md).
- La copia automática en Drive quedó planeada y aplazada.
- Guía del desarrollador (Word) al día, con la historia completa.

### Correcciones de las copias de seguridad (19-dic-2026)
- Al restaurar, el resumen también nombra los préstamos, las deudas con personas y las tarjetas débito.
- Al crear una copia, avisa si el archivo de un comprobante ya no está en el teléfono.
- Una prueba permanente comprueba que la copia guarda todas las tablas y columnas, también las que se agreguen después.

### SMS por el permiso oficial (D76)
- Los SMS del banco se leen con el permiso de SMS, después de un aviso propio. Las notificaciones quedan solo para Google
  Wallet y las apps de bancos elegidas. Se pueden importar los últimos 90 días.
- Los mensajes personales se descartan también antes de las plantillas. Lo eliminado se borra del todo a los 30 días.
- iPhone: finanzas fuera de iCloud. Sin compilar.
- Probado en un teléfono virtual con SMS inventados. La pantalla explica qué son los "Bancos que avisan desde su app".

### Copias automáticas en Drive (D77)
- Cifradas con la contraseña de la persona, cada día o cada semana, en la carpeta oculta de la app. Se ven, se restauran y se
  borran desde Ajustes › Copias de seguridad.
- Política 1.1, con sus páginas en `docs/`; textos para Play Console y pasos de Google Cloud.

### Ajustes de la captura (D78)
- Un consejo de seguridad ya no hace descartar una compra, y los repetidos solo se unen entre fuentes distintas.
- La pantalla dice que los chats (RCS) y WhatsApp no se leen. Guía para que el teléfono no detenga la captura, según la marca.
- Copias en Drive probadas con una cuenta real, hasta abrir una para restaurarla.

### Política 1.2 (D79)
- Explica qué queda en el teléfono: las copias antes de restaurar, los archivos temporales y lo que la app recuerda; y que la base
  de datos depende del cifrado del teléfono. Al actualizar, la app pide aceptarla de nuevo.
- Guía del desarrollador (Word) al día, hasta D79.

### Tipografía, gráficos y vidrio (D80)
- Plus Jakarta Sans en toda la app, incluida en el teléfono: no se descarga.
- Informes con colores vivos: barras anchas con su cifra, líneas curvas con el último valor destacado, repartos con riel y
  variaciones en píldoras. Tarjetas blancas con sombra suave.
- El contenido pasa difuminado por detrás de la barra superior y de la inferior, en todas las pantallas.

### Dos momentos del avatar (D81)
- Se asoma en Inicio y saluda cuando hay movimientos detectados; tocarlo abre la bandeja.
- Celebra, una vez, cuando la bandeja queda vacía.
- Los títulos largos de la barra superior ya no se cortan.

### Dos widgets (D82)
- El largo y uno cuadrado, cada uno por su lado en el menú de widgets.
- El avatar ya no sale a trozos ni sin brazo: sus imágenes se dibujan sin la tarjeta gráfica del teléfono.

### Emojis propios (D83)
- 87 dibujos de Hoymoni en categorías, movimientos, presupuestos, informes, recurrentes y cuentas sin iniciales.
- Al crear una categoría se elige entre 81, con su nombre; también se puede escribir cualquier otro emoji.

### Comprobantes (D84)
- Fotos, PDF, Word, Excel, TXT, XML y ZIP en todos los tipos de movimiento, al crear y al editar. Los PDF y las fotos se ven dentro
  de la app; todos se pueden compartir.
- Ajustes › Comprobantes y almacenamiento: cuánto ocupan, por mes, y borrar uno, varios o un mes.
- Copias en dos partes en Drive: cada comprobante se sube una sola vez. Se pueden dejar por fuera, y restaurar una copia sin ellos no
  borra los del teléfono.
- Una foto ya no se pierde si el teléfono cierra la app con la cámara abierta. Política 1.3.

### Fechas de los recurrentes (D85)
- Cambiar el inicio o la frecuencia ya no deja el próximo cobro en una fecha lejana; las reglas que estaban así se corrigen solas.
- Al activar "Registrar automáticamente" no se registran fechas pasadas, y lo de hoy queda registrado al guardar.
- El editor muestra la próxima fecha.

### Arreglos de los comprobantes (D84)
Encontrados al revisar el código, sin que fallaran en el uso:
- La copia en Drive cuenta apenas suben los datos: si Android cierra la app mientras suben los comprobantes, el reintento
  sube solo lo que falta.
- Restaurar dos copias seguidas ya no pierde los comprobantes de antes de la primera: una copia previa solo los deja por fuera
  si siguen en el teléfono.
- Al recuperar varias fotos tras un cierre de Android, una que no se puede agregar no deja sin las demás.
- La miniatura de un comprobante que todavía se está bajando de Drive se hace cuando llega, y una a medias no se usa.

### Revisión de salud (20-dic-2026)
A pedido del usuario, primero solo el diagnóstico: compila sin avisos, todas las pruebas pasan, nada crítico. Con su visto bueno:
- Deslizar es más fluido: las dos barras de vidrio comparten un solo desenfoque, y la sombra de las tarjetas de Informes se
  dibuja como imagen y sin recorte, con la misma apariencia. Informes pasó de 11,8 a 8,8 ms por cuadro; Inicio y Movimientos
  quedaron por debajo del límite de 8,3 ms.
- Un Excel dañado por dentro da un mensaje claro.
- Menos código: dos funciones sin uso fuera y la revisión de nombres de cuenta repetidos en un solo lugar.
- Guía del desarrollador (Word) al día.

### Agregar al calendario (D86)
- En un recurrente de gasto, "Agregar al calendario" abre Google Calendar (o la app de calendario del teléfono) con el evento
  lleno y su repetición. El monto va solo si se activa. Sin permisos de calendario. Política 1.4.

### Exportar a Google Sheets (D87)
- Ajustes › Google Sheets: una hoja "Hoymoni" en el Drive de la persona, con Movimientos, Resumen y Léeme. "Exportar ahora" y
  cada semana con la app cerrada, como tarea aparte de las copias: si una falla, la otra sigue.
- Solo el permiso `drive.file`: la app ve únicamente los archivos que ella crea. Política 1.5.
- De paso: las pantallas de copias y de la hoja muestran lo que hizo la tarea en segundo plano sin reiniciar la app.

### Compartir (D88)
- Una deuda, un préstamo, un gasto compartido, un movimiento o una compra a cuotas (cuántas van y cuántas faltan), por la app
  que se elija. Siempre con vista previa: imagen "Resumen Hoymoni" o texto, ocultar concepto y nombres, y comprobantes solo
  si se marcan.
- Nunca saldos, cuentas, bancos, tarjetas ni SMS. Con intereses: "Intereses que faltan: unos $X (estimado)" y "Capital que
  falta", sin la tasa. Política 1.6.

### Emojis en la tabla de Datos (21-dic-2026)
- La columna Categoría mostraba "—" en transferencias, pagos de tarjeta y de deuda, préstamos y cuotas de préstamo. Ahora
  muestra el mismo dibujo que Movimientos y el nombre del tipo, decididos en un solo lugar.

### Accesos directos (D89)
- "Agregar gasto" y "Agregar ingreso" al mantener presionado el ícono, y un mosaico "Agregar gasto" en los ajustes rápidos.
  Abren el registro después del PIN y nunca traen datos.

### Pantalla de cada cuenta (D90)
- Saldo, "Entró" y "Salió" del mes (cuadran con el saldo), sus tarjetas débito y sus movimientos por mes.

### Presupuestos con el aspecto de Informes (D91)
- Las barras y las tarjetas de Informes en Inicio y en Presupuestos, igual de livianas al deslizar.

### Sugerencias y versión (D92)
- "Envíanos tus sugerencias" abre un Google Forms sin nombre ni correo. "Versión 1.0.0" al final de Ajustes. Política 1.7.

### Monedas, bandera y recorrido de siete pantallas (D93, D94, D95)
- 28 monedas con bandera y tasas de referencia de Frankfurter (la TRM en Colombia), una vez al día. Base v15, política 1.8.
- La bandera y el código de la moneda principal en Inicio; al tocarlos se cambia.
- Recorrido inicial de siete pasos con la configuración, y "Termina de configurar" en Inicio.

### Bancos según el país y llave Bre-B (D96)
- 35 países y unos 290 bancos y billeteras, sin quitar "Otra entidad". La llave Bre-B, opcional y vista a medias. Base v16,
  política 1.9.

### El avatar presenta los movimientos detectados (D97)
- Saluda en Inicio y explica en una frase qué son los movimientos detectados, como máximo tres veces. Base v17.

### Pagos al calendario y préstamos en Inicio (D98, D99)
- "Agregar al calendario" al crear un recurrente y en préstamos y tarjetas. Política 1.10.
- Préstamos siempre a la vista en Inicio, con el total por moneda y "Cuota vencida".

### Avances y aporte a ahorros (D100, D101)
- Avances de tarjeta con sus cuotas, la comisión y una simulación antes de guardar. Base v18, política 1.11.
- Aporte fijo a ahorros, siempre confirmado a mano, con historial y "Quincenal". Base v19, política 1.12.

### Facturas y recibos (D102, D103)
- El QR de la factura electrónica de la DIAN llena el gasto; la factura queda con él. Base v20, política 1.13.
- Tiquetes y pantallazos de Nequi, Daviplata y bancos se leen en el teléfono, sin internet. Política 1.14.
- Arreglos tras probarlo: un error técnico ya no se muestra completo, los retiros en cajero van como transferencia a
  efectivo y la detección automática ya no toma "Transferencia recibida" como gasto.

### Recurrentes con tarjeta débito y desglose de la deuda (D104, D105)
- "Se cobra en" una tarjeta débito, el bolsillo de la tarjeta (apagado por defecto) y los pagos de cada cuenta. Base v21.
- Al tocar "Deuda" en Inicio, de dónde sale cada deuda; y la pantalla de cada deuda con una persona.

### Cuatro por mil (D106)
- Opcional, apagado por defecto y solo en pesos, en gastos, ingresos y transferencias. Base v22, política 1.15.

### Cada notificación abre lo suyo (D107)
- El aviso de la hoja de Google Sheets abría Presupuestos; ahora cada aviso abre donde está lo que hay que revisar.

### Avatares, logros y recorrido (D108, D109, D110)
- Un solo archivo para los cuatro avatares, con esqueleto y animaciones, sin imágenes del modelo anterior.
- 8 logros de hábitos, celebrados por el avatar con el trofeo. Base v23, política 1.16.
- Seis pantallas de lo que hace la app en el recorrido, con el avatar con el teléfono o el trofeo.

### Descubre Hoymoni (D111)
- 12 logros que se ganan al usar una función por primera vez, con "Probar"; 20 en total.
- La tarjeta del trofeo en 3D en Inicio, con el siguiente logro por descubrir. Sin cambios en la base ni en la política.

## Pendientes conocidos
Lista viva en [ESTADO.md](ESTADO.md#pendientes-y-limitaciones-abiertas). Lo principal:
- restaurar una copia en el teléfono, como parte de la prueba;
- compilar en iOS;
- la importación aún no acepta pagos de tarjeta ni compras a cuotas.
