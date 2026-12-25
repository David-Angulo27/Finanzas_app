# Periodo de prueba y lanzamiento

Qué falta para publicar Hoymoni en Google Play, al **24-dic-2026**. Marcar cada punto al terminarlo.

## Dónde estamos

La app está terminada y en **periodo de prueba** (D75): el usuario la usa a diario en su teléfono, anota lo que falle y eso
se corrige antes de publicar. La publicación queda para el final.

Ya está listo:

- [x] Permisos explicados antes de pedirlos (D72).
- [x] Política de privacidad, autorización y eliminación de cuenta (D73).
- [x] Datos del responsable en la política y páginas publicadas:
      [política](https://david-angulo27.github.io/Finanzas_app/privacy.html) y
      [eliminar cuenta](https://david-angulo27.github.io/Finanzas_app/delete-account.html).
- [x] Política revisada contra el código: versión 1.2 (D79), publicada e instalada. La 1.3 (D84, comprobantes), en
      `main` desde el 20-dic-2026. La 1.4 (D86, calendario), la 1.5 (D87, Google Sheets) y la 1.6 (D88,
      compartir), en `main` y publicadas desde el 21-dic-2026. De la 1.7 a la 1.16 (D92 a D109), publicadas con cada
      cambio, la última el 24-dic-2026.
- [x] Archivos de iPhone preparados, sin compilar (D74).
- [x] SMS por el permiso oficial y copias automáticas en Drive (D76, D77). Instalado. Los SMS se
      probaron en un teléfono virtual; **falta un SMS real**. Drive se probó con una cuenta real (19-dic-2026).
- [x] Textos para [Play Console](play-console.md) y pasos de [Google Cloud](google-cloud-oauth.md).

## 1. Durante la prueba

- [x] Instalar la última versión: instalación limpia el 11-dic-2026 y actualizada el 24-dic-2026 (hasta D111, los logros de
      Descubre Hoymoni).
- [ ] **Hacer una copia de seguridad** al empezar y repetirla cada semana. Los datos solo están en el teléfono: entrar con
      Google no los recupera.
- [ ] Restaurar una copia al menos una vez, para comprobar que sirve y que se recuerda la contraseña.
- [ ] Registrar todo de verdad: gastos, ingresos, tarjetas, cuotas, préstamos, deudas y recurrentes.
- [ ] Comparar los saldos con los del banco (conciliar) al final de cada semana.
- [x] **SMS (D76):** aviso aceptado, permiso dado y captura encendida.
- [ ] Comprobar que detecta una compra real por SMS con la app abierta y cerrada. Importar los últimos 90 días. Que Google
      Wallet siga funcionando.
- [ ] Marcar un banco que avise desde su app y ver si un pago pequeño llega a la bandeja.
- [x] **Copias en Drive (D77):** activar, hacer una copia y abrirla hasta "Revisar copia" (19-dic-2026).
- [x] **Comprobantes en Drive (D84):** suben y se bajan al restaurar, con la cuenta real (20-dic-2026).
- [x] **Copias en Drive (D77):** comprobar que se haga una automática (21-dic-2026).
- [x] **Recurrentes (D85):** la próxima fecha quedó bien en el teléfono (20-dic-2026).
- [ ] **Recurrentes automáticos (D85):** el 1-ene-2027, al abrir la app, quedan registrados solos con esa fecha.
- [ ] Captura automática: comprobar que sigue conectada después de reiniciar el teléfono.
- [ ] Adjuntar un comprobante con la cámara, uno de la galería y otro desde un archivo; compartirlo y borrarlo desde Ajustes (D84).
- [ ] **Agregar al calendario (D86):** desde un recurrente de gasto, con y sin monto, en el calendario que uses.
- [ ] **Google Sheets (D87):** exportar, ver la hoja en Drive, una actualización semanal sola y desconectar.
- [ ] **Compartir (D88):** una deuda, un préstamo, un gasto compartido, un movimiento y una compra a cuotas, como imagen y
      como texto, por WhatsApp y por correo.
- [ ] **Accesos directos (D89):** el mosaico "Agregar gasto" con el teléfono bloqueado.
- [ ] **Notificaciones (D107):** que cada aviso real abra su lugar mientras se usa la app.
- [ ] **Factura con QR y recibos (D102, D103):** una factura de papel nítida, un tiquete sin QR y un pantallazo de Nequi.
- [ ] **Avances, aporte a ahorros y 4×1.000 (D100, D101, D106):** uno de cada uno con datos reales, y que el saldo cuadre.
- [ ] **Logros (D109, D111):** que se ganen al usar cada función y que la celebración salga una sola vez.
- [ ] **Avatar:** la pierna del personaje en todas las pantallas (recorrido, Inicio, perfil, widgets).
- [ ] Widget "Gastos de hoy": que cambie al registrar y a medianoche.
- [ ] Mirar las pantallas en modo oscuro y con la letra del teléfono grande.
- [ ] Permisos: negar uno y comprobar que la app sigue funcionando; luego darlo en Ajustes › Privacidad y seguridad ›
      Permisos.
- [x] Cerrar sesión y volver a entrar con Google (20-dic-2026): los datos y las copias de Drive siguen ahí.
- [ ] Anotar lo que falle, con esta forma: **qué hacía, qué esperaba, qué pasó**. Con una captura si se puede.

"Eliminar mi cuenta" y "Borrar todos mis datos" **borran de verdad**: probarlos solo con una copia hecha antes.

## 2. Obligatorio para publicar

| # | Qué falta | Quién |
|---|---|---|
| 1 | Cuenta de Google Play, **personal** (unos 25 dólares), con la identidad verificada | Usuario |
| 2 | **12 personas con Android** y sus correos de Gmail, mejor con teléfonos de varias marcas | Usuario |
| 3 | Llave de firma propia, guardada en dos lugares, y sus huellas en Firebase | Los dos |
| 4 | Copia de los datos, reinstalar la app con esa llave y restaurar | Los dos |
| 5 | Ficha de la tienda: textos, ícono, portada y capturas con datos de mentira ([lista](STORE_CHECKLIST.md)) | Claude; capturas, los dos |
| 6 | Video del permiso de SMS, con el [guion](play-console.md), y declaración del permiso | Usuario |
| 7 | Archivo para subir (`flutter build appbundle`) | Claude |
| 8 | Formularios, con los [textos listos](play-console.md) | Usuario |
| 9 | Probar la versión instalada desde Google Play | Usuario |
| 10 | Prueba cerrada: 12 personas, 14 días seguidos | Usuario |
| 11 | Pedir acceso a producción | Usuario |

Los puntos 1 y 2 son los que más se demoran y no estorban la prueba: conviene empezar por ahí.

Antes de subir la versión final, revisar:

- [ ] **El nombre "Hoymoni":** que no lo tenga registrado otra persona (Superintendencia de Industria y Comercio) ni lo use
      otra app de Google Play.
- [x] **Google Cloud:** API de Drive y pantalla de consentimiento **En producción** (19-dic-2026).
- [ ] **Google Cloud:** cliente con la huella de la firma de Google Play, al subir la app ([pasos](google-cloud-oauth.md)).
- [x] **Google Cloud (D87):** API de Sheets encendida y `drive.file` en la pantalla de consentimiento, **En producción**
      (21-dic-2026; [pasos](google-cloud-oauth.md)).
- [x] **GitHub Pages** desde la carpeta `/docs` de `main`; las tres páginas abren (19-dic-2026).
- [ ] **Firebase:** plan gratuito y límites vigentes.
- [ ] **Política de privacidad:** que siga diciendo lo que la app hace. Si cambió, subir su versión. Última revisión contra el
      código: versión 1.16 (D109, 24-dic-2026); D110 y D111 no la cambian.
- [ ] `flutter analyze` y todas las pruebas sin errores, y el número de versión más alto que el anterior.

## 3. Recomendado antes de lanzar

1. ~~Copia automática en Drive~~ (D77), hecha.
2. **Restaurar desde la pantalla de error.** Si la base de datos no abre, hoy solo se puede reintentar (D59).
3. **Probar en otras marcas** (Samsung, Motorola): hasta ahora solo se ha usado en un Xiaomi.

**Riesgo principal:** que Google rechace el permiso de SMS o el acceso a notificaciones. Si pasa, se puede publicar primero
sin la captura automática; pegar el mensaje y todo lo demás no dependen de ella.

### Correcciones de las copias de seguridad (hechas el 19-dic-2026)

La copia siempre guardó **todo**; esto corrige lo que la app decía de ella. Instalado y revisado en el teléfono, salvo el
aviso del comprobante perdido, que solo se comprobó con pruebas automáticas.

- [x] **Resumen al restaurar completo:** también nombra los préstamos, las deudas con personas y las tarjetas débito.
- [x] **Aviso de un comprobante perdido** al crear la copia, no solo al restaurarla.
- [x] **Prueba permanente:** llena todas las tablas, copia, restaura en un "teléfono nuevo" y compara fila por fila, con y
      sin contraseña. Falla si una tabla o una columna nueva no tiene datos de prueba (`test/helpers/full_database.dart`).

### Mejoras pequeñas, si salen en la prueba

Ninguna impide publicar:

- Recordatorio de vencimiento de las deudas con personas.
- Importar pagos de tarjeta y compras a cuotas desde un archivo.
- Elegir la tarjeta débito al pagar una tarjeta de crédito (en los recurrentes ya se puede, D104).
- Fijar la primera columna de la tabla al deslizarla de lado.
- Ajustar los formatos de los bancos con mensajes reales (sin subirlos al repositorio: es público).
- Corregir la herramienta de capturas que se queda esperando
  ([ESTADO.md](ESTADO.md#pendientes-y-limitaciones-abiertas)).
- Ver por qué Inicio y Movimientos tardan unas centésimas más que el 1-dic ([HISTORIAL.md](HISTORIAL.md)).

## 4. Copia automática en Drive

Hecha (D77): cifrada, en la carpeta oculta de la app en el Drive de cada persona, últimas 5. Cómo funciona, en
[DECISIONES.md](DECISIONES.md); qué configurar, en [google-cloud-oauth.md](google-cloud-oauth.md). Cambios en un teléfono no
llegan a otro: no es sincronización.

## 5. Puede esperar

- **iPhone**, que necesita una Mac ([guia-app-store.md](guia-app-store.md)):
  - *corregir:* el PIN sobrevive al desinstalar, "Abrir ajustes" y el correo no funcionan, y con la cámara negada saldría una
    pantalla negra;
  - *decidir:* el ingreso con Google y el botón "Ahora no".
- Las demás limitaciones, en [ESTADO.md](ESTADO.md#pendientes-y-limitaciones-abiertas).
