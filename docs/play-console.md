# Play Console: textos listos para copiar

Respuestas para los formularios de Google Play, según lo que hace el código al **24-dic-2026** (hasta D111). Si la app
cambia, hay que revisarlas. El orden de los pasos está en [guia-play-console.md](guia-play-console.md).

Google decide si aprueba el permiso de SMS: estos textos lo explican, no lo garantizan. Los nombres del formulario pueden
variar un poco.

## 1. Declaración de permisos de SMS

**Contenido de la app › Permisos sensibles › Permisos de SMS y registro de llamadas.**

| Campo | Respuesta |
|---|---|
| Permisos declarados | `RECEIVE_SMS` y `READ_SMS`. Ningún otro del grupo |
| Uso principal | **Administración de dinero basada en SMS** (*SMS-based money management*) |
| ¿Es una función principal? | Sí: es el registro automático de gastos que presenta la descripción de la tienda |
| ¿Es la app de SMS predeterminada? | No |

### Para qué se usa (función principal)

> Hoymoni es una app de finanzas personales. Su función principal es registrar automáticamente las compras, retiros,
> pagos e ingresos que el banco notifica por SMS. Cuando llega un SMS de un banco, la app lee en el propio teléfono el
> valor, el comercio, la fecha y los últimos 4 dígitos, y propone el movimiento. Nada se registra sin que la persona lo
> confirme.
>
> RECEIVE_SMS se usa para leer el SMS del banco cuando llega, también con la app cerrada. READ_SMS se usa solo si la
> persona toca "Importar mis mensajes bancarios de los últimos 90 días", para empezar con sus movimientos recientes.

### Por qué no hay otra forma

> En Colombia muchos bancos avisan cada compra por SMS y no ofrecen una conexión que una app independiente pueda usar.
> SMS Retriever y SMS User Consent sirven para códigos de verificación de un solo uso, no para recibir los avisos de un
> banco a lo largo del tiempo. Hoymoni no lee los SMS por otros medios: el acceso a notificaciones se limita a Google
> Wallet y a apps de bancos, y las apps de mensajes están bloqueadas en el código. Registrar a mano o pegar el mensaje
> siguen disponibles para quien no da el permiso, pero no reemplazan el registro automático.

### Cómo se usan los datos

> Los mensajes se procesan solo en el teléfono. La app descarta los códigos de verificación y los mensajes que no son de
> bancos. Guarda únicamente el tipo, el valor, la moneda, el comercio, los últimos 4 dígitos y la fecha; no guarda el
> texto completo. Si un mensaje no se entiende bien, guarda un fragmento de hasta 160 caracteres con los datos sensibles
> tapados, que se borra al confirmar o descartar. Los mensajes no se envían a ningún servidor, no se venden y no se usan
> para publicidad, créditos ni perfiles. Antes de pedir el permiso, la app muestra un aviso con esta información y un
> botón "Aceptar y continuar". La persona puede apagar la función o quitar el permiso cuando quiera.

### La misma declaración en inglés, si la revisión la pide

> Hoymoni is a personal finance app. Its core feature is automatically logging the purchases, withdrawals, payments and
> income that the user's bank notifies by SMS (SMS-based money management). RECEIVE_SMS reads a bank SMS when it arrives.
> READ_SMS is used only when the user taps "Import my bank messages from the last 90 days". Messages are processed on the
> device only and are never sent to any server. One-time codes and non-bank messages are discarded. The app stores only the
> type, amount, currency, merchant, last 4 digits and date, not the full text. A prominent disclosure with affirmative
> consent is shown before each permission request, and the app works without the permissions.

## 2. Guion del video (30 a 60 segundos)

Grabar la pantalla del teléfono con **datos de mentira**: otro perfil, montos inventados y ningún mensaje real a la vista.
Sirve subirlo a YouTube como "No listado". Para el SMS, enviarlo desde otro teléfono.

Mensaje de ejemplo: `Banco Ejemplo: Compra por $45.900 en MERCADO CENTRAL con tarjeta *1234 el 19/12/2026 14:32.`
Si la app lo descarta por venir de un número de teléfono, usar el de un banco con los datos tapados.

| Segundos | Qué se ve | Texto en pantalla |
|---|---|---|
| 0–8 | Inicio de Hoymoni y la bandeja "Movimientos detectados" | "Hoymoni registra las compras que tu banco avisa por SMS" |
| 8–22 | Ajustes › Captura automática › encender los SMS. Sale el aviso completo; dejarlo quieto unos 5 segundos | "Aviso antes del permiso" |
| 22–28 | Tocar **Aceptar y continuar** y luego **Permitir** en la pregunta de Android | "La persona acepta y da el permiso" |
| 28–42 | Con la app cerrada, llega el SMS del banco y sale el aviso de Hoymoni | "El mensaje se lee en el teléfono" |
| 42–52 | Abrir el movimiento, revisar y tocar Confirmar; se ve en la lista | "Nada se registra sin confirmar" |
| 52–60 | El botón de importar los últimos 90 días y su aviso | "Importar es opcional" |

