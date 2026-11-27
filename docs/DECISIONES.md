# Decisiones técnicas

Registro breve de decisiones: qué se eligió, por qué y qué se descartó.

## D1 — Flutter + Drift sobre SQLite (no Room)
Room es de Android nativo. Drift 2.35 (nov-2026) es la capa SQLite más madura de Flutter: tipado, consultas
observables (clave para que el modo app y el modo tabla estén sincronizados), migraciones con pruebas.

## D2 — `sqlite3` 3.x en lugar de `sqlite3_flutter_libs`
`sqlite3_flutter_libs` está en fin de vida. `sqlite3` 3.x incluye SQLite mediante *build hooks* y permite
SQLCipher/SQLite3MultipleCiphers para cifrar en la Fase 9. Se usa a través de `drift_flutter`.

## D3 — Dinero como entero en unidad mínima
Evita errores de coma flotante. COP usa 2 dígitos ISO (centavos) aunque normalmente se muestren 0:
si un importe tiene centavos, se muestran (nunca se oculta dinero por redondeo).

## D4 — Libro de operaciones con partidas
Toda operación se representa con partidas por cuenta. Las reglas financieras (transferencia ≠ ingreso, pago
de tarjeta ≠ gasto, tarjeta ≠ disponible) se cumplen por construcción y se verifican con pruebas.

## D5 — Riverpod 3 (sin generador de código)
Gestión de estado e inyección de dependencias probada en el ecosistema; permite sustituir la base de datos por
una en memoria en pruebas. Sin `riverpod_generator` para no añadir más generación de código de la necesaria.

## D6 — go_router 18
Navegación declarativa con pestañas que conservan su estado (`StatefulShellRoute`) y redirección a la
configuración inicial.

## D7 — `material_ui` en lugar de `package:flutter/material.dart`
Flutter 3.50 separó Material en el paquete `material_ui`, y las traducciones de Material también
(`GlobalMaterialLocalizations.delegates`), por lo que no se usa `flutter_localizations`.
Si una dependencia futura aún importa `flutter/material.dart`, se usará `MaterialUiCompatibilityBridge`.

## D8 — UUID v7 + auditoría + borrado lógico
Preparación para sincronización futura sin cambiar el modelo. v7 es ordenado por tiempo (índices eficientes).

## D9 — Paleta del usuario, sin `ColorScheme.fromSeed`
El `ColorScheme` se construye a mano con la paleta del usuario. Contraste medido: el teal (#4FA095) no se usa
como fondo de texto normal (3,1:1 con blanco). Tonos derivados marcados como preliminares hasta recibir la
imagen de referencia completa.

## D10 — Avatares con derechos fuera del repositorio
El repositorio es público: en Git solo hay avatares libres (emoji). Las imágenes de personajes de videojuegos
irán en `assets/avatars_local/` (ignorada por Git), solo para uso personal.

## D11 — Backup básico adelantado a la Fase 2
Reinstalar la app durante el desarrollo borra la base de datos. Como se usarán datos reales desde la Fase 2,
se adelanta una exportación/backup básico; el backup completo y su restauración validada siguen en la Fase 9.

## D12 — Recurrentes con confirmación por defecto
Los pagos recurrentes generan un pendiente que el usuario confirma (el importe real puede variar). Cada regla
podrá marcarse como automática.

## D13 — Fechas de movimientos como fecha de calendario (`LocalDate`)
Un gasto ocurre "un día", no "en un instante". Guardar `DateTime` podría mover un movimiento de día al
cambiar de zona horaria. Se guarda como texto `yyyy-MM-dd`, que además se ordena bien.

## D14 — "Efectivo" y categorías iniciales se crean solos
Para registrar el primer gasto sin configurar nada. Se crean en la instalación y en la migración v1→v2.
"Devolución" no es categoría de ingreso: las devoluciones se vincularán al gasto original (Fase 7).

## D15 — Cuentas archivadas siguen contando en los totales
Archivar oculta la cuenta para movimientos nuevos, pero su dinero existe. Al archivar con saldo distinto
de cero, la app lo advierte.

## D16 — Borrado lógico de movimientos con "Deshacer"
Eliminar marca `deleted_at`; deja de contar en saldos al instante y puede deshacerse. Cuentas y
categorías con historial no se borran (RESTRICT en la base de datos + validación en el repositorio).

## D17 — Registro rápido con botón Guardar fijo
El panel de registro/edición mantiene "Guardar" fijo al pie, visible sobre el teclado. Se recuerdan la
última cuenta y categoría usadas por tipo de movimiento (derivadas del historial, sin tabla extra).

## D18 — Transferencias solo entre la misma moneda (por ahora)
Transferir COP → USD requiere guardar tasa e importes de ambos lados. Se rechaza con un mensaje claro
hasta implementar conversiones explícitas.

## Pendientes de decidir (en su fase)
- Librería de la tabla editable (Fase 6). Candidata: `two_dimensional_scrollables` (oficial, sin licencias).
  Syncfusion requiere licencia si se publica.
- Librería de Excel (Fase 6). `excel` no se actualiza desde 2024; evaluar alternativas.
