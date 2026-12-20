# Captura automática de movimientos (D66)

Detecta gastos e ingresos en los SMS del banco y en las notificaciones de Google Wallet y de apps de bancos, y los deja en la bandeja
**Movimientos detectados**. Se construyó en 7 fases; el estado está al final.

## Reglas que no se negocian

1. **Nada se descuenta solo.** Un movimiento detectado no toca saldos, presupuestos ni informes hasta que el
   usuario lo confirma.
2. **Dos bandejas que no se mezclan:** "por confirmar" de los recurrentes (la de siempre) y "Movimientos
   detectados".
3. **El texto del mensaje no se guarda ni sale del teléfono.** Vive en memoria mientras se lee (`RawCapture`,
   cuyo `toString` no lo muestra). Solo se guardan los campos leídos.
4. **Sin logos de Google** ni su combinación de colores: "Google Wallet" aparece solo como texto.

## Recorrido de un mensaje

```
TransactionSource → RawCapture → CapturePipeline → ExtractedTransaction → bandeja (DetectedTransaction)
```

Todo en `lib/domain/capture/` (Dart puro):

| Capa | Qué hace | Archivo |
|---|---|---|
| 0 | Descarta códigos, solicitudes de verificación y pagos rechazados, y lo que no parece de un banco, sin guardar nada | `security_filter.dart`, `bank_signal.dart` |
| 1 | Plantillas: primero las enseñadas, luego las descargadas, luego las de la app | `parser_template.dart` |
| 2 | Palabras clave y reglas generales | `generic_extractor.dart`, `field_finders.dart` |
| 3 | IA del teléfono, si la hay | `device_ai.dart` |
| 4 | "Enséñale a la app": crea plantillas para la capa 1 | `template_teacher.dart` |

**Códigos (D78):** la palabra "clave" sola no descarta, porque los bancos terminan sus avisos con "no compartas tu clave". Se
descarta si hay de 4 a 8 dígitos sueltos cerca de código, clave, OTP, token, PIN o verificación, o si pide confirmar algo que aún
no pasó ("autoriza la compra…"). Antes se apartan los números conocidos: importes, fechas, tarjetas, teléfonos, comprobantes y
locales.

Antes de las plantillas, un SMS o un aviso solo sigue si parece de un banco (`BankSignal`): código corto o nombre de una
entidad, y palabras como "compra", "tarjeta" o "cuenta". Si lo manda un número de teléfono se exige más. Los mensajes
personales y la publicidad se descartan. Lo pegado a mano siempre se intenta leer.

`CapturePipeline.read` es la única entrada y solo usa Dart: recibe el texto y, si se sabe, el remitente. Más adelante la
usará un atajo de iPhone (App Intent).

### Confianza

- **Alta:** una plantilla leyó importe y comercio, y hay 4 dígitos (o viene de Google Wallet).
- **Media:** plantilla sin alguno de esos datos, o reglas generales o IA con importe y comercio.
- **Baja:** el resto. Solo aquí se guarda un fragmento del mensaje, ya tapado: sin saldos, números largos,
  enlaces ni correos. Se borra al confirmar o descartar.

### Tipos

Gasto, ingreso, **retiro** y **pago de tarjeta**. Los dos últimos no son gastos (reglas de la app): un retiro
pasa dinero a efectivo y el pago de una tarjeta baja una deuda. Contarlos como gasto duplicaría lo gastado.

## La bandeja

`lib/features/capture/`. La tarjeta violeta de Inicio abre `/inicio/detectados`.

- **"¿Cómo llegan aquí?"**, arriba: en tres líneas, que la toma es automática o manual y que es privada. Con algo
  por revisar empieza cerrado.
- **Sugerencias** (`capture_suggester.dart`): la cuenta sale de los últimos 4 dígitos de las cuentas y tarjetas;
  la categoría, de lo que el usuario pidió recordar del comercio y luego de una lista de comercios comunes
  (`merchant_catalog.dart`). Se calculan al mostrar, no se guardan. Si dos cuentas tienen los mismos dígitos no
  se adivina.
- **Confirmar** registra la operación y cierra el movimiento en la misma transacción: si algo falla, sigue en
  la bandeja, y no se puede confirmar dos veces. Si falta un dato, el botón dice "Completar" y abre el
  registro de siempre ya lleno.
- **Confirmar varios**: solo los de confianza alta y completos, con un resumen antes.
- **Descartar**: 30 días en "Descartados"; luego se borran solos al abrir la app.

