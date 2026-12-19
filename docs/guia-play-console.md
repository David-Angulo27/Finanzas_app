# Guía para publicar Hoymoni en Google Play

> **Los textos y respuestas al día están en [play-console.md](play-console.md)** (SMS, video, seguridad de los datos y ficha).
> Esta guía explica los pasos y el orden.

Qué responder en Play Console y en qué orden. Las respuestas salen de lo que la app hace hoy: si cambia, hay que
revisarlas. La lista general está en [LANZAMIENTO.md](LANZAMIENTO.md). Play Console está en <https://play.google.com/console>; los nombres pueden variar un poco.

## 1. Antes de entrar a Play Console

- [x] Llenar los datos y publicar las dos páginas: [legal/README.md](../legal/README.md). Hecho el 11-dic-2026.
- [ ] Crear la **llave de firma** propia. Hoy la app se firma con la de pruebas y Google Play no la acepta. Guardarla con
      su contraseña en dos lugares seguros y **nunca** en GitHub.
- [ ] Agregar en Firebase las huellas SHA-1 y SHA-256 de esa llave y las de **Firma de apps de Google Play** (Play
      Console › Configuración › Integridad de la app). Sin ellas, "Continuar con Google" falla.
- [ ] **En tu celular:** con otra firma hay que desinstalar la versión actual. Hacer antes una copia en Ajustes y
      comprobar que se puede abrir.
- [ ] Generar el archivo para subir: `flutter build appbundle --release --split-debug-info=build/debug-symbols`.

## 2. Tipo de cuenta de desarrollador

- **Personal:** para estudiantes y aficionados. Antes de publicar pide una prueba cerrada con **12 personas durante 14
  días seguidos**.
- **Organización:** obligatoria para quien ofrece servicios financieros (bancos, préstamos, inversiones, criptomonedas).

Hoymoni solo anota gastos: no mueve dinero, no presta y no se conecta con bancos. **Recomendación: personal.** Google no
menciona las apps de registro de gastos, así que podría pedir una aclaración.

## 3. Contenido de la app

Está en **Supervisar y mejorar › Políticas y programas › Contenido de la app**.

| Sección | Respuesta |
|---|---|
| Política de privacidad | <https://david-angulo27.github.io/Finanzas_app/privacy.html> |
| Anuncios | No contiene anuncios |
| Acceso a la app | Todas las funciones están disponibles sin acceso especial (se puede usar sin cuenta) |
| Público objetivo | 18 años o más |
| Clasificación del contenido | Categoría de utilidad o productividad. Todo "No": sin violencia, sexo, apuestas, chat ni compras |
| ID de publicidad | No lo usa |
| App gubernamental, de noticias o de salud | No |
| Funciones financieras | Ver la sección 5 |
| Seguridad de los datos | Ver la sección 4 |

## 4. Seguridad de los datos

Las respuestas, dato por dato y con los casos dudosos, están en [play-console.md](play-console.md#3-seguridad-de-los-datos).

## 5. Funciones financieras

Todas las apps deben responderla. **Recomendación: "My app doesn't provide any financial features"** (no ofrece
funciones financieras). La lista habla de préstamos, banca, pagos, transferencias, inversiones, seguros y asesoría, y
Hoymoni no hace nada de eso.

Google no dice qué marcar en una app de registro de gastos. Si la rechaza por esto, la otra opción es **Servicios de
asistencia › Otros**, explicando: *"Registro personal de gastos. No mueve dinero, no ofrece créditos y no se conecta con
bancos."*

## 6. Permiso de SMS y acceso a notificaciones

Son los permisos que más revisa Google. Antes de cada uno, la app muestra su aviso y pide aceptarlo.

- [ ] Llenar la **declaración de permisos de SMS** y grabar el video: textos y guion en [play-console.md](play-console.md).
- [ ] Presentar el registro por SMS como función principal en la descripción de la tienda.
- [ ] Tener otro video del acceso a notificaciones (Google Wallet), por si lo piden.

## 7. Ficha de la tienda

Seguir [STORE_CHECKLIST.md](STORE_CHECKLIST.md): textos, aviso legal y capturas con datos de mentira. En **Datos de
contacto**, el mismo correo de la política.

## 8. Orden recomendado

1. Páginas desde `/docs` y Google Cloud: [google-cloud-oauth.md](google-cloud-oauth.md).
2. Llave de firma y huellas en Firebase.
3. Crear la cuenta de desarrollador y la app (nombre Hoymoni, español, aplicación, gratis).
4. Contenido de la app (secciones 3, 4 y 5).
5. Ficha de la tienda.
6. **Prueba interna:** instalarla desde Play en tu celular y probar "Continuar con Google" y la captura.
7. **Prueba cerrada:** 12 personas, 14 días.
8. Pedir el acceso a producción y publicar.

## 9. Revisión final

- [ ] Ninguna página ni pantalla muestra textos entre corchetes: `dart run tool/legal_pages.dart` no avisa nada.
- [ ] Las dos direcciones abren en un celular sin iniciar sesión en nada.
- [ ] En la versión instalada desde Play funcionan: registro con casilla, Google, permisos, copia, restaurar y
      "Eliminar mi cuenta".
- [ ] `flutter analyze` y `flutter test` sin errores.
- [ ] El número de versión (`version` en `pubspec.yaml`) es mayor que el de la subida anterior.

## Fuentes

- [Seguridad de los datos](https://support.google.com/googleplay/android-developer/answer/10787469) y
  [qué datos usa Firebase](https://firebase.google.com/docs/android/play-data-disclosure)
- [Funciones financieras](https://support.google.com/googleplay/android-developer/answer/13849271)
- [Eliminación de cuentas](https://support.google.com/googleplay/android-developer/answer/13327111)
- [Contenido de la app](https://support.google.com/googleplay/android-developer/answer/9859455)
- [Tipos de cuenta](https://support.google.com/googleplay/android-developer/answer/13634885) y
  [prueba de 12 personas](https://support.google.com/googleplay/android-developer/answer/14151465)
- [Datos del usuario y divulgación](https://support.google.com/googleplay/android-developer/answer/10144311)
