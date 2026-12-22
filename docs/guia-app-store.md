# Guía para publicar Hoymoni en App Store

Qué está listo, qué decidir y qué hacer cuando haya una Mac. **Nada de iOS se ha compilado todavía.** Reglas de Apple
consultadas el 11-dic-2026: cambian seguido, así que hay que revisarlas antes de publicar.

## 1. Lo que ya está listo (D74)

| Archivo | Qué tiene |
|---|---|
| `ios/Runner/Info.plist` | El porqué de la cámara, Face ID y guardar en fotos; la app en español |
| `ios/Runner/PrivacyInfo.xcprivacy` | Qué datos salen del teléfono y por qué usa la fecha de archivos, los ajustes y el reloj de arranque. Ya está agregado al proyecto de Xcode |
| `lib/features/permissions/permission_texts.dart` | Los mismos textos (`PermissionTexts.ios`); una prueba comprueba que sean iguales |
| Pantalla Permisos | En iPhone muestra los permisos de iPhone |

### Los permisos en iPhone

| Permiso | Cuándo lo pregunta | Texto propio |
|---|---|---|
| Cámara | Al tomar la foto de un comprobante | Sí |
| Face ID | Al activarlo o entrar con el rostro | Sí |
| Guardar en fotos | Al compartir un comprobante y tocar "Guardar imagen". **Sin ese texto la app se cerraba** | Sí |
| Notificaciones | Al aceptar la hoja de la app | No: Apple no lo permite |

No pide ver las fotos, los archivos, la ubicación, los contactos ni el micrófono. La captura automática y el widget no
existen en iPhone.

## 2. Tres decisiones antes de publicar

### a. El ingreso con Google
Apple exige (regla 4.8) que, si hay ingreso con Google, haya otro igual de fácil que deje ocultar el correo, como
"Iniciar sesión con Apple". "Continuar sin cuenta" no cuenta como uno.

**Recomendación:** quitar Google de la primera versión para iPhone. La cuenta hoy no guarda nada más que el nombre y el
correo, y así no hay que programar el ingreso con Apple. En ese caso las etiquetas de la sección 4 quedan en "No se
recopilan datos", y hay que vaciar `NSPrivacyCollectedDataTypes` en `PrivacyInfo.xcprivacy`.

### b. El botón "Ahora no"
Apple pide que la hoja que sale antes de su pregunta tenga **un solo botón** que lleve a ella. El ejemplo que da es para
datos protegidos, como la ubicación; con las notificaciones el riesgo es menor, pero existe.

**Recomendación:** en iPhone, quitar "Ahora no" de esa hoja. La persona igual puede decir que no en la pregunta de Apple.

### c. El respaldo de iCloud
**Decidido (D76): apagado**, como en Android. `AppDelegate.swift` excluye `datos`, `comprobantes` y `respaldos` de la copia de
iCloud, y en iPhone la base de datos se guarda en `datos`. **Escrito pero no compilado ni probado:** comprobarlo con la Mac.

## 3. Lo que hay que programar con la Mac

Encontrado al revisar el código. Los tres primeros impiden publicar.

- [ ] **El PIN sobrevive al desinstalar.** El iPhone no borra el almacenamiento seguro con la app: al reinstalarla pediría
      un PIN viejo con los datos vacíos. Hay que borrarlo en la primera apertura. La política y `eliminar-cuenta.html` dicen
      que al desinstalar se borra todo.
- [ ] **"Abrir ajustes" y el correo no funcionan.** Faltan en `AppDelegate.swift` los métodos `openAppSettings`,
      `openNotificationSettings` y `openMail` del canal `finanzas/security`.
- [ ] **Cámara negada:** hoy abriría una pantalla negra. Hay que avisar y ofrecer los ajustes.
- [ ] **Google, si se deja:** registrar la app `com.hoymoni.app` en Firebase y descargar `GoogleService-Info.plist` (no se
      sube a GitHub). En `Info.plist`, poner `GIDClientID` y el esquema de URL con `REVERSED_CLIENT_ID`; sin el esquema, la
      app se cierra al entrar.
- [ ] Lo que se decida en la sección 2.
- [ ] Comprobar los motivos de `PrivacyInfo.xcprivacy` con el informe de privacidad de Xcode (Product › Archive › Generate
      Privacy Report).
- [ ] **Captura por Atajos:** un App Intent que reciba el texto y llame a `CapturePipeline.read`.
- [ ] **Copias en Drive:** en iPhone están apagadas; falta programar las tareas en segundo plano.
- [ ] **Atajos del ícono (D89):** compilar `ShortcutChannel` y probar "Agregar gasto" con la app cerrada, en segundo plano
      y con Face ID. Más adelante, el control del Centro de control (iOS 18), anotado como TODO.

