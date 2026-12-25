# Finanzas App — guía para Claude

App de finanzas personales **local-first** en Flutter/Dart (Android primero, preparada para iOS).
Fuente de verdad: base de datos SQLite local vía Drift. Sin backend, sincronización ni nube; Firebase solo para
el inicio de sesión con Google (Authentication, opcional, D56), que no sube datos. Opcional: copias cifradas en el Drive de la persona (D77).

Prioridad: 1) integridad financiera 2) funcionalidad 3) arquitectura 4) seguridad 5) usabilidad 6) diseño visual.

## Estado del proyecto

**Al empezar, leer [`docs/ESTADO.md`](docs/ESTADO.md)**: fases hechas y pendientes, próxima fase, limitaciones
abiertas y cómo retomar. Actualizarlo al cerrar cada fase. No empezar una fase nueva sin que el usuario lo pida.

### Qué falta (24-dic-2026)

**Periodo de prueba** (D75): el usuario usa la app y anota lo que falle. **Al retomar: preguntar qué falló y corregir eso
primero.** Los SMS por el permiso oficial (D76) y las copias en Drive (D77) están en `main` e instalados; Drive ya sube,
descarga y abre una copia con una cuenta real, también con comprobantes, y la automática ya se vio (21-dic-2026); faltan un SMS real y, el
1-ene-2027, los recurrentes automáticos registrándose solos (D85). Los pasos exactos, en "Retomar aquí" de `docs/ESTADO.md`. La lista completa, con quién hace cada cosa, está en [`docs/LANZAMIENTO.md`](docs/LANZAMIENTO.md); marcar ahí lo
que se termine y mantener este resumen al día.

1. **Para publicar en Google Play:** cuenta de desarrollador, 12 personas para la prueba cerrada de 14 días, llave de firma,
   ficha de la tienda, formularios y video ([`docs/play-console.md`](docs/play-console.md)) y versión final.
2. **Para las copias en Drive en la versión de la tienda:** el cliente de la firma de Google Play (lo demás ya está)
   ([`docs/google-cloud-oauth.md`](docs/google-cloud-oauth.md)).
3. **Recomendado antes de lanzar:** restaurar una copia desde la pantalla de error, y probar en otras marcas de teléfono.
4. **iPhone:** todo lo que necesita una Mac ([`docs/guia-app-store.md`](docs/guia-app-store.md)).

Ya hecho, no repetir: permisos con explicación, política de privacidad con datos y páginas publicadas, eliminación de cuenta,
correcciones de las copias de seguridad (19-dic-2026), política 1.2 revisada contra el código, publicada e instalada (D79).
La 1.3 (comprobantes, D84), en `main` desde el 20-dic-2026. Comprobantes con sus cuatro arreglos y fechas de los recurrentes
(D85), en `main` e instalados el 20-dic-2026. Revisión de salud (20-dic-2026): más fluido y limpieza, en `main` e instalada;
lo que quedó por decidir, en `docs/ESTADO.md`. Calendario (D86), Google Sheets (D87), compartir (D88) con la política 1.6
publicada, y los emojis de la tabla de Datos: en `main` e instalados el 21-dic-2026.
El cuarto cambio, accesos directos a "Agregar gasto" (D89): en `main` e instalado el 21-dic-2026; falta probar el
mosaico con el teléfono bloqueado. La pantalla propia de cada cuenta (D90): en `main` e instalada el 22-dic-2026.
Presupuestos con el aspecto de Informes (D91): en `main` e instalado el 22-dic-2026.
Sugerencias (Google Forms) y versión en Ajustes (D92), con la política 1.7 publicada: en `main` e instalado el 22-dic-2026.
Más monedas (28, con bandera) y tasas de referencia de Frankfurter (D93), base v15 y política 1.8: en `main` e instalado el
22-dic-2026. Bandera y código de la moneda principal en Inicio (D94): en `main` e instalado el 22-dic-2026. Recorrido
inicial de siete pantallas con configuración (D95): en `main` el 22-dic-2026. Bancos según el país y llave Bre-B (D96),
base v16 y política 1.9 publicada: en `main` e instalado el 22-dic-2026. El avatar que presenta "Movimientos
detectados" en Inicio (D97), base v17: en `main` e instalado el 22-dic-2026. "Agregar al calendario" en todos los pagos que se repiten (D98),
política 1.10 publicada: en `main` e instalado el 22-dic-2026. Préstamos siempre a la vista en Inicio (D99): en
`main` e instalado el 22-dic-2026. Avances de tarjeta (D100), base v18 y política 1.11: en
`main` e instalado el 23-dic-2026. Aporte fijo a ahorros (D101), base v19 y política 1.12: en
`main` e instalado el 23-dic-2026. Escanear el QR de la factura electrónica (D102), base v20 y política 1.13: en `main` e
instalado el 23-dic-2026. Leer recibos y pantallazos sin QR (D103), con el lector de Google Play y política 1.14: en
`main` e instalado el 23-dic-2026. Recurrentes con tarjeta débito, bolsillo opcional de la tarjeta y pagos de cada
cuenta (D104), base v21: en `main` e instalado el 23-dic-2026. Desglose de la deuda en "Deudas" y pantalla de cada
deuda con una persona (D105): en `main` e instalado el 23-dic-2026. Cuatro por mil (4×1.000) opcional en gastos, ingresos y
transferencias en pesos (D106), base v22 y política 1.15: en `main` e instalado el 24-dic-2026. Cada notificación abre su pantalla (D107): en
`main` e instalado el 24-dic-2026; falta verlo con avisos reales mientras se usa la app. Los cuatro avatares en un
solo archivo con animaciones (D108): en `main` e instalado el 24-dic-2026. Logros (D109), base v23 y política 1.16:
en `main` e instalado el 24-dic-2026. Recorrido inicial con seis pantallas de lo que hace la app y el avatar con el
teléfono o el trofeo (D110): en `main` e instalado el 24-dic-2026. Logros de Descubre Hoymoni (12 más, 20 en total) y la
tarjeta del trofeo en Inicio (D111): en `main` e instalado el 24-dic-2026. Documentación y guía del desarrollador al día
hasta D111 (24-dic-2026).

