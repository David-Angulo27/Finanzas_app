# Google Cloud: permisos de Drive y Sheets, y páginas web

Lo que hay que configurar una vez para que funcionen las copias automáticas en Drive (D77) y la exportación a Google Sheets
(D87). **Sin los pasos 1 a 4, al activarlas sale un error** y la app sigue haciendo copias a mano y exportando a Excel. Consola: <https://console.cloud.google.com>. Usar el
**mismo proyecto** de Firebase de Hoymoni. Los nombres de los menús pueden variar un poco.

## 1. Encender las API de Drive y de Sheets

**APIs y servicios › Biblioteca › Google Drive API › Habilitar.** Hecho para las copias (D77).

**APIs y servicios › Biblioteca › Google Sheets API › Habilitar.** Nuevo para la exportación a Google Sheets (D87). Sin ella,
"Exportar a Google Sheets" crea la carpeta y la hoja, pero no puede escribirla y dice que Google Sheets no está disponible.

## 2. Publicar las páginas (GitHub Pages)

En GitHub, en el repositorio: **Settings › Pages › Build and deployment**.

1. *Source*: **Deploy from a branch**.
2. *Branch*: **main** y carpeta **/docs**. Guardar.
3. Esperar unos minutos y abrir en el celular, sin iniciar sesión:
   - <https://david-angulo27.github.io/Finanzas_app/> (página de inicio)
   - <https://david-angulo27.github.io/Finanzas_app/privacy.html>
   - <https://david-angulo27.github.io/Finanzas_app/delete-account.html>

**Hecho el 19-dic-2026.** Las direcciones viejas (`/legal/politica-privacidad.html` y `/legal/eliminar-cuenta.html`) ya no
abren: si se pusieron en algún formulario, cambiarlas por las nuevas.

Las páginas se hacen con `dart run tool/legal_pages.dart`: no editarlas a mano.

## 3. Pantalla de consentimiento

**Google Auth Platform** (antes "Pantalla de consentimiento de OAuth").

| Campo | Qué poner |
|---|---|
| Nombre de la app | Hoymoni |
| Correo de asistencia | El mismo de la política |
| Logo | El ícono de Hoymoni, cuadrado, de 120 × 120. Ponerlo activa la verificación de marca (paso 5) |
| Página principal | `https://david-angulo27.github.io/Finanzas_app/` |
| Política de privacidad | `https://david-angulo27.github.io/Finanzas_app/privacy.html` |
| Condiciones del servicio | Vacío |
| Dominio autorizado | `david-angulo27.github.io` |
| Tipo de usuario | **Externo** |
| Correo del desarrollador | El mismo de la política |

**Acceso a los datos (scopes):** agregar **solo** estos dos:

- `https://www.googleapis.com/auth/drive.appdata`, para las copias: ver, crear y borrar solo los archivos de la propia app en
  su carpeta oculta.
- `https://www.googleapis.com/auth/drive.file`, para Google Sheets (D87): ver y cambiar solo los archivos que crea la app (la
  carpeta y la hoja "Hoymoni"). Agregarlo con **Agregar o quitar permisos** y buscar "drive.file"; si no aparece, pegarlo en
  **Agregar permisos manualmente**. Guardar.

No agregar `drive`, `drive.readonly` ni `spreadsheets`: la app no los pide y `drive` y `drive.readonly` son restringidos
(exigen una auditoría de seguridad). Los de identidad (`openid`, `email`, `profile`) son los del ingreso con Google.

## 4. Clientes de Android

**Clientes › Crear cliente › Android.** Uno por cada firma, todos con el paquete `com.hoymoni.app`:

| Cliente | De dónde sale el SHA-1 |
|---|---|
| Hoymoni pruebas | `cd android` y `./gradlew signingReport`, variante *debug*. Es la firma de la app instalada hoy |
| Hoymoni subida | La llave de firma propia, cuando se cree: `keytool -list -v -keystore <archivo>` |
| Hoymoni Google Play | Play Console › Integridad de la app › **Certificado de la clave de firma de la app** |

- Si la huella ya está en Firebase, el cliente ya existe: no crear otro. **La de la app instalada hoy ya está** (comprobado el
  19-dic-2026): para probar las copias basta con los pasos 1, 2, 3 y 5.
- El más olvidado es el de Google Play. Sin él, la versión de la tienda no puede entrar con Google ni usar Drive.
- No descargar ni subir secretos al repositorio. `google-services.json` tampoco se sube.

## 5. Ponerla en producción

**Público › Publicar app.** Debe decir **En producción**.

- En modo **Prueba** solo entran las personas anotadas en la lista y el permiso vence a los 7 días: las copias dejarían de
  subirse cada semana.
- `drive.appdata` y `drive.file` no son permisos sensibles ni restringidos, así que no deberían pedir la revisión de
  permisos. Confirmar en la consola que los dos aparezcan como **no sensibles**.
- **Antes del lanzamiento**, revisar que siga **En producción** y no en **Prueba**: en Prueba el permiso vence a los 7 días
  y la hoja dejaría de actualizarse cada semana, igual que las copias.
- Si la consola pide **verificar la marca** (por el logo o el nombre), tocar **Preparar para la verificación** y enviarla. Hay
  que demostrar que la página es tuya en [Google Search Console](https://search.google.com/search-console), con la cuenta
  dueña del proyecto. Mientras tanto la app funciona, pero puede no mostrar el logo.

## 6. Comprobarlo en el teléfono

1. Ajustes › Copias de seguridad › activar las copias automáticas. La pregunta de Google debe hablar solo de **los datos de
   configuración de la propia app** en Drive, no de todos los archivos.
2. "Hacer una copia ahora": debe cambiar la fecha de la última copia.
3. En un computador, Drive › Configuración › **Administrar apps**: debe salir Hoymoni con datos ocultos.
4. "Restaurar desde Drive" hasta la vista previa, sin confirmar.
5. Con las copias desactivadas y borradas, Hoymoni ya no debe tener datos ocultos en esa lista.

Google Sheets (D87):

1. Ajustes › Google Sheets › "Exportar a Google Sheets". Primero sale el aviso de Hoymoni; al aceptar, la pregunta de Google
   debe hablar solo de **los archivos que esta app crea o abre**, no de todos tus archivos.
2. En Drive debe aparecer la carpeta **Hoymoni** con la hoja **Hoymoni** dentro: pestañas Movimientos, Resumen y Léeme.
3. "Desconectar Google Sheets": la hoja se queda en Drive. Si las copias automáticas están activas, el acceso de Google se
   queda (lo comparten); si no, Hoymoni sale de myaccount.google.com/permissions.

| Si sale… | Revisar |
|---|---|
| No se pudo dar permiso | El SHA-1 y el paquete del paso 4 |
| Drive rechazó la copia | Que la API de Drive esté encendida (paso 1) |
| "Google Sheets no está disponible" al exportar | Que la API de Sheets esté encendida (paso 1) |
| Deja de funcionar a los 7 días | Que esté En producción (paso 5) |
