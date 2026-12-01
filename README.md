# Hoymoni

Aplicación de finanzas personales **local-first** para Android (preparada para iOS), construida con Flutter y SQLite.

Todo funciona sin Internet. Los datos viven únicamente en el dispositivo.

## Qué hace

Ingresos, gastos, transferencias, cuentas y efectivo, tarjetas de crédito con compras a cuotas,
presupuestos, recurrentes, deudas personales, gastos compartidos, devoluciones, comprobantes,
multimoneda, conciliación, informes, una **vista tipo hoja de cálculo** editable, importación/exportación
Excel/CSV y copias de seguridad.

Principio central: **dinero disponible ≠ deuda**. Una tarjeta de crédito no es dinero disponible.

## Estado

Las 10 fases del plan están terminadas, más la identidad Hoymoni, las categorías propias y los avatares
voxel. Qué se hizo en cada una: **[Historial por fases](docs/HISTORIAL.md)**.

| Fase | Contenido | Estado |
|---|---|---|
| 1 | Base: Flutter, arquitectura, Drift, navegación, tema, configuración inicial | ✅ |
| 2 | Núcleo financiero: cuentas, efectivo, categorías, ingresos, gastos, transferencias, saldos | ✅ |
| 3 | Tarjetas, cuotas, pagos, cuota de manejo | ✅ |
| 4 | Presupuestos, recurrentes, notificaciones | ✅ |
| 5 | Historial, búsqueda, filtros, edición rápida | ✅ |
| 6 | Vista tipo Excel, importación y exportación | ✅ |
| 7 | Deudas, gastos compartidos, devoluciones, comprobantes, conciliación | ✅ |
| 8 | Informes y gráficos | ✅ |
| 9 | Copia completa, PIN, biometría, cifrado | ✅ |
| 10 | Pulido visual, accesibilidad, rendimiento, iOS preparado | ✅ |

## Requisitos

- Flutter 3.50 (Dart 3.14)
- Android Studio (SDK de Android + JDK incluido)
- Un teléfono Android con depuración USB, o un emulador

## Ejecutar

```sh
flutter pub get
dart run build_runner build   # genera el código de Drift
flutter run                   # en el teléfono conectado (versión de desarrollo)
```

Para usarla a diario conviene la versión *release* (~23 MB en vez de ~208 MB): ver
[Entorno de desarrollo](docs/DESARROLLO.md#versión-para-el-uso-diario-release).

## Pruebas

```sh
flutter analyze
flutter test
```

## Documentación

- [Historial por fases](docs/HISTORIAL.md)
- [Estado y pendientes](docs/ESTADO.md)
- [Arquitectura](docs/ARQUITECTURA.md)
- [Modelo de datos](docs/MODELO_DATOS.md)
- [Reglas financieras](docs/REGLAS_FINANCIERAS.md)
- [Decisiones técnicas](docs/DECISIONES.md)
- [Entorno de desarrollo](docs/DESARROLLO.md)

## Privacidad

Este repositorio es público. **Nunca** contiene bases de datos, backups, exportaciones ni datos financieros reales:
`.gitignore` los excluye. La app no se conecta a bancos ni guarda números de tarjeta, contraseñas o credenciales.