**Compartir** (Android): `ShareActivity` recibe el texto, lo deja en memoria y abre la app; `AppShell` lo toma por
el canal `finanzas/capture` cuando la app ya está lista. Se entrega una sola vez y no se lee hasta que el usuario
toca "Leer mensaje". Es una pantalla aparte para que Android no abra la app dos veces.

## SMS (Android, D76)

| Archivo | Qué hace |
|---|---|
| `SmsReceiver` | Recibe el SMS, une sus partes y lo pasa a `CaptureHub`. Funciona con la app cerrada y con dos SIM |
| `HoldWorker` | Mantiene el proceso vivo mientras Dart lee. **No lleva el texto** |
| `SmsInbox` | Solo al importar los últimos 90 días: no abre mensajes de números de teléfono |
| `MessagingApps` | Reconoce las apps de mensajes para bloquear sus notificaciones |

- Permisos: `RECEIVE_SMS` y `READ_SMS`, ningún otro del grupo. Antes sale el aviso destacado (`permission_texts.dart`,
  `disclosure_page.dart`): solo "Aceptar y continuar" acepta.
- Al actualizar desde una versión anterior los SMS quedan apagados y se invita **una vez** a dar el permiso.
- Qué responder en Google Play: [play-console.md](play-console.md).

## Notificaciones de otras apps (Android)

```
CaptureListenerService → CaptureHub (memoria) → Dart: captureSyncProvider (app abierta)
                                              → Dart: captureMain (app cerrada, sin pantalla)
```

- `CaptureListenerService` mira **qué app** publicó la notificación antes de tocar su contenido. Solo sigue con
  Google Wallet y las apps de bancos elegidas; las demás se ignoran sin leerlas. Las de mensajes están bloqueadas aunque
  alguien las agregue a la lista.
- `CaptureHub` guarda el mensaje **en memoria**. Con la app cerrada arranca Dart sin pantalla unos segundos
  (`lib/app/background_capture.dart`), que lo lee, guarda los campos y se apaga. Por eso nunca hace falta dejar
  el texto escrito para después. Sin sondeos.
- Con la app cerrada no se crea ni se migra la base de datos: si hace falta, el mensaje se pierde.
- `CaptureSettings` es una copia de los ajustes para el servicio; la app la actualiza sola
  (`captureSyncProvider`). Los ajustes verdaderos están en `capture_preferences`.
- El permiso ("Acceso a notificaciones") se explica antes de pedirlo (D72), y sin él la captura no se enciende. Si se quita, avisan Ajustes, Captura
  automática y la bandeja.

### Cuando el teléfono la desconecta (D69)

El permiso puede estar dado y la captura, muerta: Xiaomi (MIUI) no deja que Android arranque la app sola si no tiene
**Autoinicio**. Pasa al actualizar la app, al cerrarla desde recientes o si falta memoria.

- **Se reconecta al abrir la app** (`CaptureLink.kt`, `captureBlockProvider`). Desde Android 14 se pide desconectar y
  volver a conectar; en los anteriores Android puede ignorar la petición.
- **Recupera lo perdido:** al conectarse lee los avisos de la última hora que sigan a la vista y sean posteriores al
  último que atendió. De ese solo se guarda la hora. Lo que el usuario ya quitó de la barra no se puede recuperar.
- **Avisa** en Inicio, la bandeja, Ajustes y Captura automática, con un botón a la pantalla donde se arregla.
- Si el Autoinicio está apagado avisa aunque esté conectada, porque volverá a pasar. Saberlo depende de un permiso
  interno de MIUI (10008): si no se puede leer, solo se avisa cuando de verdad no conecta.
- **Guía al encenderla (D78):** `keep_alive_page.dart` explica cómo quitar la optimización de batería y permitir el inicio
  automático según la marca (`phone_brand.dart`). Abre la lista de Android (`ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS`) o, si
  no existe, deja los pasos. Sin `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`. No sale si el teléfono ya está bien configurado.
- **Para comprobarlo:** `adb shell dumpsys activity services com.hoymoni.app` debe mostrar `CaptureListenerService`.

### Duplicados (`capture_dedupe.dart`)

- **Entre fuentes distintas:** mismo importe, los mismos 4 dígitos y menos de 10 minutos → un solo movimiento con las dos
  fuentes. Si a alguno le faltan los dígitos, el comercio no se puede contradecir. Vale también si el primero ya se confirmó o
  descartó.
- **De la misma fuente:** nunca se unen, porque el banco sí puede cobrar dos veces. Volver a leer el mismo mensaje (al
  importar, por ejemplo) no crea otro, y cada mensaje importado corresponde a un solo movimiento.
