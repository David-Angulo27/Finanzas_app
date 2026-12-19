# Periodo de prueba y lanzamiento

Qué falta para publicar Hoymoni en Google Play, al **11-dic-2026**. Marcar cada punto al terminarlo.

## Dónde estamos

La app está terminada y en **periodo de prueba** (D75): el usuario la usa a diario en su teléfono, anota lo que falle y eso
se corrige antes de publicar. La publicación queda para el final.

Ya está listo:

- [x] Permisos explicados antes de pedirlos (D72).
- [x] Política de privacidad, autorización y eliminación de cuenta (D73).
- [x] Datos del responsable en la política y páginas publicadas:
      [política](https://david-angulo27.github.io/Finanzas_app/legal/politica-privacidad.html) y
      [eliminar cuenta](https://david-angulo27.github.io/Finanzas_app/legal/eliminar-cuenta.html).
- [x] Archivos de iPhone preparados, sin compilar (D74).

## 1. Durante la prueba

- [x] Instalar la última versión: instalación limpia el 11-dic-2026 y actualizada el 19-dic-2026.
- [ ] **Hacer una copia de seguridad** al empezar y repetirla cada semana. Los datos solo están en el teléfono: entrar con
      Google no los recupera.
- [ ] Restaurar una copia al menos una vez, para comprobar que sirve y que se recuerda la contraseña.
- [ ] Registrar todo de verdad: gastos, ingresos, tarjetas, cuotas, préstamos, deudas y recurrentes.
- [ ] Comparar los saldos con los del banco (conciliar) al final de cada semana.
- [ ] Captura automática: comprobar que detecta pagos de verdad y que sigue conectada después de reiniciar el teléfono.
- [ ] Adjuntar un comprobante con la cámara y otro desde un archivo.
- [ ] Widget "Gastos de hoy": que cambie al registrar y a medianoche.
- [ ] Mirar las pantallas en modo oscuro y con la letra del teléfono grande.
- [ ] Permisos: negar uno y comprobar que la app sigue funcionando; luego darlo en Ajustes › Privacidad y seguridad ›
      Permisos.
- [ ] Cerrar sesión y volver a entrar con Google.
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
| 6 | Video corto del acceso a notificaciones, por si Google lo pide | Usuario |
| 7 | Archivo para subir (`flutter build appbundle`) | Claude |
| 8 | Formularios, con las respuestas de la [guía](guia-play-console.md) | Usuario |
| 9 | Probar la versión instalada desde Google Play | Usuario |
| 10 | Prueba cerrada: 12 personas, 14 días seguidos | Usuario |
| 11 | Pedir acceso a producción | Usuario |

Los puntos 1 y 2 son los que más se demoran y no estorban la prueba: conviene empezar por ahí.

Antes de subir la versión final, revisar:

- [ ] **El nombre "Hoymoni":** que no lo tenga registrado otra persona (Superintendencia de Industria y Comercio) ni lo use
      otra app de Google Play.
- [ ] **Pantalla de consentimiento de Google** (Google Cloud › Google Auth Platform): que esté **En producción**. En modo de
      prueba limita quién puede entrar.
- [ ] **Firebase:** plan gratuito y límites vigentes.
- [ ] **Política de privacidad:** que siga diciendo lo que la app hace. Si cambió, subir su versión.
- [ ] `flutter analyze` y todas las pruebas sin errores, y el número de versión más alto que el anterior.

## 3. Recomendado antes de lanzar

1. **Copia automática en Drive** (abajo). Muchas personas no harán la copia manual y perderían todo al cambiar de teléfono.
2. **Restaurar desde la pantalla de error.** Si la base de datos no abre, hoy solo se puede reintentar (D59).
3. **Probar en otras marcas** (Samsung, Motorola): hasta ahora solo se ha usado en un Xiaomi.

**Riesgo principal:** que Google rechace el acceso a notificaciones. Si pasa, se puede publicar primero sin la captura
automática; lo demás no depende de ella.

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
- Elegir la tarjeta débito en los recurrentes y al pagar una tarjeta de crédito.
- Fijar la primera columna de la tabla al deslizarla de lado.
- Ajustar los formatos de los bancos con mensajes reales (sin subirlos al repositorio: es público).
- Corregir la herramienta de capturas que se queda esperando
  ([ESTADO.md](ESTADO.md#pendientes-y-limitaciones-abiertas)).
- Ver por qué Inicio y Movimientos tardan unas centésimas más que el 1-dic ([HISTORIAL.md](HISTORIAL.md)).

## 4. Copia automática en Drive (planeada, sin programar)

Aplazada por el usuario el 11-dic-2026: primero la prueba. Lo propuesto:

- Se activa una vez en Ajustes › Copias de seguridad: permiso de Google y una contraseña.
- Una copia cifrada al día como máximo, al abrir la app, si hubo cambios y hay Wi-Fi. Se conservan 7, y una vieja solo se
  borra cuando la nueva quedó subida.
- En una carpeta visible, "Hoymoni", con el permiso `drive.file`: la app solo ve los archivos que creó. La carpeta oculta
  se borra si la persona desconecta la app de Drive.
- En un teléfono nuevo, al entrar con Google, se ofrece restaurar. **Una instalación nueva no sube nada antes de preguntar.**
- Sin librerías nuevas: `google_sign_in` autoriza y `HttpClient` sube el archivo.
- El usuario activa la API de Drive y pone la pantalla de consentimiento **En producción**: en modo de prueba el permiso
  vence a los 7 días.
- Cambia la política de privacidad. Cambios en un teléfono no llegan al instante a otro: no es sincronización.

## 5. Puede esperar

- **iPhone**, que necesita una Mac ([guia-app-store.md](guia-app-store.md)):
  - *corregir:* el PIN sobrevive al desinstalar, "Abrir ajustes" y el correo no funcionan, y con la cámara negada saldría una
    pantalla negra;
  - *decidir:* el ingreso con Google, el botón "Ahora no" y el respaldo de iCloud.
- Las demás limitaciones, en [ESTADO.md](ESTADO.md#pendientes-y-limitaciones-abiertas).
