# Arquitectura

## Capas

```
presentación  →  aplicación (providers)  →  dominio  ←  datos
 (widgets)        (Riverpod)                (Dart puro)   (Drift/SQLite)
```

- **Dominio** (`lib/domain/`): modelos, reglas financieras, contratos de repositorio y servicios.
  Dart puro, sin Flutter ni Drift → se prueba sin interfaz.
- **Datos** (`lib/data/`): tablas Drift, migraciones e implementaciones de los repositorios.
- **Aplicación**: providers de Riverpod que conectan dominio y datos con la UI (`lib/app/di.dart` y
  `application/` dentro de cada módulo).
- **Presentación** (`lib/features/*/presentation/`): widgets. No contienen cálculos financieros.

## Estructura

```
lib/
  main.dart
  app/                 app raíz, router (go_router), shell de navegación, inyección de dependencias
    theme/             paleta del usuario, temas claro/oscuro, colores financieros
  core/                utilidades transversales: Money, monedas, ids, reloj, CSV
  domain/              reglas de negocio (una carpeta por área)
  data/
    database/          AppDatabase, tablas, migraciones
    repositories/      implementaciones Drift de los contratos del dominio
    io/                Excel (.xlsx), exportación, selector de archivos y "Compartir"
  features/            un módulo por funcionalidad (onboarding, home, transactions, data_grid, debts, reconciliation, attachments, reports, settings…)
  shared/widgets/      widgets reutilizables
test/                  espejo de lib/ + helpers (base de datos en memoria)
drift_schemas/         foto de cada versión del esquema (para probar migraciones)
docs/
```

## Dos modos, un solo conjunto de datos

El **modo aplicación** (Inicio, Movimientos) y el **modo datos** (pestaña Datos, tipo hoja de cálculo)
leen la misma base de datos mediante consultas observables de Drift (`watch()`).
Cuando cualquiera de los dos escribe, Drift notifica a todas las consultas afectadas y ambas vistas se
actualizan solas. No hay copias ni cachés independientes.

## Flujo de una escritura (a partir de la Fase 2)

1. La UI llama a un servicio del dominio (p. ej. `LedgerService.recordExpense`).
2. El servicio valida las reglas (cuenta activa, moneda, importe, tipo).
3. El repositorio escribe todo dentro de una transacción de base de datos.
4. Drift notifica a los `watch()` → saldos, historial y tabla se actualizan.

## Tareas al abrir la app (a partir de la Fase 4)

`DailyTasks` (`lib/app/daily_tasks.dart`) se ejecuta al abrir o volver a la app: registra cuotas de manejo y
recurrentes automáticos vencidos, y luego sincroniza las notificaciones. Todo es idempotente.

`ReminderPlanner` (dominio, Dart puro) decide **qué** avisar y **cuándo**; `NotificationScheduler` (datos,
`flutter_local_notifications`) solo programa lo que el planificador devuelve. Las pruebas usan un
programador falso.

## Navegación

`go_router` con `StatefulShellRoute`: 4 pestañas (Inicio, Movimientos, Datos, Ajustes), cada una con su
pila. Si la configuración inicial no se completó (ni se omitió), el router redirige a `/bienvenida`.

## Preparación para el futuro

- **Sincronización / nube**: ids UUID v7, `createdAt`/`updatedAt` en cada entidad y borrado lógico.
  Los repositorios son interfaces: se puede añadir una implementación remota sin tocar la UI.
- **iOS**: el proyecto ya incluye la plataforma; no se usan APIs exclusivas de Android.
- **Cifrado**: `sqlite3` 3.x permite usar SQLCipher/SQLite3MultipleCiphers mediante opciones de hook (Fase 9).
