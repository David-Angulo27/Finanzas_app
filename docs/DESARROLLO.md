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
flutter analyze && flutter test
```

## Commits

Mensajes en español, en imperativo, con prefijo de tipo:
`feat:`, `fix:`, `test:`, `docs:`, `refactor:`, `chore:`. Un commit por cambio coherente.

## Versión para el uso diario (release)

La versión de depuración (`flutter run`, `flutter build apk --debug`) es para desarrollar: pesa unos 208 MB
(trae el compilador para *hot reload* y las 3 arquitecturas) y corre más lento. Para usar la app en el
teléfono se instala la versión *release* (D53):

```sh
flutter build apk --release --split-per-abi --target-platform android-arm64 --split-debug-info=build/debug-symbols
adb install -r build/app/outputs/flutter-apk/app-arm64-v8a-release.apk
```

- Pesa unos **23 MB**: motor de Flutter 11 MB, código de la app 9 MB, SQLite 1,8 MB, el resto < 1,5 MB.
- Se firma con la llave de depuración (`build.gradle.kts`), igual que la de desarrollo: se instala encima
  sin borrar los datos. Antes de publicarla en una tienda hay que crear una llave propia.
- Los símbolos quedan en `build/debug-symbols` (no se suben). Sirven para leer un error de la versión
  release con `flutter symbolize`.
- Volver a la versión de depuración también conserva los datos (misma firma).
