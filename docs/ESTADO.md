# Estado del proyecto

> **Leer primero al retomar el trabajo.** Actualizar al cerrar cada fase (y antes del commit de la fase).
> Última actualización: 27-nov-2026, al cerrar la Fase 6.

## Resumen

| Dato | Valor |
|---|---|
| Fases terminadas | 1 a 6 de 10 |
| Próxima fase | **7 — Funciones avanzadas** (no empezar sin que el usuario lo pida) |
| Esquema de base de datos | v6 |
| Pruebas | 253, todas pasan; `flutter analyze` sin avisos |
| Último commit de fase | `561cb3e` (Fase 6), subido a GitHub |

## Fases

| Fase | Contenido | Estado | Commit |
|---|---|---|---|
| 1 — Base | Flutter, arquitectura, Drift, navegación, Git, configuración inicial y perfil | ✅ | `012aadf` |
| 2 — Núcleo financiero | Cuentas, efectivo, categorías, ingresos, gastos, transferencias, saldos derivados | ✅ | `f825698` |
| 3 — Tarjetas | Tarjetas de crédito, compras, deuda, cuotas, pagos, cuota de manejo | ✅ | `0edb8de` |
| 4 — Planificación | Presupuestos, recurrentes, notificaciones locales | ✅ | `f4a77d9`, `a55b15d` |
| 5 — Historial y edición | Historial, búsqueda, filtros, edición rápida con Deshacer; tarjetas débito; saldos Bancos/Billeteras/Efectivo | ✅ | `d769308` |
| 6 — Vista tipo Excel | Tabla con edición por celda, orden, filtros, importar CSV/.xlsx con vista previa y lotes reversibles, exportar | ✅ | `561cb3e` |
| 7 — Funciones avanzadas | Deudas personales, gastos compartidos, devoluciones, comprobantes, conciliación | ⏳ siguiente | |
| 8 — Informes | Estadísticas, gráficos, análisis | ⏳ | |
| 9 — Backup y seguridad | Copias, restauración, PIN, biometría, protección | ⏳ (ya existe la copia completa con `VACUUM INTO` en Ajustes) | |
| 10 — Pulido | Diseño visual, modo oscuro, animaciones, accesibilidad, rendimiento, iOS | ⏳ | |

Detalle de cada fase: reglas en [REGLAS_FINANCIERAS.md](REGLAS_FINANCIERAS.md), tablas en
[MODELO_DATOS.md](MODELO_DATOS.md), decisiones D1–D36 en [DECISIONES.md](DECISIONES.md).

## Fase 7 — qué pide el documento de requisitos

- **Devoluciones** (§21): ligadas al gasto original (parcial o total), a la misma cuenta o tarjeta. No
  tratarlas como un ingreso suelto.
- **Deudas personales** (§22): dinero que debo y dinero que me deben. Cada deuda tiene persona, importe,
  fecha, descripción, vencimiento, pagos parciales y saldo pendiente.
- **Gastos compartidos** (§23): dividir un gasto (p. ej. cena de $200.000 entre 4). Registrar quién pagó,
  las personas, la parte de cada una y su estado.
- **Comprobantes** (§24): fotos, facturas, recibos y documentos adjuntos, comprimidos.
- **Conciliación** (§26): saldo de la app frente al saldo real del banco. La diferencia se registra como un
  ajuste (importe, cuenta, fecha, motivo); el saldo nunca se edita a mano.
- Modelo previsto en MODELO_DATOS ("Modelo planificado"): `people`, `attachments`, `reconciliations`,
  `transactions.devolución_de` y los campos de conversión de moneda (§25, solo si se implementan).

## Pendientes y limitaciones abiertas

- **D24**: compras a cuotas hechas antes de usar la app no tienen calendario de cuotas. Se movió a la
  Fase 7.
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
