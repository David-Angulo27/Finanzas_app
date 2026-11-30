# Estado del proyecto

> **Leer primero al retomar el trabajo.** Actualizar al cerrar cada fase (y antes del commit de la fase).
> Última actualización: 30-nov-2026, al cerrar la Fase 8 (pendiente de commit).

## Resumen

| Dato | Valor |
|---|---|
| Fases terminadas | 1 a 8 de 10 |
| Próxima fase | **9 — Backup y seguridad** (no empezar sin que el usuario lo pida) |
| Esquema de base de datos | v7 |
| Pruebas | 355, todas pasan; `flutter analyze` sin avisos |
| Último commit de fase | `6033e3c` (Fase 7), subido a GitHub e instalado en el teléfono; la Fase 8 aún no tiene commit |

## Fases

| Fase | Contenido | Estado | Commit |
|---|---|---|---|
| 1 — Base | Flutter, arquitectura, Drift, navegación, Git, configuración inicial y perfil | ✅ | `012aadf` |
| 2 — Núcleo financiero | Cuentas, efectivo, categorías, ingresos, gastos, transferencias, saldos derivados | ✅ | `f825698` |
| 3 — Tarjetas | Tarjetas de crédito, compras, deuda, cuotas, pagos, cuota de manejo | ✅ | `0edb8de` |
| 4 — Planificación | Presupuestos, recurrentes, notificaciones locales | ✅ | `f4a77d9`, `a55b15d` |
| 5 — Historial y edición | Historial, búsqueda, filtros, edición rápida con Deshacer; tarjetas débito; saldos Bancos/Billeteras/Efectivo | ✅ | `d769308` |
| 6 — Vista tipo Excel | Tabla con edición por celda, orden, filtros, importar CSV/.xlsx con vista previa y lotes reversibles, exportar | ✅ | `561cb3e` |
| 7 — Funciones avanzadas | Devoluciones, conciliación y ajustes, deudas con personas, gastos compartidos, comprobantes (cámara/archivo), cuotas anteriores a la app (D24) | ✅ | `6033e3c` |
| 8 — Informes | Pestaña Informes: ingresos y gastos por mes, categorías, cuentas y tarjetas, comparación de meses, evolución de saldo y deuda, presupuestos, cuotas pendientes | ✅ | (pendiente) |
| 9 — Backup y seguridad | Copias, restauración, PIN, biometría, protección | ⏳ siguiente (ya existe la copia completa con `VACUUM INTO` en Ajustes) | |
| 10 — Pulido | Diseño visual, modo oscuro, animaciones, accesibilidad, rendimiento, iOS | ⏳ | |

Detalle de cada fase: reglas en [REGLAS_FINANCIERAS.md](REGLAS_FINANCIERAS.md), tablas en
[MODELO_DATOS.md](MODELO_DATOS.md), decisiones D1–D44 en [DECISIONES.md](DECISIONES.md).

## Fase 9 — qué pide el documento de requisitos

- **Copias de seguridad** (§36): crear, restaurar y validar copias; evitar restauraciones accidentales;
  conservar las relaciones entre movimientos; pensado para una futura copia en la nube. Hoy existe solo la
  copia del SQLite (`VACUUM INTO`, Ajustes); falta restaurar y validar, e incluir los comprobantes (D42).
- **Seguridad** (§40): PIN, biometría, almacenamiento seguro y protección de la información. Nunca guardar
  números completos de tarjeta, contraseñas ni credenciales bancarias, ni conectarse a los bancos.

## Pendientes y limitaciones abiertas

- Los comprobantes (archivos) no entran en la copia de seguridad actual, que copia solo el SQLite
  (Fase 9).
- La cámara y el selector de comprobantes (canal `finanzas/files`) solo existen en Android. Probarlos en el
  teléfono: en las pruebas automáticas se sustituyen.
- Deudas con personas: sin recordatorio de vencimiento (se marcan como vencidas en la pantalla).
- Conversión de moneda en operaciones (§25) sin implementar.
- La importación no admite pagos de tarjeta ni compras a cuotas: esas filas salen como error.
- La tarjeta débito no se puede elegir en las reglas recurrentes ni en el panel de pago de tarjeta (solo
  al editar el movimiento).
- La tabla no fija la primera columna al desplazarse horizontalmente.
- El selector de archivos (canal `finanzas/files`) solo existe en Android; iOS lo necesitará (Fase 10).
- Antes del primer build *release*: Flutter 3.50 avisa en logcat "Intent verification failed … will be
  IGNORED in release builds" (apareció al abrir la app con `adb shell monkey`). Revisar la guía
  "stricter Android entrypoint intent verification".
- Paleta: la imagen de referencia (verdes) no coincide con los colores hex dados (crema + azul marino).
  Se deja como está hasta la Fase 10.

## Cómo retomar

1. Leer este archivo y `CLAUDE.md`.
2. `git status` y `git log --oneline -3`: confirmar que no hay trabajo sin guardar.
3. `flutter analyze` y `flutter test --concurrency=2`: confirmar que todo pasa.
4. Explicar al usuario el plan breve de la fase y esperar su visto bueno.
5. Al cerrar la fase: pruebas, docs (incluido este archivo), commit; instalar en el teléfono y hacer push
   solo con su permiso.
