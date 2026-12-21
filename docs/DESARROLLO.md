# Entorno de desarrollo

## Instalado (nov-2026)

| Herramienta | Versión / ubicación |
|---|---|
| Flutter | 3.50.1 estable — `C:\Users\davis\Desktop\flutter` (en el PATH de usuario) |
| Dart | 3.14.0 (incluido en Flutter) |
| Android Studio | vía winget; su JDK (`jbr`, OpenJDK 25) está configurado en Flutter con `flutter config --jdk-dir` |
| VS Code | extensiones Dart y Flutter |
| Claude Code | plugin oficial `dart-flutter` (skills + servidor MCP de Dart) |

El Java 27 del sistema no se usa para compilar Android (Gradle no lo soporta todavía).

## Teléfono Android

1. Ajustes → Acerca del teléfono → tocar 7 veces "Número de compilación" (activa Opciones de desarrollador).
2. Opciones de desarrollador → activar **Depuración USB**.
3. Conectar por USB y aceptar el aviso "¿Permitir depuración USB?" en el teléfono.
4. `flutter devices` debe listar el teléfono.

El modo "Transferencia de archivos" no basta: hace falta la depuración USB.

## Flujo diario

```sh
dart run build_runner watch   # regenera Drift al guardar (opcional)
flutter run                   # r = hot reload, R = hot restart
flutter analyze && flutter test --timeout 60s
```

`--timeout 60s` hace que una prueba atascada falle al minuto en vez de dejar la corrida colgada.

## Commits

Mensajes en español, en imperativo, con prefijo de tipo:
`feat:`, `fix:`, `test:`, `docs:`, `refactor:`, `chore:`. Un commit por cambio coherente.

## Versión para el uso diario (release)

La versión de depuración (`flutter run`, `flutter build apk --debug`) es para desarrollar: pesa unos 190 MB
(trae el compilador para *hot reload* y las 3 arquitecturas) y corre más lento. Para usar la app en el
teléfono se instala la versión *release* (D53):

```sh
flutter build apk --release --split-per-abi --target-platform android-arm64 --split-debug-info=build/debug-symbols
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

- Pesa unos **30 MB** (20-dic-2026).
- Siempre con `--split-per-abi`: el APK con todas las arquitecturas lleva otro número de versión (1 en vez de
  2001) y el teléfono lo rechaza como si fuera una versión anterior.
- Se firma con la llave de depuración (`build.gradle.kts`), igual que la de desarrollo: se instala encima
  sin borrar los datos. Antes de publicarla en una tienda hay que crear una llave propia.
- En Xiaomi, después de instalar, comprobar que la captura siga conectada (D69):
  `adb shell dumpsys activity services com.hoymoni.app` debe mostrar `CaptureListenerService`.
- Los símbolos quedan en `build/debug-symbols` (no se suben). Sirven para leer un error de la versión
  release con `flutter symbolize`.
- Volver a la versión de depuración también conserva los datos (misma firma).
- Desde D56 el identificador es `com.hoymoni.app`: la primera vez se instala como otra app, junto a la
  anterior (`dev.finanzas.finanzas_app`). Pasar los datos con una copia y luego desinstalar la vieja.

## Probar los SMS en el teléfono virtual

En un teléfono físico no se puede simular un SMS. En el virtual sí, y con `-read-only` no queda ningún cambio al cerrarlo:

```bash
emulator -avd Medium_Phone_API_37.0 -read-only -no-snapshot -no-window -gpu host -feature -Vulkan
flutter build apk --release --split-per-abi --target-platform android-x64
adb -s emulator-5554 install -r build/app/outputs/flutter-apk/app-x86_64-release.apk
adb -s emulator-5554 emu sms send 85540 'Banco: Compraste $45.900 en EXITO con tu T.Cred *1234.'
adb -s emulator-5554 shell am kill com.hoymoni.app   # cerrarla antes de enviar otro
adb -s emulator-5554 emu kill                        # apagar el virtual
```

- Sin `-gpu host -feature -Vulkan`, el emulador se cierra al abrir la app.
- Con un teléfono conectado a la vez, poner siempre `-s`. Mensajes inventados, nunca reales.
- Si una prueba de pantalla falla, la corrida puede quedarse trabada: detenerla y correr los archivos que falten.

## Medir el rendimiento en el teléfono

Con datos de prueba en memoria (9.000 movimientos), en una app aparte (`com.hoymoni.app.perf`) que no toca la
app ni los datos del uso diario. Resultados en `build/perf/` (cuadros por escenario y `tiempos.json`).

```sh
HOYMONI_PERF=1 flutter build apk --profile --target=integration_test/perf_test.dart \
  --target-platform android-arm64
