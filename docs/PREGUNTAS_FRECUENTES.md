# Preguntas frecuentes

Dudas que surgieron durante el desarrollo, con la respuesta que da el código hoy. El detalle de cada decisión
está en [DECISIONES.md](DECISIONES.md).

## ¿Para qué sirve vincular la app con Google?

Hoy, para **identificar** a la persona: saber quién es, saludarla por su primer nombre y pedirle que entre de
nuevo si cierra sesión o Google revoca la sesión (D56).

- **No** guarda ni sube los datos financieros: siguen en el teléfono. Las copias en Drive son aparte y opcionales (D77).
- **No** sincroniza entre teléfonos.
- **No** recupera los datos si se pierde el teléfono; eso solo lo hace una copia de seguridad.

Deja lista la base para una sincronización en la nube, si algún día se decide. Por eso existe "Continuar sin
cuenta", y la app funciona igual sin Google.

## ¿Hoymoni ve la contraseña de Google?

No. La persona elige su cuenta en la ventana de Google del sistema (Credential Manager). Google devuelve un
token de identidad, la app lo cambia por una sesión de Firebase (`signInWithCredential`) y guarda en el
almacenamiento seguro solo que eligió entrar con Google (`account_mode`).

## ¿Qué diferencia hay entre la cuenta de Google, el PIN y la contraseña de la copia?

| | Para qué sirve | Dónde vive | Si se olvida |
|---|---|---|---|
| Cuenta de Google | Identificar a la persona | Google/Firebase; la sesión se recuerda en el teléfono | Se recupera con Google; no afecta los datos |
| PIN (4–6 dígitos) | Que nadie más abra la app | Keystore del teléfono, como huella PBKDF2 (120 000 iteraciones) | No se recupera: borrar los datos de la app y restaurar una copia |
| Contraseña de la copia | Cifrar el archivo (AES-256-GCM, PBKDF2 de 600 000 iteraciones) | En ningún lado. Con copias automáticas, la clave que sale de ella queda en el Keystore | Nadie puede abrir esa copia |

El PIN y el modo de cuenta no viajan en las copias. La contraseña de la copia no se guarda, no se envía a
Google, Firebase ni Drive, y no aparece en registros (hay una prueba que lo verifica).

## ¿Qué protege qué?

| Situación | Qué salva los datos |
|---|---|
| Alguien toma el teléfono desbloqueado | El PIN o la huella |
| Se pierde o se cambia el teléfono | Una copia de seguridad (manual o automática en Drive) + su contraseña |
| Alguien saca los archivos del teléfono | El cifrado y el bloqueo del teléfono: la base de datos no lleva uno propio |
| Alguien encuentra el archivo de la copia | La contraseña de la copia (está cifrada) |
| Se desinstala la app por error | Una copia de seguridad + su contraseña |
| Se cierra sesión de Google | Nada que hacer: los datos siguen en el teléfono |

**La copia de seguridad es la única protección contra perderlo todo.** Las automáticas en Drive (D77) la hacen sola.

## ¿Qué copias quedan dentro del teléfono?

Antes de restaurar, la app guarda una copia de lo que había, por si se quiere deshacer. Quedan las últimas 3, en la carpeta
privada y sin contraseña, porque no salen de ahí (D45, D79). Se borran con "Borrar todos mis datos" o al desinstalar.

## Si elimino un movimiento, ¿desaparece de todas partes?

En la app deja de contar enseguida y se borra del todo a los 30 días, con sus comprobantes (D76). Pero una copia de seguridad
guarda lo que había ese día: puede seguir dentro de las copias hechas antes, hasta que se borren.

## ¿Cuánto ocupan los comprobantes y cómo libero ese espacio?

Ajustes › Comprobantes y almacenamiento (D84) muestra el total y cuánto hay por mes, en imágenes y en archivos. Se puede borrar uno,
varios o un mes completo: se borra el comprobante, no el movimiento. Los de movimientos eliminados salen aparte y se borran solos a
los 30 días.

## ¿Los comprobantes se suben a Google Drive?

Solo si activas las copias automáticas, y se pueden dejar por fuera. Cada uno se sube cifrado y una sola vez. Cuentan en el espacio de
la cuenta de Google, el mismo de Gmail y Google Fotos; la pantalla de copias dice cuánto ocupan.

## ¿La hoja de Google Sheets va cifrada?

No (D87). Es una hoja normal en tu Drive, para verla y usarla: la protege tu cuenta de Google. La app solo puede abrir los
archivos que ella crea (`drive.file`), no el resto de tu Drive. Las copias de seguridad, en cambio, siempre van cifradas.

## ¿Qué ve quien recibe lo que comparto?

Solo lo que muestra la vista previa (D88): por ejemplo, el monto, la fecha y cuántas cuotas faltan. Nunca saldos, cuentas,
bancos, tarjetas ni SMS. El concepto y los nombres se pueden ocultar, y los comprobantes solo van si los marcas.

## ¿La foto de una factura o un recibo sale del teléfono?

No (D102, D103). El QR y el texto se leen en el teléfono, sin internet. Lo leído solo llena el registro: revisas y guardas tú.
La imagen queda como comprobante y la puedes quitar. El texto leído no se guarda.

