# Estado del proyecto

> **Leer primero al retomar el trabajo.** Actualizar al cerrar cada fase (y antes del commit de la fase).
> Última actualización: 24-dic-2026: logros de Descubre Hoymoni y el trofeo en Inicio (D111), y la documentación al día.

## Resumen

| Dato | Valor |
|---|---|
| Fases terminadas | **1 a 10 de 10** (plan del documento de requisitos completo) |
| Próximo paso | **[Retomar aquí](#retomar-aquí-24-dic-2026)**: preguntar qué falló en la prueba (también el error al eliminar préstamos y la pierna del avatar) y si los recurrentes automáticos se registraron solos el 1-ene-2027. Sigue el **periodo de prueba** (D75): el usuario la usa y anota lo que falle; luego se corrige y se publica. Lista en [LANZAMIENTO.md](LANZAMIENTO.md). No empezar nada nuevo sin que lo pida |
| Esquema de base de datos | v23 (logros, D109) |
| Pruebas | 1781, todas pasan; `flutter analyze` sin avisos |
| Último commit | ver `git log`; historial por fases en [HISTORIAL.md](HISTORIAL.md) |

## Retomar aquí (24-dic-2026)

Todo está en `main`, en GitHub y en el Xiaomi (24-dic-2026), hasta D111: los logros de Descubre Hoymoni y el trofeo en
Inicio. Del 21 al 24 de diciembre se hicieron D89 a D111 (accesos directos, cuentas, monedas, bancos por país, calendario,
avances, ahorro, facturas y recibos, tarjetas débito, deudas, 4×1.000, notificaciones, avatares, logros y recorrido), cada
uno probado en el teléfono. En este orden:

1. **Preguntar qué falló** en la prueba y corregirlo primero. Ya anotados por el usuario: un error al **eliminar
   préstamos** (sin revisar) y la **pierna del avatar**, que debe confirmar en todas las pantallas.
2. **Validar con el uso real** (lista en [LANZAMIENTO.md](LANZAMIENTO.md)): el mosaico de D89 con el teléfono bloqueado,
   que cada aviso real abra su lugar (D107), una factura de papel y un recibo (D102, D103), y los logros.
3. **Recurrentes automáticos (D85):** el 1-ene-2027, al abrir la app, las reglas automáticas deben quedar registradas solas
   con esa fecha. Las que se confirman a mano siguen saliendo "por confirmar".
4. **Ver un SMS real** de su banco en la bandeja, importar los últimos 90 días y marcar un banco que avise desde su app.
5. **Google Play:** la cuenta de desarrollador y las 12 personas para la prueba cerrada las consigue el usuario; conviene
   empezar ya. El cliente de Google Cloud con la firma de Google Play se crea al subir la app ([pasos](google-cloud-oauth.md)).

Ya hecho: GitHub Pages, Google Cloud, cerrar sesión y volver a entrar con Google, las copias en Drive (a mano, automáticas y
con comprobantes), y la guía del desarrollador y la documentación al día hasta D111 (24-dic-2026).

### Revisión de salud (20-dic-2026)

A pedido del usuario: errores, código sin usar, rendimiento, funciones y seguridad, primero solo el diagnóstico. Nada crítico.
Con su visto bueno (commits `7c08527` y `72de7a5`):
- Quitadas dos funciones sin uso (`BackupCipher.encryptFile`, `showPermissionInfo`). `cupertino_icons` se queda: los widgets
  de `cupertino_ui` dibujan sus íconos con esa fuente.
- La revisión de nombre de cuenta repetido, que estaba copiada en cuentas, tarjetas y préstamos, quedó en
  `lib/data/repositories/account_names.dart`, con los mismos mensajes.
- Un Excel dañado por dentro dice "El archivo no es un Excel (.xlsx) válido." en vez de un error técnico.
- Tres registros de error anotan solo el tipo de error, como el resto.
- Fluidez al deslizar: las dos barras de vidrio comparten un solo desenfoque, y la sombra de las tarjetas de Informes se dibuja
  como imagen y sin recorte (D80). La medición de Datos ahora desliza de verdad.

Quedan para que el usuario decida: los últimos ~0,5 ms de Informes (no dibujar la sombra bajo la tarjeta), si "Ahorro Niño" y
"AHORRO NIÑO" deben contar como el mismo nombre (`lower()` de SQLite solo cambia letras sin tilde), borrar funciones que solo
usan las pruebas (`netWorth`, `clearFilters`, `installmentsDueBy`, `interestStart`, `percentChange`), un manejo general de
errores imprevistos y actualizar dependencias (13 menores; `archive` 3 → 4).

## Qué falta

Resumen; el detalle y quién hace cada cosa, en [LANZAMIENTO.md](LANZAMIENTO.md).

| Qué | Estado |
|---|---|
| Periodo de prueba con datos reales | **En curso** |
| Corregir lo que salga de la prueba | Espera la lista del usuario |
| Cuenta de Google Play y 12 personas para la prueba cerrada | Por hacer (usuario); conviene empezar ya |
| Llave de firma, huellas en Firebase y reinstalar con copia | Por hacer, al final de la prueba |
| Ficha de la tienda, formularios y archivo para subir | Por hacer |
| Copia automática en Drive (D77) | Sube, lista, descarga y abre una copia, también con comprobantes, con una cuenta real; la automática se vio el 21-dic-2026 |
| Recurrentes automáticos (D85) | Corregido e instalado; falta verlos registrarse solos el 1-ene-2027 |
| SMS por el permiso oficial (D76) | Instalado y encendido; probado en un teléfono virtual. Falta un SMS real y la declaración de Google Play |
| Restaurar una copia desde la pantalla de error | Recomendado, sin empezar |
| iPhone | Archivos listos; falta una Mac |

## Fases

| Fase | Contenido | Estado | Commit |
|---|---|---|---|
| 1 — Base | Flutter, arquitectura, Drift, navegación, Git, configuración inicial y perfil | ✅ | `012aadf` |
| 2 — Núcleo financiero | Cuentas, efectivo, categorías, ingresos, gastos, transferencias, saldos derivados | ✅ | `f825698` |
| 3 — Tarjetas | Tarjetas de crédito, compras, deuda, cuotas, pagos, cuota de manejo | ✅ | `0edb8de` |
| 4 — Planificación | Presupuestos, recurrentes, notificaciones locales | ✅ | `f4a77d9`, `a55b15d` |
| 5 — Historial y edición | Historial, búsqueda, filtros, edición rápida con Deshacer; tarjetas débito; saldos Bancos/Billeteras/Efectivo | ✅ | `d769308` |
| 6 — Vista tipo Excel | Tabla con edición por celda, orden, filtros, importar CSV/.xlsx con vista previa y lotes reversibles, exportar | ✅ | `561cb3e` |
| 7 — Funciones avanzadas | Devoluciones, conciliación y ajustes, deudas con personas, gastos compartidos, comprobantes (cámara/archivo), cuotas anteriores a la app (D24) | ✅ | `6033e3c` |
| 8 — Informes | Pestaña Informes: ingresos y gastos por mes, categorías, cuentas y tarjetas, comparación de meses, evolución de saldo y deuda, presupuestos, cuotas pendientes | ✅ | `0b7af2f` |
| 9 — Backup y seguridad | Copia completa (.zip con comprobantes, cifrado opcional), revisar y restaurar con confirmación y copia automática; PIN, huella, bloqueo al volver, ocultar en recientes | ✅ | `b78ca14` |
| 10 — Pulido | Paleta (verdes + azul marino, luego reemplazada por D50) en claro y oscuro, accesibilidad probada (zonas táctiles, lector de pantalla, contraste, letra grande), animaciones discretas, rendimiento con 9.000 movimientos, iOS preparado (sin probar) | ✅ | `32b7dad` |

Detalle de cada fase: reglas en [REGLAS_FINANCIERAS.md](REGLAS_FINANCIERAS.md), tablas en
[MODELO_DATOS.md](MODELO_DATOS.md), decisiones D1–D103 en [DECISIONES.md](DECISIONES.md).

## Después de la Fase 10: identidad Hoymoni (D50)

Nombre **Hoymoni**, ícono generado desde el logo del usuario (Android adaptable + monocromo, iOS), logo en el
encabezado, el bloqueo y la bienvenida; paleta de la imagen de referencia en claro y oscuro; Inicio con tarjeta
de saldo en degradado (con ojo para ocultar cifras), accesos rápidos y dona de gastos del mes. Se mantienen
las 5 pestañas. Instalado y revisado el Inicio y el ícono en el teléfono; pendiente revisar las pantallas secundarias y el modo oscuro con la paleta nueva.

## Categorías propias (D51)

"+ Nueva" categoría desde el registro, emoji libre como ícono y "Cuota de manejo" protegida (solo ícono).

## Avatares voxel (D52, reemplazados por D65)

4 peinados × 5 pieles × 5 cabellos × 5 ojos, buzo verde fijo, dibujados en código (sin motor 3D ni archivos),
editables en la bienvenida y en Ajustes; los botones de la bienvenida quedan fijos abajo.

## Limpieza y versión liviana (D53)

Sin código sin usar; se quitó `intl`. Para el uso diario se instala la versión *release* arm64 (22,8 MB, frente
a 208 MB de la de depuración); comando en [DESARROLLO.md](DESARROLLO.md).

## Recurrentes y Categorías desde Inicio (D54)

Accesos rápidos en dos filas (se suman Recurrentes y Categorías, que siguen también en Ajustes, con las
mismas pantallas y datos); el editor de recurrentes permite crear una categoría ("Nueva") y dejarla elegida.

## Presentación de marca al entrar (D55, reemplazada por D64)

Al abrir la app (con o sin PIN) y tras el PIN, la huella o el rostro: verde que se expande, ícono y letras de
Hoymoni con rebote; termina cuando el inicio tiene sus datos (sin espera fija) y se salta con un toque. En iOS
la pantalla de arranque nativa ya usa el fondo de la app (sin compilar).

## Cuenta de Google y copias cifradas (D56)

Identificador `com.hoymoni.app` (Android e iOS). Bienvenida con "Continuar con Google" (solo Firebase
Authentication) o "Continuar sin cuenta"; nada se sube y cerrar sesión no borra datos. Copias con contraseña
obligatoria (AES-256-GCM, PBKDF2 600 000), guardadas con "Guardar en Google Drive" (app de Drive) o "Guardar
en otro lugar"; restaurar con diálogo de confirmación. Proyecto de Firebase creado y probado en el
teléfono con la versión release (pasos en [DESARROLLO.md](DESARROLLO.md#firebase-cuenta-de-google));
`google-services.json` vive solo en el PC, en `android/app/` (no se sube).

## Recorrido inicial (D57)

Once pasos (el de la captura se sumó en D66) según la imagen de referencia, después de la presentación de marca: bienvenida, cuenta de Google,
avatar, seis pasos que muestran la app y el PIN. Personajes = avatares voxel existentes; movimiento ligero
(deslizar y aparecer); se adapta al alto del teléfono. Revisión visual con
`flutter test tool/onboarding_preview_test.dart --dart-define=OUT=<carpeta>` (opcional `W`, `H`, `DARK`).

## Rendimiento medido en el teléfono (D58)

Redmi Note 13 Pro (120 Hz), 9.000 movimientos: inicio listo en ~230 ms, pestañas en 40-90 ms, menos del 1 %
de cuadros lentos al deslizar; apertura en frío ~0,7 s; memoria ~150 MB; APK 23,8 MB. Cómo medir:
[DESARROLLO.md](DESARROLLO.md#medir-el-rendimiento-en-el-teléfono).

Con el diseño de D80 (20-dic-2026, revisión de salud), dibujo medio por cuadro al deslizar: Inicio 7,7 ms, Movimientos 6,1 ms,
Datos 6,8 ms e Informes 8,8 ms (antes 11,8; un cuadro a 120 Hz son 8,3 ms). Las dos barras de vidrio comparten un solo
desenfoque, y la sombra de las tarjetas de Informes se dibuja como imagen, sin recorte (D80).

## Rendimiento medido (Fase 10)

Con ~9.000 movimientos (5 años de uso intenso), en el PC: cargar todos los movimientos 39 ms, saldos 7 ms,
ingresos/gastos de 5 años 14 ms, categorías 10 ms, evolución del saldo 2 ms (era 96 ms; se optimizó a una
sola pasada). En el teléfono se espera unas veces más, sin bloquear la interfaz. Las listas se construyen
bajo demanda.

## Recurrentes: reactivar, esenciales y flexibles, totales (D61)

Una regla en pausa ya se puede abrir y **Reactivar** (antes la lista la desactivaba y no había vuelta
atrás). Cada gasto recurrente es **Esencial** o **Flexible** (esquema v8; las reglas anteriores quedaron
esenciales). Arriba de Recurrentes: total esenciales, total flexibles y total de recurrentes, como
equivalente mensual de lo activo y por moneda. Las **cuotas de manejo** de las tarjetas aparecen en su
propia sección de Recurrentes, cuentan como esenciales una sola vez y siguen configurándose en la tarjeta.

## Rediseño de la interfaz (D62)

Modo claro en blanco y grises (sin crema), barra inferior en isla, transiciones suaves, separadores en listas,
Informes en verde y rojo, conteo y flecha en la tarjeta verde del inicio, y ruleta de gastos al tocar la dona.
El bloqueo, la presentación, la bienvenida y el logo conservan su aspecto (tema congelado). Capturas con datos
inventados: `flutter test tool/interface_preview_test.dart --dart-define=OUT=<carpeta>` (opcional `W`, `H`, `DARK`).

## Identidad de cuentas y tarjetas (D63)

Círculos con iniciales o íconos genéricos y 12 colores propios; tarjetas de crédito a color en Inicio; la app
reconoce la entidad al escribir el nombre y siempre se puede cambiar. Sin logos de terceros, con aviso legal en
Ajustes › Acerca de. Modo demo para las capturas de la tienda y [lista para Google Play](STORE_CHECKLIST.md).

## Marca nueva (D64)

Ícono y logo de la moneda, animación de entrada "HOYMONI" (Lottie, solo al abrir la app) que continúa el
arranque nativo, y pantalla de bloqueo estilo iPhone. Solo Android.

## Avatares 3D, PIN y recorrido (D65)

- 4 personajes 3D del usuario con 5 pieles, 5 cabellos y 5 ojos; busto en el perfil y cuerpo completo en el
  recorrido. Los avatares de antes pasan solos al más parecido.
- Todas las pantallas de PIN con el mismo teclado: blancas en modo claro, oscuras en oscuro.
- Recorrido inicial a color, deslizable y con un avatar que acompaña, gira, salta y saluda.

## Captura automática de gastos (D66)

SMS del banco y Google Wallet → bandeja violeta **Movimientos detectados** → el usuario confirma. Diseño y
estado por fase en [CAPTURA.md](CAPTURA.md). Hechas las 7 fases: la 1 (lector y esquema v10), la 2 (bandeja, pegar y
compartir un mensaje, 4 dígitos por cuenta), la 3 (notificaciones, permiso y duplicados), la 4 (conciliar con
recurrentes), la 5 (avisos, campana, pantalla Notificaciones y copia semanal), la 6 (bienvenida y novedad) y la
7 (IA del teléfono, "Enseñar formato", plantillas descargables y diagnóstico).

- Las plantillas se descargan de la rama `main` de GitHub ("Buscar formatos nuevos").
- La IA del teléfono (Gemini Nano) **no se ha probado en un teléfono real que la tenga**; sin ella la app funciona
  igual.

- Las plantillas de los bancos son aproximadas: hay que ajustarlas con mensajes reales (cambiándoles nombres,
  números y valores antes de guardarlos: el repositorio es público).
- `dart run build_runner build` necesita `--force-jit` en este PC: el Control de aplicaciones de Windows bloquea
  el modo normal.

- En Xiaomi hay que activar **Autoinicio** para Hoymoni; si no, el teléfono la desconecta al actualizarla o cerrarla. La
  app se reconecta al abrirla y avisa (D69). Recuperar los avisos perdidos **no se ha probado con un SMS real**.

## Divisas, tasas e intereses en las cuotas (D67)

Moneda (pesos, dólares o euros) y tasa de cambio a mano en gastos, ingresos, transferencias, compras y pagos de
tarjeta, deudas y recurrentes. Cada compra a cuotas es a tasa cero o a una tasa desde cierto mes, con nota. Las tasas
usadas quedan en Ajustes › Tasas guardadas. Nada de esto usa internet.

- La importación desde archivos no lee divisas ni tasas.
- Los intereses se estiman con la tasa mensual; el valor exacto sigue siendo el del extracto.

## Préstamos y cuotas en Recurrentes (D68)

1. ✅ Compras a cuotas en Recurrentes, esenciales o flexibles; "Compromisos al mes" con la explicación abajo.
2. ✅ Préstamos de libre inversión: se crean en Cuentas › Agregar préstamo (nuevos o ya empezados), la app calcula la
   cuota y reparte cada pago en capital, intereses y seguro. Salen en Inicio y tienen su pantalla con el plan de pagos.
3. ✅ Préstamos en Recurrentes (esenciales o flexibles), "Por confirmar" y avisos de cada cuota, abonos a capital
   (terminar antes o pagar menos al mes, con lo que se ahorra) y su sección en Informes.

Limitaciones de los préstamos: solo tasa y cuota fijas (ni UVR ni tasa variable), en la moneda principal y pagados desde
cuentas en esa moneda. Las cuotas calculadas pueden variar unos pesos frente al banco: se corrigen al pagar o conciliando.

## Widget "Gastos de hoy" (D71)

Para la pantalla de inicio del teléfono: el total de hoy, los últimos gastos y el avatar; achicado, la cabeza y el total.
Instalado en el teléfono.

## Lista para Google Play (D72–D74)

Las cuatro fases terminadas: 0 auditoría, 1 permisos con explicación (D72), 2 política de privacidad, aceptación y
eliminación de cuenta (D73), 3 iOS sin compilar (D74). La política tiene los datos del responsable y las páginas están
[publicadas](https://david-angulo27.github.io/Finanzas_app/privacy.html) desde el 11-dic-2026, y desde el 19-dic-2026 en la
carpeta `docs/`. La versión 1.3 (D84) está en `main` desde el 20-dic-2026; la 1.4 (D86, calendario), en la rama
`feature/calendario-d86`; la 1.5 (D87, Google Sheets), con su commit en `feature/google-sheets-d87` (21-dic-2026); la 1.6
(D88, compartir), en `feature/compartir-d88`, sin commit.

## Periodo de prueba (D75, en curso)

Desde el 11-dic-2026. El usuario decidió usar la app unos días y dejar la publicación para el final. Qué probar, qué falta
para publicar: **[LANZAMIENTO.md](LANZAMIENTO.md)**.

- En el teléfono está instalada la última versión del 19-dic-2026, con D76 y D77, los SMS y Google Wallet encendidos.

## SMS oficial y copias en Drive (D76, D77)

En `main` e instalado. La actualización conservó los datos del usuario.

**Probado en un teléfono virtual** (Android 17, instalación desde cero, SMS inventados):

- compra, retiro y un SMS de dos partes se detectan; un código, un mensaje personal y una publicidad se descartan;
- con la app cerrada y después de reiniciar, sin abrirla, se detecta en unos 2 segundos;
- "Ahora no" y "Atrás" no dan el permiso; abrir la app no pide nada;
- importar recupera lo que llegó con la captura apagada y no repite lo demás.

**Sin probar:**

- un SMS bancario real en el Xiaomi. Si no llega, buscar en los permisos de la app uno propio de la marca para SMS "de
  notificación" o "de servicio";
- los avisos de las apps de bancos, que pueden no decir el valor, y que Google Wallet siga detectándose;
- confirmar la restauración de una copia de Drive con una cuenta real (subir, descargar y abrirla ya funcionan), y una copia
  automática. Con un servidor simulado sí se comprobó que va cifrada.

**Lo que ya no se capta** frente a la versión anterior: un banco que escriba desde un número largo sin presentarse ni mostrar
los 4 dígitos, y los avisos por chat (RCS) o WhatsApp, que no son SMS.

**Ajustes del 19-dic-2026 (D78), instalados:** los consejos de seguridad ya no descartan compras; los repetidos solo se
unen entre fuentes distintas; aviso sobre RCS y WhatsApp; guía de batería e inicio automático por marca. Vista en el
Xiaomi: reconoce el inicio automático y el botón de batería abre la lista de aplicaciones. Los pasos se corrigieron con los
nombres de ese teléfono ("Energía", "Permitir uso en segundo plano", "Sin restricciones") y ya están instalados.
En las demás marcas los nombres no se han comprobado.

Límites: al actualizar hay que aceptar de nuevo los SMS; no hay página oficial encontrada sobre los datos que recoge el
ingreso con Google.

## Política 1.2 (D79)

Se comparó la política con lo que hace el código. No sale nada nuevo del teléfono; ahora también dice qué queda en él: las copias
antes de restaurar (sin contraseña), los archivos temporales, lo que la app recuerda de los comercios y que la base de datos
depende del cifrado del teléfono. Se comprobó que "Borrar todos mis datos" borra todo eso.

## Tipografía, gráficos de Informes y barras de vidrio (D80)

Cambio estético pedido el 20-dic-2026. Plus Jakarta Sans en toda la app, gráficos
de Informes con su paleta propia y barras de vidrio arriba y abajo. Revisado con capturas de datos inventados en claro y oscuro;
instalado en el Xiaomi el 20-dic-2026, y el usuario pidió subirlo después de verlo. El verde claro de las cifras de Informes no llega a 4,5:1 de
contraste: es decisión del usuario.

## Dos momentos del avatar (D81)

Pedido el 20-dic-2026: se asoma en Inicio cuando hay movimientos detectados y celebra al vaciar la bandeja. Solo visual. Revisado
con capturas de datos inventados en claro y oscuro; instalado en el Xiaomi el 20-dic-2026, y el usuario pidió subirlo.

## Dos widgets: largo y cuadrado (D82)

Pedido el 20-dic-2026, porque el avatar del widget salía a trozos en su teléfono. Probado en el emulador con los dos estilos, en
claro y oscuro, y con uno viejo ya achicado. En el Xiaomi (20-dic-2026) el
largo ya sale entero y con el brazo. El usuario confirmó que los dos funcionan.

## Emojis propios de Hoymoni (D83)

Pedido el 20-dic-2026: 87 dibujos del usuario en lugar de los emojis del teléfono. Solo visual; no cambia lo que se guarda.
Probado en el emulador sobre un perfil que ya existía e instalado en el Xiaomi el 20-dic-2026: Categorías se ve bien y los datos siguen.

Corrección del 21-dic-2026: la columna Categoría de Datos mostraba "—" en transferencias, pagos de tarjeta, pagos de deuda,
préstamos y cuotas de préstamo. Ahora muestra el mismo dibujo que Movimientos y el nombre del tipo. La regla tipo → dibujo
está en un solo lugar (`lib/shared/emojis/transaction_drawing.dart`), y una prueba exige dibujo para cada tipo sin categoría.

**Pendiente:**

- corregir 13 dibujos, si el usuario quiere (por ahora van como están). Les faltan partes blancas: negocio, entretenimiento, moto,
  servicios, hijos. Les sobran manchas: amigos, gasolina, mercado, salud, salario, café. Trazos sueltos: vivienda, compras;
- dibujos que faltan: factura, cambio de divisas y gasto compartido. Hoy 🧾 se ve con el de impuestos.

## Comprobantes (D84)

Pedido y aprobado el 20-dic-2026, en tres fases. En `main` e instalado en el Xiaomi. Más tipos de archivo, en todos
los movimientos, apartado en Ajustes y copias en dos partes. Sin cambio de esquema. Política 1.3: al actualizar, la app pide aceptarla.

Visto en un teléfono virtual: adjuntar fotos y archivos (uno de más de 10 MB se rechaza), ver, compartir, eliminar un mes desde
Ajustes, restaurar una copia sin comprobantes sin perder los del teléfono, y tomar una foto mientras Android cierra la app.

**Visto con la cuenta real** (20-dic-2026, por el usuario): los comprobantes suben a Drive y se bajan al restaurar.

Arreglos del 20-dic-2026, hallados al revisar el código (ver HISTORIAL): la copia en Drive cuenta apenas suben los datos,
dos restauraciones seguidas no pierden comprobantes, recuperar varias fotos no se detiene en una que falla, y las miniaturas de
lo que se baja de Drive aparecen al llegar.

## Fechas de los recurrentes (D85)

Reportado por el usuario el 20-dic-2026: una regla mensual tenía su próximo cobro cinco meses después, y al activar el
registro automático llegaban avisos de confirmar fechas pasadas. Corregido, con commit `defec9b`, en `main` e instalado. En el
teléfono la regla dañada se corrigió sola al abrir la app, y el usuario lo comprobó. Falta verla registrarse sola el
1-ene-2027.

## Agregar al calendario (D86)

Pedido por el usuario el 20-dic-2026, el primero de cuatro cambios. En el editor de un recurrente de gasto, "Agregar al
calendario" abre Google Calendar (o, si no está, la app de calendario del teléfono) con el evento lleno, sin permisos de
calendario; el monto solo si se activa. Probado en el Xiaomi con Google Calendar el 20-dic-2026. Política 1.4. Commit `d7178cd`, en `main` y en GitHub. En iPhone,
escrito sin compilar y solo desde iOS 17. Detalle en [DECISIONES.md](DECISIONES.md).

## Exportar a Google Sheets (D87)

Pedido por el usuario el 20-dic-2026, el segundo de cuatro cambios. Ajustes › Google Sheets: aviso, permiso `drive.file`,
carpeta y hoja "Hoymoni" en Mi unidad con Movimientos, Resumen y Léeme; "Exportar ahora" y cada semana en segundo plano, como
tarea aparte de las copias y el mismo día. Política 1.5. Commits `d90e3df` y `2959e58`, en `main` y en GitHub (21-dic-2026). Google Cloud listo (API de Sheets y `drive.file`, 21-dic-2026). Probado en
el Xiaomi el 21-dic-2026: primera exportación, formato, Resumen, pestaña propia conservada, la tarea semanal sola el mismo
día que la copia automática (las dos juntas terminaron bien), las dos sin internet (reintentan, ninguna traba a la otra) y la
ida y vuelta .xlsx → importar. De paso se arregló que las pantallas de copias y de la hoja no mostraban lo que hizo la tarea en
segundo plano hasta reiniciar la app. Detalle en [DECISIONES.md](DECISIONES.md).

## Compartir (D88)

Pedido por el usuario el 21-dic-2026, el tercero de cuatro cambios. Compartir una deuda, un préstamo, un gasto compartido,
un movimiento o una compra a cuotas (cuántas van y cuántas faltan) con la hoja del sistema, siempre con vista previa: imagen "Resumen Hoymoni" o texto, ocultar concepto y nombres, y
comprobantes solo si se marcan. Sale de un modelo con solo los campos permitidos (nunca saldos, cuentas, bancos, tarjetas ni
SMS). Con intereses, la compra a cuotas y el préstamo dicen "Intereses que faltan: unos $X (estimado)" y "Capital que
falta" (nunca la tasa); probado en el Xiaomi con datos de prueba que se borraron después. Política 1.6, publicada. Commit `20829cf`, en `main` y en GitHub (21-dic-2026). Detalle en
[DECISIONES.md](DECISIONES.md).

## Accesos directos (D89)

Pedido por el usuario el 21-dic-2026, el cuarto de cuatro cambios. "Agregar gasto" y "Agregar ingreso" al mantener
presionado el ícono (Android e iPhone), y el mosaico "Agregar gasto" en los ajustes rápidos de Android, que se puede agregar
desde Ajustes › Accesos directos. Todos entran por un solo camino, solo dicen "gasto" o "ingreso" y esperan al PIN o la
huella. Sin paquetes ni permisos nuevos. iPhone, escrito pero sin compilar, con un TODO para el Centro de control de iOS 18.
Probado en el Xiaomi; ahí se halló y corrigió que, tras forzar el cierre, podían quedar dos copias de la app. En `main` y
en GitHub (21-dic-2026). Detalle en [DECISIONES.md](DECISIONES.md).

## Pantalla de cada cuenta (D90)

Pedido por el usuario el 21-dic-2026. Tocar una cuenta de dinero en Cuentas abre su pantalla: el saldo sobre su color, lo
que entró y salió este mes (y, de eso, ingresos y gastos según Informes), Gasto/Ingreso/Transferir, sus tarjetas débito
con su color (tocar una filtra sus movimientos) y los movimientos por mes con filtros. El editor queda en la barra. Sin
cambios en la base ni en permisos. En `main`, en GitHub e instalada (22-dic-2026). Detalle en [DECISIONES.md](DECISIONES.md).

## Presupuestos con el aspecto de Informes (D91)

Pedido por el usuario el 22-dic-2026. "Presupuestos del mes" en Inicio y la pantalla Presupuestos usan la barra y la tarjeta
de Informes (verde bien, roja desde el 80 %), con la misma tarjeta liviana: sombra como imagen y sin recorte. En `main`,
en GitHub e instalado (22-dic-2026). Detalle en [DECISIONES.md](DECISIONES.md).

## Sugerencias y versión en Ajustes (D92)

Pedido por el usuario el 22-dic-2026: "Envíanos tus sugerencias" abre su Google Forms (sin nombre ni correo; la app no le
pasa datos), con la política 1.7; y "Versión 1.0.0" al final de Ajustes, leída de la app instalada. Hasta publicar, la
versión es 1.0.0. Falta, ya acordado: "Califica Hoymoni" al publicar. En `main`, en GitHub e instalado (22-dic-2026); el usuario
confirmó que el formulario abre y no recopila correos. Detalle en [DECISIONES.md](DECISIONES.md).

## Más monedas y tasas de referencia (D93)

Pedido por el usuario el 22-dic-2026, primera de tres entregas (D94: bandera en Inicio; D95: recorrido inicial de siete
pantallas). 28 monedas con bandera y un selector con buscador; tasas de referencia de los bancos centrales (en Colombia,
la TRM) por medio de Frankfurter, una vez al día, que se proponen pero nunca reemplazan la que escribe la persona.
Base v15 y política 1.8. En `main`, en GitHub e instalado (22-dic-2026). Detalle en [DECISIONES.md](DECISIONES.md).

## Bandera de la moneda principal en Inicio (D94)

Pedido por el usuario el 22-dic-2026, segunda entrega: "🇨🇴 COP" en la barra de Inicio, junto al nombre; al tocarla se
elige la moneda principal sin cambiar ningún movimiento. En `main`, en GitHub e instalado (22-dic-2026). Detalle en
[DECISIONES.md](DECISIONES.md).

## Recorrido inicial de siete pantallas (D95)

Pedido por el usuario el 22-dic-2026, tercera entrega: bienvenida (lo que hace la app, en secciones desplegables), cuenta
de Google, perfil, monedas, cuentas y saldos, preferencias y PIN. Cada paso de configuración se puede omitir y se
completa después en su apartado; Inicio muestra "Termina de configurar" a quien omitió las cuentas. Sin cambios en la
base ni en permisos. En `main` y en GitHub (22-dic-2026). Detalle en [DECISIONES.md](DECISIONES.md).

## Bancos según el país y llave Bre-B (D96)

Pedido por el usuario el 22-dic-2026: el selector de entidad propone los bancos y billeteras más conocidos del país de
la moneda principal (35 países, con chip para cambiarlo) y conserva "Otra entidad"; las cuentas en pesos guardan, si se
quiere, su llave Bre-B. Base v16 y política 1.9. En `main`, en GitHub e instalado (22-dic-2026). Detalle en
[DECISIONES.md](DECISIONES.md).

## El avatar presenta "Movimientos detectados" (D97)

Pedido por el usuario el 22-dic-2026: en Inicio, sin nada por revisar, el avatar saluda y explica en un globo que en
"Movimientos detectados" se revisan los pagos que llegan por SMS. Sale como máximo 3 veces, hasta tocarlo o cerrarlo, y
no sale si ya abrió la bandeja. Base v17. En `main`, en GitHub e instalado (22-dic-2026). Detalle en
[DECISIONES.md](DECISIONES.md).

## "Agregar al calendario" en todos los pagos que se repiten (D98)

Pedido por el usuario el 22-dic-2026: en los recurrentes nuevos ("Guardar y agregar al calendario"), en la cuota de
cada préstamo y en el día de pago de cada tarjeta. Política 1.10. En `main`, en GitHub e instalado (22-dic-2026). Detalle en
[DECISIONES.md](DECISIONES.md).

## Préstamos siempre a la vista en Inicio (D99)

Pedido por el usuario el 22-dic-2026: la sección "Préstamos" de Inicio sale siempre, con "Agregar préstamo" si no hay,
el total por moneda y "Cuota vencida" en la fila. Solo muestra los préstamos de Cuentas. En `main`,
en GitHub e instalado (22-dic-2026). Detalle en [DECISIONES.md](DECISIONES.md).


## Avances de tarjeta de crédito (D100)

Pedido por el usuario el 22-dic-2026: sección "Avances" en cada tarjeta, con simulación, comisión (cobrada por la
tarjeta o descontada), plan de cuotas que se ve también en Recurrentes, calendario e informe. Base v18, política 1.11.
En `main` e instalado (23-dic-2026). Detalle en [DECISIONES.md](DECISIONES.md).

## Aporte fijo a ahorros (D101)

Pedido por el usuario el 22-dic-2026: aportes semanales, quincenales (15 y fin de mes) o mensuales entre cuentas propias,
sin metas, que esperan confirmación en "Por confirmar"; historial por fecha, "Terminar" que conserva lo ahorrado y
"Destinado al ahorro" en Informes. Base v19, política 1.12. En `main` e instalado (23-dic-2026).

## Escanear el QR de la factura electrónica (D102)

Pedido por el usuario el 23-dic-2026: "Escanear factura electrónica" en el registro de un gasto (cámara o imagen/PDF,
ML Kit en el teléfono), gasto lleno para revisar, aviso si la factura ya está, y el comercio recordado por NIT. El permiso
de cámara se pide por función, también en "Tomar foto" de Comprobantes. Base v20, política 1.13. En `main` e instalado
(23-dic-2026): lee desde una pantalla; en papel, el QR debe verse nítido (la pantalla lo dice). Sigue D103 (recibos con OCR).

## Leer recibos y pantallazos sin QR (D103)

Pedido por el usuario el 23-dic-2026: tiquetes sin QR, pantallazos de Nequi o Daviplata y PDF, leídos con ML Kit en el
teléfono. En el mismo escáner: "Foto del recibo", "Galería" y "Archivo o PDF"; sin QR se lee el texto (total, fecha, NIT,
comercio; "Recibiste" abre un ingreso). Nada se guarda solo. El lector de texto lo trae Google Play (APK de 37,6 MB en
vez de 49,5). Base v20 sin cambios, política 1.14. En `main` e instalado (23-dic-2026). Arreglos tras probarlo con un
comprobante real (23-dic-2026): ML Kit arranca una sola vez (`MlKitStarter`), un error inesperado muestra un resumen
corto en toda la app, los retiros en cajero son transferencias a efectivo, y en la detección automática las palabras
que dicen qué pasó mandan sobre "pago" o "transferencia". En `main` e instalados.

## Recurrentes con tarjeta débito y bolsillo de la tarjeta (D104)

Pedido por el usuario el 23-dic-2026: "Se cobra en" la cuenta o una de sus tarjetas débito; "Manejar aparte" una tarjeta
con su bolsillo, como en Nequi (apagado por defecto; el saldo total no cambia); "Pagos recurrentes" en la pantalla de cada
cuenta y "Por cuenta y tarjeta" en Recurrentes. Las tarjetas de crédito siguen aparte. Base v21, política sin cambios.
En `main` e instalado (23-dic-2026); probado por el usuario en el teléfono.

## Desglose de la deuda y pantalla de cada deuda (D105)

Pedido por el usuario el 23-dic-2026: tocar "Deuda" (o "Te deben") en Inicio abre "Deudas", con el mismo total desglosado
en tarjetas de crédito, préstamos del banco y personas, y con qué cuenta o persona tiene que ver cada una. Cada deuda
con una persona tiene su pantalla: con quién, de qué cuenta salió el dinero y su historial. Solo muestra; base v21 y
política sin cambios. En `main` e instalado (23-dic-2026); probado por el usuario en el teléfono.

## Cuatro por mil (D106)

Pedido por el usuario el 24-dic-2026: "Aplicar cuatro por mil (4×1.000)" en gastos, ingresos y transferencias en pesos,
apagado por defecto, calculado al 0,4 % y corregible. Se guarda aparte del valor original y ya va en los saldos; en
Informes es gasto, en su propia porción, y en Excel y Sheets lleva sus columnas. Base v22, política 1.15. En
`main` e instalado el 24-dic-2026; probado en el teléfono por el usuario y por Claude (sin guardar nada).

## Cada notificación abre lo suyo (D107)

Pedido por el usuario el 24-dic-2026 como regla importante: al tocar un aviso se abre donde está lo que hay que
revisar o cambiar (Google Sheets, Copias de seguridad, la tarjeta, el préstamo…); si no, la pestaña más cercana.
Instalado el 24-dic-2026. Falta que el usuario lo vea con avisos reales mientras usa la app: recurrentes,
tarjeta, préstamo y copia semanal (los de Sheets y Drive solo salen tras varias fallas). En
`main` desde el 24-dic-2026.

## Avatares nuevos (D108)

Pedido por el usuario el 24-dic-2026, primero de tres cambios: avatares nuevos (D108), logros (D109) y recorrido
inicial (D110). Los cuatro avatares salen de un solo archivo hecho por el usuario, con esqueleto, 13 animaciones y
variantes con teléfono o trofeo; el visor sigue siendo el propio. Se revisaron los 4 en el teléfono, en una copia
aparte: recorrido, Inicio, Ajustes y widgets. El usuario encontró una pierna que se veía cortada en el último paso
del recorrido; quedó arreglada y con su prueba. En `main` e instalado el 24-dic-2026. Con D109 se rehicieron también
las seis imágenes de respaldo del widget, que aún eran del modelo anterior.

## Logros (D109)

Segundo de los tres cambios. Los 8 logros acordados, la pantalla Logros (desde Ajustes) y la celebración con el
trofeo en Inicio, una sola vez; se pueden apagar. Base v23 y política 1.16. Probado en el teléfono en una copia
aparte (celebración, Logros, Ajustes y que no se repite al volver a abrir). En `main` e instalado el 24-dic-2026:
al abrirla, la app pide aceptar la política 1.16.

## Recorrido inicial con lo que hace la app (D110)

Tercero de los tres cambios. Después de la bienvenida, seis pantallas por tema (registrar sin escribir, pagos,
entender el dinero, más control, siempre a mano y seguro, y logros), con el avatar con el teléfono o con el trofeo
donde tienen que ver; luego la configuración de siempre. 13 pasos. Probado en el teléfono en una copia aparte. En
`main` e instalado el 24-dic-2026. Con esto quedan hechos los tres cambios del 24-dic-2026 (D108–D110).

## Logros de Descubre Hoymoni y el trofeo en Inicio (D111)

12 logros nuevos que dan a conocer lo que hace la app (todos los propuestos menos "Viajero"), 20 en total en dos grupos,
con "Probar" en los que faltan. En Inicio, una tarjeta con el trofeo en 3D del archivo de los avatares, cuántos lleva y
el siguiente por descubrir; Logros sigue en Ajustes. Sin cambio de base de datos ni de política. Cada logro tiene su
prueba en la de su función. Probado en el teléfono en una copia aparte; en `main` e instalado el 24-dic-2026.

## Pendientes y limitaciones abiertas

- iOS ya lleva la moneda de ícono (D65), pero conserva el arranque anterior a D64 (solo Android por ahora).
- Si se compila en otro PC hay que volver a poner `google-services.json` en `android/app/` (descargarlo de
  la consola de Firebase); sin él, "Continuar con Google" avisa que no está disponible.
- La app no lee `.xls` (Excel 97-2003); el recorrido muestra solo XLSX y CSV (D57).
- "Guardar en Google Drive" no puede confirmar que Drive terminó de subir la copia (sin API, D56).
- La integridad de una copia cifrada solo se comprueba después de la contraseña (AES-GCM, D56).
- Antes de publicar en Play Store: crear la llave de firma propia y agregar su SHA-1/SHA-256 en Firebase
  (si no, Google rechaza el inicio de sesión en esa versión).
- Copias cifradas: el cifrado y descifrado corren en Dart (`cryptography`); con muchos comprobantes una
  copia grande puede tardar. `cryptography_flutter` acelera PBKDF2/AES en Android, pero usa el plugin
  Kotlin de Gradle que futuras versiones de Flutter rechazarán: vigilar su actualización.
- El bloqueo depende del reloj del teléfono: cambiar la hora puede acortar una espera tras fallos.
- Si el almacenamiento seguro (Keystore) falla, la app abre sin bloqueo (decisión D46).
- Si la base no abre, la pantalla de error ofrece Reintentar, pero aún no restaurar una copia desde ahí
  (D59).
- Antes de publicar en Play Store: ver [LANZAMIENTO.md](LANZAMIENTO.md).
- Las herramientas de capturas de `tool/` no hacen parte de las pruebas.
- La base de datos no está cifrada en reposo (depende del cifrado de Android; SQLCipher aplazado, D46).
- Fase 10, revisar en el teléfono: pantallas secundarias (editores, hojas, diálogos) con la paleta nueva,
  en claro y oscuro, y con la letra del sistema grande.
- La cámara y los selectores de comprobantes (canal `finanzas/attachments`): probarlos en el teléfono; en las
  pruebas automáticas se sustituyen.
- Recurrentes (D61): si se crea a mano una regla igual a la cuota de manejo de una tarjeta, la app no la
  reconoce como duplicada (se ve en la sección de cuotas de manejo).
- Deudas con personas: sin recordatorio de vencimiento (se marcan como vencidas en la pantalla).
- Los recurrentes automáticos se registran al abrir la app, no con ella cerrada (D27); quedan con su fecha.
- La importación no admite pagos de tarjeta ni compras a cuotas: esas filas salen como error.
- La tarjeta débito no se puede elegir en las reglas recurrentes ni en el panel de pago de tarjeta (solo
  al editar el movimiento).
- La tabla no fija la primera columna al desplazarse horizontalmente.
- iOS (lista completa en [guia-app-store.md](guia-app-store.md)): canales en Swift y permisos escritos pero **nunca compilados** (no hay Mac). Antes de usar en un
  iPhone: compilar, probar selector, cámara, copia, Face ID, tapar en el selector de apps, notificaciones
  (D49), la pantalla de arranque con el color `LaunchBackground` seguida de la animación de entrada (D64),
  y para Google: agregar `GoogleService-Info.plist` y el esquema de URL (`REVERSED_CLIENT_ID`) en
  `Info.plist` (D56).
- Flutter avisa al compilar que algunos plugins (p. ej. `cryptography_flutter`) aún usan el plugin Kotlin de
  Gradle; funcionan, pero habrá que actualizarlos cuando Flutter deje de aceptarlo.
- Informes queda cerca del límite de fluidez: 8,8 ms por cuadro al deslizar, cuando a 120 Hz el límite es 8,3 (D80).

## Cómo retomar

1. Leer este archivo y `CLAUDE.md`.
2. `git status` y `git log --oneline -3`: confirmar que no hay trabajo sin guardar.
3. `flutter analyze` y `flutter test --concurrency=2 --timeout 60s`: confirmar que todo pasa.
4. Explicar al usuario el plan breve del trabajo y esperar su visto bueno.
5. Al cerrar la fase: pruebas, docs (incluido este archivo), commit; instalar en el teléfono y hacer push
   solo con su permiso.
