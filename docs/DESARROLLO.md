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
