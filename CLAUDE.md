# Finanzas App — guía para Claude

App de finanzas personales **local-first** en Flutter/Dart (Android primero, preparada para iOS).
Fuente de verdad: base de datos SQLite local vía Drift. Sin backend, sincronización ni nube; Firebase solo para
el inicio de sesión con Google (Authentication, opcional, D56), que no sube datos.

Prioridad: 1) integridad financiera 2) funcionalidad 3) arquitectura 4) seguridad 5) usabilidad 6) diseño visual.

## Estado del proyecto

**Al empezar, leer [`docs/ESTADO.md`](docs/ESTADO.md)**: fases hechas y pendientes, próxima fase, limitaciones
abiertas y cómo retomar. Actualizarlo al cerrar cada fase. No empezar una fase nueva sin que el usuario lo pida.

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
- Nunca guardar números completos de tarjeta/cuenta, contraseñas ni credenciales bancarias.
- Repo **público**: nunca subir bases de datos, backups, exportaciones, datos reales ni imágenes con derechos (avatares van en `assets/avatars_local/`, ignorada).
- Importar desde `package:material_ui/material_ui.dart` (Flutter 3.50 separó Material del SDK), no `package:flutter/material.dart`.
- Colores solo desde `lib/app/theme/` (`AppPalette`, `ColorScheme`, `FinanceColors`). No usar `ColorScheme.fromSeed` ni colores sueltos en widgets.

## Documentación

Mantener al día `docs/` (arquitectura, modelo de datos, reglas financieras, decisiones) cuando cambie algo relevante.

## Hot reload (regla del plugin oficial dart-flutter)

Al editar `.dart` bajo `lib/` con la app en ejecución: localizar la app con las herramientas del servidor MCP de Dart
y ejecutar `hot_reload` (cambios de UI) o `hot_restart` (estado global, `initState`, `main()`).
No hacerlo para cambios fuera de `lib/` ni para cambios solo de comentarios.