Para el **acceso a notificaciones** conviene otro video igual: el aviso, los ajustes de Android y un pago de Google Wallet.

## 3. Seguridad de los datos

Google llama "recopilar" a enviar datos **fuera del teléfono**. Lo que se procesa solo en el teléfono no se declara.

### Preguntas generales

| Pregunta | Respuesta |
|---|---|
| ¿Recopila o comparte datos? | **Sí**, por el inicio de sesión con Google |
| ¿Todos se cifran en tránsito? | **Sí** |
| ¿Cómo se crea la cuenta? | **OAuth** (Google) |
| URL para eliminar la cuenta | <https://david-angulo27.github.io/Finanzas_app/delete-account.html> |
| ¿Se pueden borrar datos sin eliminar la cuenta? | **No**: lo único que recibimos es la cuenta |
| Política de privacidad | <https://david-angulo27.github.io/Finanzas_app/privacy.html> |

### Cada tipo de dato

| Dato | ¿Recopilado? | ¿Compartido? | ¿Opcional? | Finalidad | ¿Cifrado en tránsito? | ¿Se puede borrar? |
|---|---|---|---|---|---|---|
| Nombre | Sí | No | Sí | Administración de la cuenta | Sí | Sí |
| Correo electrónico | Sí | No | Sí | Administración de la cuenta | Sí | Sí |
| ID de usuario | Sí | No | Sí | Administración de la cuenta | Sí | Sí |
| Otra información personal (enlace a la foto de Google) | Sí | No | Sí | Administración de la cuenta | Sí | Sí |
| SMS o MMS | **No** | No | — | Se leen solo en el teléfono | — | — |
| Información financiera | **No** (nota 1) | No | — | Se queda en el teléfono | — | — |
| Fotos (comprobantes) | **No** (nota 1) | No | — | Se quedan en el teléfono | — | — |
| Archivos y documentos (comprobantes: PDF, Word, Excel, texto, XML, ZIP) | **No** (nota 1) | No | — | Se quedan en el teléfono | — | — |
| Contactos | No | No | — | No se piden; los nombres de las deudas los escribe la persona | — | — |
| Ubicación | No (nota 2) | No | — | No se pide | — | — |
| Actividad en la app | No | No | — | Sin analítica | — | — |
| Diagnóstico y rendimiento | No (nota 4) | No | — | Sin reportes de fallos | — | — |
| ID del dispositivo u otros | No (notas 3, 4 y 5) | No | — | — | — | — |

### Casos dudosos

1. **La copia cifrada en el Drive de la persona.** Sale del teléfono, pero cifrada con una contraseña que solo ella
   conoce, a su propia cuenta y porque ella lo activa. Nosotros no la recibimos ni podemos leerla. Google exceptúa lo que
   va cifrado de extremo a extremo, ilegible para el desarrollador y para terceros. **Recomendación: no declararla.** Si la
   revisión no está de acuerdo, marcar "Otra información financiera", "Fotos" y "Archivos y documentos": recopilados,
   opcionales, no compartidos, finalidad "Funcionalidad de la app". Desde D84 cada comprobante va en su propio archivo,
   también cifrado; Google solo ve cuántos hay, cuánto pesan y cuándo se subieron. La política 1.3 lo dice.
   **Permisos de fotos y videos:** no aplica. La app usa el selector de fotos de Android y no pide `READ_MEDIA_IMAGES` ni
   acceso a los archivos. Desde D102 sí declara `CAMERA`, que no es un permiso de fotos: lo pide al abrir el escáner de
   facturas o "Tomar foto", con su explicación, y lo que ve la cámara se procesa en el teléfono y no se graba.
2. **La dirección IP que ve GitHub** al descargar los formatos de los bancos. No va con ningún dato de la persona, no se
   usa para ubicarla y nosotros no la recibimos. **Recomendación: no declararla como ubicación**; la política sí lo dice.
3. **Firebase Authentication.** Según su página oficial, recoge siempre la IP, el agente de usuario y el identificador de la
   app en Firebase, para seguridad y para evitar abusos; y, según el uso, nombre, correo e ID de usuario. Todo va cifrado.
   En Hoymoni solo ocurre si la persona entra con Google: Firebase no arranca al abrir la app. La lista de Google no tiene
   una casilla para la IP. No encontramos una página equivalente para el ingreso con Google: **volver a buscarla el día de
   llenar el formulario**.
