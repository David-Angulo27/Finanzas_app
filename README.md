# Hoymoni

Aplicación de finanzas personales **local-first** para Android (preparada para iOS), construida con Flutter y SQLite.

Todo funciona sin Internet y los datos viven en el dispositivo. La cuenta de Google es opcional y solo identifica a la
persona: no sube ni sincroniza datos ([por qué](docs/PREGUNTAS_FRECUENTES.md)). Si la persona lo activa, la app guarda copias
cifradas en su propio Google Drive.

## Qué hace

Ingresos, gastos, transferencias, cuentas y efectivo, tarjetas de crédito con compras a cuotas,
préstamos del banco, presupuestos, recurrentes, deudas personales, gastos compartidos, devoluciones,
comprobantes, pesos, dólares y euros, conciliación, informes, una **vista tipo hoja de cálculo** editable,
importación/exportación Excel/CSV, **captura automática** de pagos, widget y copias de seguridad cifradas.

Principio central: **dinero disponible ≠ deuda**. Una tarjeta de crédito no es dinero disponible.

## Estado

**En periodo de prueba** desde el 11 de diciembre de 2026, antes de publicarla en Google Play. Qué falta:
**[Periodo de prueba y lanzamiento](docs/LANZAMIENTO.md)**. Qué se hizo en cada etapa:
**[Historial por fases](docs/HISTORIAL.md)**.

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

| Después de la Fase 10 | Decisión | Estado |
|---|---|---|
| Identidad Hoymoni: nombre, ícono, paleta, inicio rediseñado | D50 | ✅ |
| Categorías propias desde el registro | D51 | ✅ |
| Avatares 3D, PIN unificado y recorrido a color | D52, D65 | ✅ |
| Limpieza y versión release liviana | D53 | ✅ |
| Recurrentes y Categorías desde Inicio | D54 | ✅ |
| Presentación de marca al entrar | D55 | ✅ |
| Cuenta de Google opcional (Firebase Authentication) y copias cifradas a Drive | D56 | ✅ |
| Recorrido inicial de 10 pasos | D57 | ✅ |
| Auditoría de rendimiento en el teléfono | D58 | ✅ |
| Arranque sin carga infinita y recordatorio de copia | D59 | ✅ |
| Eliminar la cuenta y borrar todos los datos | D60 | ✅ |
| Recurrentes esenciales y flexibles | D61 | ✅ |
| Rediseño de la interfaz | D62 | ✅ |
| Identidad propia de cuentas y tarjetas | D63 | ✅ |
| Marca nueva: ícono, animación de entrada y bloqueo | D64 | ✅ |
| Captura de gastos por SMS y Google Wallet (bandeja "Movimientos detectados") | D66, D69 | ✅ |
| Divisas con tasa a mano e intereses en las cuotas | D67 | ✅ |
| Préstamos de libre inversión y cuotas en Recurrentes | D68 | ✅ |
| Sin saldo no se gasta | D70 | ✅ |
| Widget "Gastos de hoy" | D71 | ✅ |
| Permisos con explicación y política de privacidad | D72, D73 | ✅ |
| iPhone preparado, sin compilar | D74 | ✅ |
| SMS por el permiso oficial y ajustes de la captura | D76, D78 | ✅ |
| Copias automáticas cifradas en Google Drive | D77 | ✅ |
| Política 1.2: qué queda en el teléfono y cómo se protege | D79 | ✅ |
| Tipografía, gráficos de Informes y barras de vidrio | D80 | ✅ |
| El avatar avisa de lo detectado y celebra al terminar | D81 | ✅ |
| Widget "Gastos de hoy" en dos estilos: largo y cuadrado | D82 | ✅ |
| Emojis propios, iguales en Android y iPhone | D83 | ✅ |
| Comprobantes en todos los movimientos, su espacio en Ajustes y copias en dos partes | D84 | ✅ |
| Próxima fecha de los recurrentes y registro automático sin fechas pasadas | D85 | ✅ |
| Agregar un pago recurrente al calendario, sin permisos | D86 | ✅ |
| Exportar los movimientos a Google Sheets, con resumen y cada semana | D87 | ✅ |
| Compartir una deuda, un préstamo, un gasto compartido, un movimiento o una compra a cuotas, con vista previa | D88 | ✅ |
| Revisión de salud: deslizar más fluido, Excel dañado con mensaje claro, menos código | D80 | ✅ |
| Periodo de prueba | D75 | En curso |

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

Para usarla a diario conviene la versión *release* (~28 MB en vez de ~190 MB): ver
[Entorno de desarrollo](docs/DESARROLLO.md#versión-para-el-uso-diario-release).

## Pruebas

```sh
flutter analyze
flutter test
```

## Documentación

- [Periodo de prueba y lanzamiento](docs/LANZAMIENTO.md)
- [Historial por fases](docs/HISTORIAL.md)
- [Estado y pendientes](docs/ESTADO.md)
- [Preguntas frecuentes](docs/PREGUNTAS_FRECUENTES.md): cuenta de Google, PIN, contraseña de la copia
- [Guía del desarrollador (Word)](docs/Hoymoni_Guia_del_desarrollador.docx): todo el funcionamiento en un solo
  documento, con la historia completa y el camino a Google Play
- [Textos para Play Console](docs/play-console.md) y [configurar Google Cloud y Drive](docs/google-cloud-oauth.md)
- [Publicar en Google Play](docs/guia-play-console.md) y [páginas legales](legal/README.md)
- [Arquitectura](docs/ARQUITECTURA.md)
- [Modelo de datos](docs/MODELO_DATOS.md)
- [Reglas financieras](docs/REGLAS_FINANCIERAS.md)
- [Decisiones técnicas](docs/DECISIONES.md)
- [Captura automática](docs/CAPTURA.md)
- [Entorno de desarrollo](docs/DESARROLLO.md)

### Captura automática y Google Play

La app detecta pagos en los **SMS del banco** (permisos `RECEIVE_SMS` y `READ_SMS`) y en las **notificaciones** de Google
Wallet y de las apps de bancos que la persona elija. Todo es opcional y se explica antes. Qué declarar en Play Console:
[docs/play-console.md](docs/play-console.md).

## Privacidad

[Política de privacidad](https://david-angulo27.github.io/Finanzas_app/privacy.html) y
[cómo eliminar la cuenta](https://david-angulo27.github.io/Finanzas_app/delete-account.html).

Los mensajes del banco se leen en el teléfono; su texto completo no se guarda ni se envía. Si la captura está encendida, la
app descarga una vez por semana los formatos de mensajes de este repositorio: solo baja el archivo, no envía nada. Las copias
automáticas en Drive, si se activan, salen cifradas hacia la cuenta de la propia persona.

Este repositorio es público. **Nunca** contiene bases de datos, backups, exportaciones ni datos financieros reales:
`.gitignore` los excluye. La app no se conecta a bancos ni guarda números de tarjeta, contraseñas o credenciales.