- **Contra lo anotado a mano:** hasta dos días de diferencia. Pregunta "Es el mismo" o "Es otro" antes de dejar
  confirmar.

### Conciliación con recurrentes (`recurring_matcher.dart`)

Compara cada gasto o ingreso detectado con los recurrentes del mismo tipo y moneda. **Solo pregunta.**

| Qué compara | Puntos |
|---|---|
| Nombre: el del recurrente o uno de sus otros nombres | 50 si es el mismo, 25 si se parece, 15 si el mensaje no lo dice, 0 si es otro |
| Importe | 30 igual, 20 dentro de la tolerancia (5 %), 0 hasta la mitad o el doble (solo con el mismo nombre) |
| Fecha | de 20 (el mismo día) a 5 (en el límite, 5 días) |
| Cuenta | 5 si es la del recurrente |

Desde **45** pregunta. Así, con otro nombre hace falta casi el mismo importe y la misma fecha: si no, cualquier
compra parecería un recurrente. En uno semanal el margen baja a 3 días, para no confundir dos semanas.

- **"Sí, es el mismo"** registra un solo movimiento: es el pago del recurrente, con la fecha del mensaje y la
  cuenta que indican sus 4 dígitos. El recurrente avanza y sale de "Por confirmar". Todo o nada.
- **"No, es otro"** guarda el recurrente en `dismissed_rule_ids`: no se vuelve a sugerir para ese movimiento.
- **Otro importe:** se elige cuál registrar. **Otro nombre:** se ofrece recordarlo. **Varios:** se elige cuál.
- **Ya registrado en ese periodo:** avisa del posible duplicado. Sirve también para los automáticos.
- **Hay uno anterior sin confirmar:** primero hay que registrarlo u omitirlo, porque un recurrente solo lleva la
  cuenta de su próxima fecha.

### Avisos (`capture_notice.dart`, `CaptureNotices.kt`)

Dart decide si se avisa y con qué palabras; Kotlin solo muestra la notificación. Cada clase tiene su canal de
Android, para poder apagarla también desde el teléfono.

| Canal | Cuándo | "Confirmar" |
|---|---|---|
| `captura_sms`, `captura_wallet` | un movimiento nuevo | solo con confianza alta, completo y sin preguntas |
| `captura_match` | parece un recurrente o un duplicado | no |
| `captura_unreadable` | no se leyó bien | no |

- **"Confirmar"** pide desbloquear el teléfono y no abre la app: el toque pasa por `CaptureHub`, que lo registra
  con la app abierta o con Dart sin pantalla. Se vuelve a revisar en ese momento; si algo cambió, no registra
  nada y dice "No se confirmó". Tocarlo dos veces registra uno solo.
- **"Revisar"** (o tocar el aviso) abre ese pendiente, con borde violeta.
- Dos o más se agrupan. Lo que sale de la bandeja pierde su aviso. Pegar un mensaje no avisa.
- Con el teléfono bloqueado se oculta el valor, si así está puesto en los ajustes de Android.
- **Apagar un aviso no apaga la captura.** Sin los de coincidencias queda el aviso normal, sin "Confirmar".

### Bienvenida (`capture_intro.dart`)

Un paso más del recorrido inicial (el octavo), en violeta: "Tus gastos se registran solos, tú decides".
"Activar ahora" explica el permiso y sigue; "Más tarde" sigue sin encender nada. "Omitir" también lo salta.

Quien ya usaba la app la ve **una sola vez** como novedad, con Inicio a la vista: espera a que termine la animación
de entrada y a que se quite el bloqueo, y si la app se abrió por un aviso queda para la próxima. Se anota en
`capture_preferences.intro_seen_at` antes de mostrarla; terminar el recorrido también lo anota. En iOS el paso
habla de pegar el mensaje y no hay novedad.

### Configurar (Ajustes → Captura automática)

Fuentes y permisos, bancos que avisan desde su app (los que no mandan SMS), qué hacer con los que escriben por chat (RCS) o
WhatsApp, la guía para que el teléfono no la detenga, importar los últimos 90 días, últimos 4 dígitos, comercios que recuerda (cambiar u olvidar) y palabras
clave (apagar las de la app o agregar propias). El lector toma los ajustes al leer cada mensaje.

## Plantillas

En `assets/capture/plantillas.json`. Cada una tiene `id`, `issuer` (emisor), `type`, `version`, `pattern` y, si
hace falta, `sources` (de qué fuente) y `match` (texto que debe aparecer en el remitente o en el mensaje).