## ¿El bolsillo de una tarjeta débito mueve mi dinero?

No (D104). Solo aparta una parte del saldo de la cuenta para esa tarjeta, como un bolsillo de Nequi. El saldo de la cuenta, el
total de Cuentas y los informes no cambian. Viene apagado: todo unificado hasta que eliges "Manejar aparte".

## ¿Los logros cuentan cuánto gasto?

No (D109, D111). Celebran hábitos y la primera vez que usas una función. Ninguno muestra importes ni premia gastar o usar
crédito. Solo se guarda cuáles ganaste, cuántas veces y cuándo, en el teléfono.

## Si restauro una copia sin comprobantes, ¿pierdo los del teléfono?

No. Se conservan los que sean de un movimiento de la copia. En otro teléfono, esos movimientos quedan sin sus archivos.

## Si cambio de teléfono y entro con Google, ¿aparecen mis datos?

**No.** Firebase solo guarda quién eres; tus cuentas y gastos están únicamente en el teléfono. Para pasarlos:

1. En el teléfono viejo: Ajustes › Copias de seguridad › **Crear copia de seguridad**, con contraseña, y guardarla en
   Google Drive.
2. En el nuevo: instalar Hoymoni, descargar la copia y usar **Restaurar copia**.

El PIN se crea de nuevo. Si tenías activadas las copias automáticas, en el nuevo entra a Ajustes › Copias de seguridad ›
**Restaurar una copia de Google Drive**, con la misma cuenta de Google y la contraseña de la copia (D77).

## ¿Cerrar sesión borra los datos?

No (decisión del usuario en D56): si cerrar sesión borrara datos, alguien sin copia podría perderlo todo.

## ¿Cómo se borran los datos o se elimina la cuenta?

En Ajustes › Privacidad y seguridad (D60, D73). "Borrar todos mis datos" deja la app como recién instalada y no toca la cuenta de
Google. "Eliminar mi cuenta" (solo si entró con Google) elimina la cuenta de Hoymoni en Firebase y luego
borra los datos; si no puede eliminar la cuenta (por ejemplo, sin internet), no borra nada. En ambos casos
hay que escribir BORRAR y, si hay PIN, ingresarlo. Las copias automáticas de Drive se borran si se marca la casilla (D77); las
guardadas a mano en Drive u otra carpeta no se tocan.

## ¿Por qué la app no confirma que la copia quedó en Drive?

Pasa con la copia **manual**; las automáticas sí lo comprueban (D77). "Guardar en Google Drive" abre la app de Drive del sistema en vez de usar la API de Drive: no pide permisos
ni otro inicio de sesión. La contrapartida es que Drive no le dice a Hoymoni si terminó de subir el archivo.

## ¿Por qué no hay `firebase_options.dart`?

En Android, la configuración oficial es `android/app/google-services.json` con el plugin de Gradle. Ese
archivo está fuera del repositorio (que es público), y el plugin solo se aplica si existe. Sin él, la app
compila y "Continuar con Google" explica que no está disponible. `firebase_options.dart` solo haría falta
para web o escritorio, y llevaría las claves al repositorio.

## ¿Firebase cobrará cuando la app sea pública?

Solo se usa Authentication. En el plan gratuito (Spark), sin tarjeta registrada, no puede cobrar: al pasar
el límite diario de inicios de sesión, Google los rechaza ese día. Revisar los límites vigentes en la consola
de Firebase antes de publicar.

## ¿Qué falta para publicar en Play Store?

La lista completa, con quién hace cada cosa, está en [LANZAMIENTO.md](LANZAMIENTO.md). En resumen: la cuenta de Google
Play, la llave de firma, la ficha de la tienda, los formularios y la prueba cerrada con 12 personas.

## ¿La llave de firma es lo mismo que el cifrado?

No:

| Qué es | Para qué sirve | ¿Hecho? |
|---|---|---|
| Cifrado de las copias | Protege la copia de seguridad con una contraseña | Sí |
| PIN y huella | Bloquean la entrada a la app | Sí |
| Huellas SHA en Firebase | Permiten entrar con Google. Hoy son las de la llave de prueba | Sí, falta agregar las definitivas |
| **Llave de firma** | Le demuestra a Google Play que las actualizaciones son del dueño | **No** |

El cifrado protege los datos; la llave de firma no esconde nada, solo prueba quién hizo la app. Si se pierde, no se puede
actualizar: por eso se guarda en dos lugares.

## ¿Por qué no se importan archivos `.xls`?

La app lee `.xlsx` y `.csv`, no el formato antiguo de Excel 97–2003. Un `.xls` se rechaza con un mensaje que
pide guardarlo como `.xlsx` o `.csv`. Por eso el recorrido inicial muestra solo XLSX y CSV (D57).

## ¿Por qué no se puede editar el saldo de una cuenta?

Los saldos se derivan del saldo inicial más las partidas. Si no coinciden con el banco, la **conciliación**
registra la diferencia como un ajuste con su motivo (D39).

## ¿Por qué la tarjeta de crédito no suma al dinero disponible?

Su saldo es una deuda. Comprar con tarjeta es gasto y sube la deuda sin tocar el disponible; pagarla baja la
cuenta y la deuda a la vez y no es un gasto nuevo (D19).