## Comandos

Flutter está en `C:\Users\davis\Desktop\flutter\bin` (en el PATH de usuario).

- Generar código Drift: `dart run build_runner build`
- Análisis: `flutter analyze` (debe quedar en "No issues found!")
- Pruebas: `flutter test --timeout 60s`
- Nueva versión de esquema: subir `schemaVersion`, luego `dart run drift_dev make-migrations`
- Ejecutar en el teléfono: `flutter run`

## Reglas no negociables

- Dinero siempre como `int` en unidad mínima (`Money`). Nunca `double`.
- Nunca combinar monedas distintas sin conversión explícita (importe original + moneda + tasa).
- Los saldos se **derivan** de saldo inicial + partidas. Nunca se edita un saldo a mano; las diferencias se corrigen con un ajuste registrado.
- Lógica financiera solo en `lib/domain/` (Dart puro, sin Flutter), con pruebas. Los widgets no calculan saldos.
- Operaciones que tocan varias tablas → dentro de `db.transaction(...)`.
- Registros con historial (cuentas, categorías…) se archivan, no se borran.
- Cambios de esquema solo con migración + `make-migrations`; nunca editar una versión de esquema ya creada.
- Toda regla financiera nueva lleva su prueba en `test/domain/`.
- Un movimiento con comprobantes se registra con `AttachmentDrafts.record` (D84). Un ZIP nunca se descomprime en la app.
- Tabla o columna nueva → su dato de prueba en `test/helpers/full_database.dart`, para comprobar que la copia de seguridad la guarda.
- Del grupo SMS, solo `RECEIVE_SMS` y `READ_SMS`; nunca leer notificaciones de apps de mensajes. Ningún dato de un mensaje sale del teléfono.
- Lo que se comparte con otras apps sale solo de `ShareSummary` (D88), nunca del movimiento o la deuda completos: sin
  saldos, cuentas, bancos, tarjetas ni SMS, y siempre con vista previa.
- De Google Drive, `drive.appdata` para las copias (cifradas siempre) y `drive.file` para Google Sheets (D87); nunca
  `drive`, `drive.readonly` ni `spreadsheets`.
- Si cambia qué datos se usan: política (`privacy_policy.dart`), subir su versión y `dart run tool/legal_pages.dart`.
- Nunca guardar números completos de tarjeta/cuenta, contraseñas ni credenciales bancarias.
- Repo **público**: nunca subir bases de datos, backups, exportaciones, datos reales ni imágenes con derechos.
- Importar desde `package:material_ui/material_ui.dart` (Flutter 3.50 separó Material del SDK), no `package:flutter/material.dart`.
- Pantalla nueva: `GlassAppBar` con `extendBodyBehindAppBar: true` y `PageListView` (D80). La letra sale del tema, nunca descargada.
- Toda notificación, al tocarla, abre donde está lo que hay que revisar o cambiar (`ReminderTarget` +
  `reminderRoute`, D107); si no es práctico, la pestaña más cercana. Cada aviso nuevo lleva su destino y su prueba.
- Colores solo desde `lib/app/theme/` (`AppPalette`, `ColorScheme`, `FinanceColors`). No usar `ColorScheme.fromSeed` ni colores sueltos en widgets.

## Documentación

Mantener al día `docs/` (arquitectura, modelo de datos, reglas financieras, decisiones) cuando cambie algo relevante.

## Hot reload (regla del plugin oficial dart-flutter)

Al editar `.dart` bajo `lib/` con la app en ejecución: localizar la app con las herramientas del servidor MCP de Dart
y ejecutar `hot_reload` (cambios de UI) o `hot_restart` (estado global, `initState`, `main()`).
No hacerlo para cambios fuera de `lib/` ni para cambios solo de comentarios.