4. **ML Kit (Gemini Nano).** El texto se procesa en el teléfono. Su página oficial dice que la librería puede enviar datos
   del dispositivo, de la app, métricas y errores para diagnóstico. Hoymoni quita del manifiesto el componente que los
   envía (`TransportBackendDiscovery`), y por eso se responde **No**. Es una decisión nuestra sobre cómo quedó compilada la
   app, no algo que Google confirme. Para ser más prudente se puede declarar "Diagnóstico" e "ID del dispositivo" como
   recopilados, opcionales, finalidad "Estadísticas".
5. **La marca del teléfono y el ahorro de batería** (D78). La app los mira para mostrar los pasos que evitan que la captura se
   detenga. No los guarda ni los envía, así que no se declaran. La política 1.2 lo dice.
6. **Agregar al calendario** (D86). La app abre la app de calendario del teléfono con el evento lleno; no pide permisos de
   calendario, no lee el calendario y no recibe nada. Lo que la persona guarde queda en su calendario. **No se declara.** La
   política 1.4 lo dice.
7. **Exportar a Google Sheets** (D87). Si la persona lo activa, sus movimientos van, sin cifrar, a una hoja de su propio
   Google Drive, directo desde el teléfono a su cuenta de Google. Nosotros no tenemos servidores ni recibimos nada. Para
   Play, "recopilar" es que los datos salgan del teléfono hacia el desarrollador o un tercero, y aquí la persona los envía a
   su propia cuenta porque lo pide, como cuando exporta un archivo. **Recomendación: no declararlo.** Si la revisión no
   está de acuerdo, marcar "Otra información financiera": recopilada, opcional, no compartida, finalidad "Funcionalidad de
   la app". La política 1.5 lo dice, con cada columna y el Uso Limitado de las API de Google. En la **verificación de Google
   Cloud**, `drive.file` es un permiso no sensible.
8. **Compartir** (D88). La persona elige qué compartir y con qué app, ve antes una vista previa y la envía con la hoja de
   compartir del sistema. Nosotros no recibimos nada. Google excluye de "compartir" lo que la persona envía porque lo
   pide, a quien elige. **No se declara.** La política 1.6 lo dice.
9. **Sugerencias con Google Forms** (D92). La app solo abre el enlace del formulario en el navegador, sin datos de la
   persona; lo que ella escriba lo recibe Google Forms, en la cuenta del responsable. El formulario no pide nombre ni
   correo. **No se declara** como recopilado por la app (lo envía la persona, fuera de la app). La política 1.7 lo dice.
10. **Tasas de referencia de Frankfurter** (D93). Una petición igual para todas las personas (las monedas del catálogo),
    sin datos de la persona ni identificadores. Frankfurter ve la IP, como GitHub en la nota 2. **No se declara.** Se apaga
    en Ajustes › Tasas guardadas. La política 1.8 lo dice.
11. **Escanear facturas y leer recibos** (D102, D103). El QR y el texto se leen en el teléfono con ML Kit, sin internet; la
    imagen no se envía. El lector de texto es el de Google Play (`play-services-mlkit-text-recognition`), al que aplica la
    nota 4. El CUFE, el NIT y el número de la factura se guardan en el teléfono. **No se declara.** Políticas 1.13 y 1.14.
12. **Llave Bre-B, avances, ahorro, 4×1.000 y logros** (D96 a D111). Se guardan en el teléfono y en la copia cifrada; no
    salen de otra forma. **No se declaran.** La llave Bre-B no sale en lo que se comparte (D88).

## 4. Ficha de la tienda

**Descripción breve** (máximo 80 caracteres):

> Registra solo las compras que tu banco avisa por SMS. Tus finanzas, contigo.

**Primer párrafo de la descripción completa.** Debe presentar los SMS como función principal:

> Hoymoni registra automáticamente tus gastos a partir de los SMS de tu banco: lee el aviso de la compra en tu teléfono,
> reconoce el valor y el comercio, y te propone el movimiento para que lo confirmes. Tú decides si lo activas. Los mensajes
> no salen de tu teléfono y su texto completo no se guarda.

Después, lo demás: tarjetas y cuotas, préstamos, presupuestos, informes, Google Wallet y copias cifradas en tu Drive.
Una de las primeras capturas debe mostrar un movimiento detectado por SMS.

## 5. Público objetivo

**Solo mayores de 18 años.** No marcar ninguna franja menor. "¿Podría atraer a niños?": **No**.

## Fuentes

- [Permisos de SMS y registro de llamadas](https://support.google.com/googleplay/android-developer/answer/10208820)
- [Seguridad de los datos](https://support.google.com/googleplay/android-developer/answer/10787469)
- [Datos que usa Firebase](https://firebase.google.com/docs/android/play-data-disclosure) y
  [su privacidad](https://firebase.google.com/support/privacy)
- [Datos que usa ML Kit](https://developers.google.com/ml-kit/android-data-disclosure)
