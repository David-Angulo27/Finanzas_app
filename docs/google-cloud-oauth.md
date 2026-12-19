# Google Cloud: permiso de Drive y páginas web

Lo que hay que configurar una vez para que funcionen las copias automáticas en Drive (D77). **Sin los pasos 1 a 4, al
activarlas sale un error** y la app sigue haciendo copias a mano. Consola: <https://console.cloud.google.com>. Usar el
**mismo proyecto** de Firebase de Hoymoni. Los nombres de los menús pueden variar un poco.

## 1. Encender la API de Drive

**APIs y servicios › Biblioteca › Google Drive API › Habilitar.**

## 2. Publicar las páginas (GitHub Pages)

En GitHub, en el repositorio: **Settings › Pages › Build and deployment**.

1. *Source*: **Deploy from a branch**.
2. *Branch*: **main** y carpeta **/docs**. Guardar.
3. Esperar unos minutos y abrir en el celular, sin iniciar sesión:
   - <https://david-angulo27.github.io/Finanzas_app/> (página de inicio)
   - <https://david-angulo27.github.io/Finanzas_app/privacy.html>
   - <https://david-angulo27.github.io/Finanzas_app/delete-account.html>

**Cuidado:** hoy se publica desde la raíz. Al cambiar a `/docs`, las direcciones viejas (`/legal/politica-privacidad.html`
y `/legal/eliminar-cuenta.html`) dejan de abrir. Si ya se pusieron en algún formulario, cambiarlas por las nuevas. Primero
hay que subir estos archivos a `main`; después, cambiar la carpeta.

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

**Acceso a los datos (scopes):** agregar **solo** `https://www.googleapis.com/auth/drive.appdata`. Ver, crear y borrar solo
los archivos de la propia app en su carpeta oculta. No agregar `drive`, `drive.file` ni `drive.readonly`: la app no los pide
y exigirían más revisión. Los de identidad (`openid`, `email`, `profile`) son los del ingreso con Google.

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
- `drive.appdata` no es un permiso sensible ni restringido, así que no debería pedir la revisión de permisos. Confirmar en
  la consola que aparezca como **no sensible**.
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

| Si sale… | Revisar |
|---|---|
| No se pudo dar permiso | El SHA-1 y el paquete del paso 4 |
| Drive rechazó la copia | Que la API de Drive esté encendida (paso 1) |
| Deja de funcionar a los 7 días | Que esté En producción (paso 5) |