## 4. Privacidad en App Store Connect

En **Privacidad de la app**. Apple solo pregunta por lo que **sale del teléfono**; las finanzas no salen.

- **URL de la política (obligatoria):** <https://david-angulo27.github.io/Finanzas_app/privacy.html>
- **¿Recopilas datos?** **Sí**, si se deja el ingreso con Google. Marcar **solo** estos:

| Grupo | Dato | Para qué | ¿Vinculado a la persona? | ¿Para rastrear? |
|---|---|---|---|---|
| Información de contacto | Nombre | Funcionalidad de la app | Sí | No |
| Información de contacto | Correo electrónico | Funcionalidad de la app | Sí | No |
| Identificadores | ID de usuario | Funcionalidad de la app | Sí | No |
| Otros datos | Otros tipos de datos (enlace a la foto de Google y datos técnicos) | Funcionalidad de la app | Sí | No |

**No se marca:** información financiera, fotos, contactos, ubicación, uso ni diagnóstico. Se quedan en el teléfono o no
se usan. Que sea opcional no lo quita de la lista: Apple lo pide igual.

Debe coincidir con `PrivacyInfo.xcprivacy` y con la política. Para comprobarlo en Xcode: **Product › Archive**, clic
derecho sobre el archivo y **Generate Privacy Report**. Ahí sale también lo que declaran Firebase y Google.

## 5. Otras preguntas de App Store Connect

| Pregunta | Respuesta |
|---|---|
| Categoría | Finanzas |
| Clasificación por edad | Todo "No". La política dice mayores de 18 |
| Compras y anuncios | No tiene |
| Eliminar la cuenta | Dentro de la app: Ajustes › Privacidad y seguridad |
| Cifrado | Sí usa: las copias van con AES-256, además de las conexiones normales. Es un algoritmo estándar; Apple solo pide un documento extra si la app se publica **en Francia**. **Recomendación: no publicarla allí al principio** |
| Notas para el revisor | "Se puede usar sin cuenta: toca *Continuar sin cuenta*. No mueve dinero ni se conecta con bancos." |

## 6. Pasos cuando haya Mac

1. Inscribirse en el **Apple Developer Program** (99 USD al año).
2. Instalar Xcode. Desde el 28-abr-2026 Apple exige Xcode 26 o posterior, y anunció que desde abril de 2027 pedirá el de
   iOS 27: confirmarlo en la página de requisitos.
3. `flutter build ios --config-only`, abrir `ios/Runner.xcworkspace` y en **Signing & Capabilities** elegir el equipo.
4. Comprobar que `PrivacyInfo.xcprivacy` aparezca en la carpeta Runner y en **Build Phases › Copy Bundle Resources**.
5. Compilar y resolver las secciones 2 y 3.
6. Probar en un iPhone real (lista de abajo).
7. Crear la app en App Store Connect, llenar las secciones 4 y 5, y subirla con **TestFlight** antes de publicar.

La app también se ofrecería en iPad, y Apple pediría capturas de iPad. Para evitarlo, dejar solo iPhone en **Supported
Destinations**.

### Qué probar en el iPhone
- [ ] Cada permiso: aceptarlo, negarlo y volver a darlo. Los textos salen en español.
- [ ] Foto de un comprobante, y compartirlo con "Guardar imagen".
- [ ] Face ID, el PIN y que el selector de apps no muestre saldos.
- [ ] Aceptar la política, y borrar los datos.
- [ ] Desinstalar y reinstalar: no pide el PIN anterior.
- [ ] Copia de seguridad: guardar y restaurar.
- [ ] Recordatorios y la animación de entrada.

## Fuentes

- [Privacidad en App Store](https://developer.apple.com/app-store/app-privacy-details/) y
  [qué datos usa Firebase](https://firebase.google.com/docs/ios/app-store-data-collection)
- [Reglas de revisión](https://developer.apple.com/app-store/review/guidelines/) (4.8 y 5.1.1)
- [Hojas antes de un permiso](https://developer.apple.com/design/human-interface-guidelines/privacy)
- [Archivo de privacidad](https://developer.apple.com/documentation/bundleresources/privacy-manifest-files)
- [Cifrado](https://developer.apple.com/help/app-store-connect/reference/app-information/export-compliance-documentation-for-encryption/)
- [Requisitos próximos](https://developer.apple.com/news/upcoming-requirements/)