aapt dump badging build/app/outputs/flutter-apk/app-profile.apk | grep "package:"   # debe decir com.hoymoni.app.perf
flutter drive --profile --no-dds \
  --use-application-binary=build/app/outputs/flutter-apk/app-profile.apk \
  --driver=test_driver/perf_driver.dart --target=integration_test/perf_test.dart -d <teléfono>
adb shell pm list packages hoymoni   # la app real sigue instalada
```

- **Nunca** correr `flutter drive` sin `--use-application-binary`: calcula mal el identificador y desinstaló
  una vez la app real con sus datos (D58). Al terminar, desinstala la app de prueba (es normal).
- `--no-dds` es necesario para que la prueba se conecte.
- El teléfono Xiaomi pide aceptar en pantalla cada instalación por USB. Si nadie la acepta, `flutter drive` lo
  intenta tres veces y se rinde sin medir.
- Para buscar qué pesa en una pantalla, medirla quitando una cosa a la vez en una rama aparte que no se guarda
  (así se encontró la sombra de Informes, D80). Con Impeller no hay caché de dibujos: un `RepaintBoundary` no
  ahorra trabajo a la tarjeta gráfica.
- `--dart-define=PERF_BUILDS=true` marca cada widget reconstruido (más lento; solo para buscar causas).
- Si tras actualizar un plugin falla con `cannot find symbol ...Plugin`, borrar `build/<plugin>` y
  compilar de nuevo (caché de Gradle desactualizada).

## Páginas legales

La política sale de `lib/domain/privacy/`. Si cambia lo que dice, subir `version` y escribir `changes`: la app vuelve a pedir la
autorización. Al cambiarla: `dart run tool/legal_pages.dart` (hace `docs/privacy.html`,
`docs/delete-account.html` y las copias de `legal/`) y subir a `main`; GitHub Pages
las publica solo en unos minutos. Detalle en [legal/README.md](../legal/README.md).

## Guía en Word

`docs/Hoymoni_Guia_del_desarrollador.docx` resume todo el proyecto a una fecha (la última, 21-dic-2026, hasta D88 y la corrección de los emojis en
Datos). Se pone al día cuando el usuario la pide. Si no coincide con estos documentos, mandan estos.

## Firebase (cuenta de Google)

Solo se usa Firebase Authentication (D56). Los archivos de configuración **no se suben** (están en
`.gitignore`, el repositorio es público); sin ellos la app compila y "Continuar con Google" avisa que no está
disponible.

1. [Firebase console](https://console.firebase.google.com) → crear proyecto (Analytics no hace falta).
2. Agregar app Android con el paquete `com.hoymoni.app`.
3. Agregar las huellas SHA-1 y SHA-256 de la llave con que se firma (hoy la de depuración):
   ```sh
   keytool -J-Duser.language=en -J-Duser.country=US -list -v -alias androiddebugkey \
     -keystore ~/.android/debug.keystore -storepass android -keypass android
   ```
   (`-J-Duser.language=en` evita un error de `keytool` con el idioma español.)
4. Descargar `google-services.json` y ponerlo en `android/app/`.
5. Authentication → Método de acceso → activar **Google**.
6. Al crear la llave de publicación (Play Store), agregar también sus huellas, y las de "Firma de apps de
   Google Play".

iOS (cuando haya Mac): agregar app iOS `com.hoymoni.app`, poner `GoogleService-Info.plist` en `ios/Runner/` y
el `REVERSED_CLIENT_ID` como esquema de URL en `Info.plist`.