El patrón es una expresión regular con los grupos `amount`, `merchant`, `last4` y `date`. Atajos:
`{amount}`, `{merchant}`, `{last4}` y `{end}` (dónde termina un comercio). Si el patrón no captura los 4 dígitos
o la fecha, se buscan en el resto del mensaje. Se valida al cargarla: largo máximo y sin repeticiones anidadas,
que podrían trabar el teléfono.

**Descargadas** (`template_updater.dart`): el mismo archivo, desde la rama `main` del repositorio. Una vez por
semana si la captura está encendida, o con "Buscar formatos nuevos". La petición no lleva ningún dato. Si algo
falla o una sola plantilla está mal se rechaza todo y sirven las que había. De un mismo `id` manda la `version`
mayor: **para corregir una plantilla hay que subirle la versión**.

### Enseñar un formato

En un pendiente de confianza baja, o al pegar un mensaje que no se entendió, aparece "Enseñar formato". El
usuario toca cuál es el valor (obligatorio), el comercio y los 4 dígitos.

- La plantilla guarda **solo las palabras que rodean cada dato**, no el mensaje; los números de alrededor se
  vuelven "un número".
- Antes de guardarla se prueba: tiene que leer justo lo que se señaló.
- Si el mensaje nombra al emisor, la plantilla solo vale para los que también lo nombren; y solo para la fuente
  de donde llegó.
- Desde la bandeja se enseña con el fragmento tapado. Si el valor quedó tapado se aprende dónde va, y ese
  pendiente se completa a mano.
- Se olvidan en Formatos y palabras clave. La capa 0 siempre va primero.

## IA del teléfono (capa 3)

Gemini Nano por ML Kit (`DeviceAi.kt`), en los pocos teléfonos Android que lo traen. Nunca un modelo en la nube.

- **Cuándo:** confianza baja, o un mensaje pegado que no se entendió. Nunca lo sensible, ni un SMS que no parece de
  un banco. Android no lo permite en segundo plano: lo que llega con la app cerrada se repasa al abrir la bandeja,
  con el fragmento tapado. También sugiere la categoría de un comercio que nadie conoce (se olvida al cerrar).
- **Qué se le cree:** un JSON con justo las claves pedidas y solo los datos que de verdad están en el mensaje. Se le
  muestra tapado. Nunca queda con confianza alta.
- **Android 7:** la librería pide Android 8; se declara `overrideLibrary` y `DeviceAi.kt` no la toca en los
  anteriores.
- **Sin telemetría:** la librería envía estadísticas de uso a Google. El manifiesto quita el componente que las
  envía (`TransportBackendDiscovery`) y el que la arranca al abrir la app. **No quitar esas líneas.**

## Diagnóstico

Captura automática → Diagnóstico: mensajes por capa y plantillas por origen, sin textos. Solo en compilaciones de
desarrollo.

## Formatos incluidos

Los formatos incluidos son aproximados, hasta que el usuario traiga mensajes reales. **Nunca** subir un mensaje
real sin cambiarle nombres, números y valores: el repositorio es público.

## Agregar una fuente (finanzas abiertas)

El Decreto 368 de 2026 abre la puerta a consultar los movimientos directamente al banco. Para sumarlo:

1. Una clase `OpenFinanceSource` que implemente `TransactionSource` y un valor nuevo en `CaptureSource`.
2. Si entrega campos ya separados, crea `ExtractedTransaction` sin pasar por el lector.
3. Nada más cambia: cae en la misma bandeja, con la misma búsqueda de duplicados y la misma confirmación.

## Privacidad y copias

La base de datos no está cifrada (SQLite normal), así que esta tabla tampoco: la protege el almacenamiento
privado de Android. Los pendientes viajan en las copias de seguridad como cualquier otro dato.

## Estado

| Fase | Contenido | Estado |
|---|---|---|
| 1 | Colores, modelo de datos (esquema v10), lector por capas 0-2 | ✅ |
| 2 | Bandeja, pegar y compartir un mensaje | ✅ |
| 3 | Notificaciones de otras apps, permiso, duplicados | ✅ |
| 4 | Conciliación con recurrentes | ✅ |
| 5 | Avisos, campana, Notificaciones, Captura automática, copia semanal | ✅ |
| 6 | Pantalla de bienvenida | ✅ |
| 7 | IA del teléfono, "Enséñale a la app", plantillas descargables, diagnóstico | ✅ |
| D76 | SMS por el permiso oficial, importar 90 días, notificaciones solo de Wallet y bancos | ✅ probado en un teléfono virtual; falta un SMS real |
