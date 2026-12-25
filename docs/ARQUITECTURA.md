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
    account/           inicio de sesión con Google (Firebase Authentication) y modo de cuenta guardado
    backup/            rutas de la app, crear/revisar/restaurar copias, cifrado de copias
    erase/             borrar todos los datos del teléfono (D60)
    notifications/     programar los recordatorios
    privacy/           qué versión de la política aceptó el usuario y cuándo
    security/          almacenamiento seguro, huella del PIN, biometría, ocultar la ventana
    sheets/            exportar a Google Sheets (D87)
  features/            un módulo por funcionalidad (onboarding, home, transactions, data_grid, debts, reconciliation, attachments, reports, backup, security, settings…)
  shared/emojis/       los dibujos propios (D83) y el dibujo de cada tipo de movimiento
  shared/widgets/      widgets reutilizables (importes, gráficos, filas que se reacomodan con letra grande)
test/                  espejo de lib/ + helpers (base de datos en memoria)
legal/                 páginas web de la política y de eliminar la cuenta (las hace tool/legal_pages.dart)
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

## Copias y bloqueo (Fase 9)

- `databaseProvider` se puede **suspender** (`databaseSuspendedProvider`): al restaurar una copia, todo lo
  que depende de la base de datos se descarta, la conexión se cierra, se reemplazan los archivos y al
  reanudar la app se reconstruye sola (`lib/app/data_restore.dart`, D45).
- `LockGate` (en el `builder` de `MaterialApp.router`) pinta la pantalla de bloqueo encima de la app sin
  desmontarla, con su propio `Navigator`. `AppLockController` (`lib/app/app_lock.dart`) decide cuándo
  bloquear con `PinRules`; el PIN y los ajustes viven en `flutter_secure_storage`, no en la base de datos
  (D46).
- Al abrir la app, `LaunchIntro` (`lib/app/launch_intro.dart`) pone `BrandIntro` (la animación de entrada)
  encima de todo, una sola vez; la app carga debajo y decide su destino. Mientras tapa, `introShowingProvider`
  hace esperar al bloqueo (y su huella) y al conteo del inicio (D64).
- Las pantallas del sistema que abre la app (cámara, selector, "Compartir", huella) pasan por
  `ExternalActivity` (`lib/data/io/guarded_io.dart`) para que volver de ellas no bloquee.
- Android: `MainActivity` es `FlutterFragmentActivity` (lo exige `local_auth`); el canal
  `finanzas/security` activa `FLAG_SECURE` y `finanzas/files` también elige el archivo de una copia.

## Cuenta (D56)

- `AuthService` (`lib/data/account/auth_service.dart`) es la única pieza que habla con Firebase; las pruebas
  usan uno falso. Firebase se inicia solo al usarlo: sin configuración la app abre igual.
- `accountProvider` (`lib/app/account.dart`) guarda cómo eligió entrar (Google o sin cuenta) y la sesión. El
  router lleva a la bienvenida (`/cuenta`) si no ha elegido o si la sesión de Google ya no está.
- `LockGate` tapa la pantalla hasta saber el estado del bloqueo y de la cuenta (sin parpadeos).
- Guardar una copia: `BackupExchange.saveToDrive` / `saveElsewhere` por el canal `finanzas/files`
  (`ACTION_SEND` a Drive y `ACTION_CREATE_DOCUMENT`); el archivo sale de `cache/respaldo-saliente/` por el
  `FileProvider` `${applicationId}.files`.

## Diseño y accesibilidad (Fase 10)

- Colores solo desde `lib/app/theme/` (`AppPalette` → `ColorScheme` claro/oscuro + `FinanceColors`), D50 (identidad Hoymoni).
- Las filas con importe usan `amountSlots` para que, con letra grande, el importe pase debajo (D48).
- Las llamadas a los canales nativos pasan por `callNative` (`lib/data/io/native_channel.dart`): si la
  plataforma no los tiene, el usuario ve un mensaje claro (D49).

## Avatares 3D (D65, D108)

```
assets/avatars/avatares_compartidos.glb  los 4 avatares en un archivo: esqueleto, 13 animaciones y variantes con
                                      teléfono o trofeo, hechos en Blender
domain/profile/avatar_config          AvatarConfig: personaje + piel + cabello + ojos ↔ clave guardada
features/profile/avatar/avatar_rig    AvatarRig: lee el .glb, reparte las caras por hueso, las ordena una vez y
                                      reproduce las animaciones
features/profile/avatar/avatar_models carga el archivo una sola vez y elige la variante de cada avatar
features/profile/avatar/avatar_3d     Avatar3d: animación, postura, luz y un drawVertices por cuadro
features/profile/avatar/avatar_motion AvatarMove: los gestos (saludar, saltar, celebrar…), en el recorrido y en D81
features/home/…/home_greeting         el saludo del inicio y el avatar que se asoma (D81)
features/capture/…/inbox_cleared_avatar  el avatar que celebra la bandeja vacía (D81)
app/theme/avatar_palette              5 pieles, 5 cabellos y 5 ojos, por nombre de material
features/profile/presentation/        AvatarView (círculo) y AvatarEditor
tool/avatar_moments_preview_test.dart los dos momentos del avatar, cuadro a cuadro
tool/avatar_preview_test.dart         genera una hoja PNG con los avatares para revisarlos
```

## Logros (D109, D111)

```
domain/achievements/achievement     los 20 logros en dos grupos, AchievementRules (qué se ganó con los datos de hoy
                                    y qué guardar) y AchievementTraces (si existe lo que da los de Descubre Hoymoni)
data/repositories/drift_achievement_repository  la tabla achievements (cuenta, celebradas y fecha), unlock y rastros
features/achievements/achievement_providers  calcula al cambiar los datos (solo con todo cargado), qué falta
                                    celebrar, unlockAchievementProvider (al hacer la acción) y el widget puesto
features/achievements/presentation/achievements_page  pantalla Logros en dos grupos (desde Ajustes e Inicio)
features/achievements/presentation/achievements_home_card  la tarjeta del trofeo en 3D en Inicio (D111)
features/achievements/presentation/achievement_try  "Probar": pista y a dónde lleva cada logro por descubrir
features/home/…/home_greeting         la celebración con el trofeo, una vez, en el lugar del globo de D81
```

## Interfaz (D62)

```
app/theme/palette, app_theme          colores y tema vigente (claro y oscuro)
app/theme/app_typography              Plus Jakarta Sans (incluida), grosores y números tabulares (D80)
app/theme/report_chart_colors         colores de los gráficos de Informes, solo para esa pantalla (D80)
app/theme/app_shapes                  radios, duraciones y sombras compartidas
app/theme/soft_transitions            pantallas, hojas, diálogos y calendarios animados
app/theme/onboarding_palette          degradados y botones del recorrido inicial
app/floating_nav_bar, tab_transition  isla inferior y cambio de pestaña
shared/widgets/glass_app_bar          barra superior de vidrio; `header` para buscador o filtros fijos (D80)
app/shell (BackdropGroup)             la barra de arriba y la isla difuminan el fondo una sola vez, juntas (D80)
shared/widgets/cached_shadow          sombra de tarjeta difuminada una vez como imagen y estirada (Informes, D80)
shared/widgets/page_list_view         lista que pasa por detrás de esa barra (toda pantalla nueva usa las dos)
shared/emojis/hoymoni_emoji          qué dibujo corresponde a cada emoji (D83)
shared/widgets/emoji_view            EmojiIcon, EmojiAvatar y EmojiText: todo emoji en pantalla pasa por aquí
features/reports/…/report_charts      gráficos de Informes: barras, líneas y repartos
shared/widgets/page_insets            margen inferior de las listas (alto de la isla)
shared/widgets/list_divider           separadores alineados con el texto
features/home/.../spending_wheel      ruleta de gastos del inicio
tool/report_charts_preview_test.dart  los gráficos con casos difíciles, en claro y oscuro
tool/emoji_images.dart                convierte los SVG en assets/emojis/ (light y dark)
tool/interface_preview_test.dart      capturas de las pantallas con datos inventados
```

## Captura automática (D66)

```
domain/capture/                           lector de SMS y notificaciones por capas (ver CAPTURA.md)
assets/capture/plantillas.json            formatos de mensajes de bancos
features/capture/phone_brand              pasos por marca para que el teléfono no la detenga
features/capture/capture_ai               IA del teléfono (canal finanzas/ai, DeviceAi.kt)
features/capture/template_updater         descarga de formatos nuevos
app/theme/capture_colors                  violeta propio de la captura
```

## Widgets "Gastos de hoy", largo y cuadrado (D71, D82)

```
domain/today/today_spending                los gastos de un día y su total por moneda
features/today_widget/today_widget_sync    cuándo se actualiza (también con la app cerrada)
features/today_widget/today_widget_content lo que dice, ya escrito, por fecha
features/today_widget/avatar_images        poses y tamaños del avatar para los widgets
features/today_widget/avatar_raster        lo convierte en PNG sin la tarjeta gráfica (D82)
data/io/widget_bridge                      canal finanzas/widget
android: TodayWidget.kt, TodayWidgetStore.kt, res/layout/today_widget*.xml (_square: el cuadrado)
tool/today_widget_images_test.dart         genera el personaje genérico y las vistas previas
```

## Permisos (D72)

```
features/permissions/permission_texts      todos los textos, en un solo lugar
features/permissions/permission_flow       cuándo y cómo se pide cada uno
features/permissions/presentation/         la hoja que explica y la pantalla Permisos
data/io/phone_permissions                  ajustes del teléfono (canal finanzas/security)
```

## Divisas, cuotas y préstamos (D67, D68)

```
domain/rates/                             tasa de cambio, conversión y tasas guardadas
domain/cards/installment_terms            intereses de las cuotas
domain/loans/                             cuota, plan de pagos, abonos y qué parte es gasto
features/rates, features/loans            pantallas
```

## Privacidad (D73, D74, D79)

```
domain/privacy/privacy_policy             el texto de la política, única fuente
domain/privacy/legal_info                 datos públicos de quien publica la app
data/privacy/privacy_consent_repository   qué versión se aceptó y cuándo
features/privacy/                         casilla, política, contacto
tool/legal_pages.dart → docs/*.html       las mismas páginas en la web (GitHub Pages); legal/, las direcciones viejas
ios/Runner/PrivacyInfo.xcprivacy          lo que pide Apple
```

Dónde queda cada cosa en el teléfono y cómo se protege (lo mismo que dice la política):

| Qué | Dónde | Protección |
|---|---|---|
| Base de datos y comprobantes | carpeta privada | la del teléfono; sin cifrado propio (D46) |
| Miniaturas y archivos por guardar o compartir | caché de la app | la limpieza diaria o el teléfono |
| Comprobantes por bajar de una copia | `respaldos/comprobantes-por-bajar.json` | su clave, en el almacén seguro mientras falten |
| Copias antes de restaurar (3) | `respaldos/previas` | igual; sin contraseña, no pasan a otro teléfono |
| PIN, clave de Drive, ajustes de seguridad y de Google Sheets (D87) | `flutter_secure_storage` | Android Keystore |
| Exportaciones y copia por guardar | carpeta temporal de la app | la limpia el teléfono |
| Copias fuera del teléfono | Drive o donde elija la persona | AES-256-GCM con su contraseña |
| Hoja "Hoymoni" de Google Sheets (D87) | Drive de la persona | su cuenta de Google; sin cifrado propio |

`eraseAllData` borra todo lo del teléfono y vacía el widget. Las de Drive, solo si la persona lo marca.

## Comprobantes (D84)

```
domain/attachments/attachment              reglas: tipos, peso, nombre, repetidos
domain/attachments/attachment_storage      agrupar por mes del movimiento y sumar
data/repositories/drift_attachment_repository   guardar (solo o junto con el movimiento), ver y borrar
data/repositories/attachment_cleaner       limpieza diaria de archivos sin dueño
data/io/attachment_picker, attachment_tools     canal finanzas/attachments: elegir, miniaturas, páginas de PDF, abrir
data/io/thumbnail_store                    miniaturas en la caché; se rehacen solas
features/attachments/presentation/         la sección, el visor y Ajustes › Comprobantes y almacenamiento
android: AttachmentChannel.kt   ios: AttachmentChannel en AppDelegate.swift
```

Un movimiento con archivos se registra siempre por `AttachmentDrafts.record` (o `recordAccount`, si crea una deuda o un préstamo).

## Copias automáticas en Drive (D77, D84)

```
domain/backup/drive_backup                reglas: permiso, cuántas copias, cuándo avisar
data/backup/drive_client                  permiso de Google y API de Drive (solo drive.appdata)
data/backup/drive_backup_repository       ajustes y clave, en el almacén seguro
data/backup/drive_backup_service          sube los comprobantes que falten y los datos, borra lo que sobra y baja lo pendiente
app/drive_backup, app/background_backup   providers y copia sin pantalla (backupMain)
DriveBackupWorker.kt                      WorkManager: cuándo corre y reintentos. No recibe datos
features/backup/presentation/drive_backup_section   pantalla
```

## Agregar al calendario (D86)

```
domain/recurring/calendar_event           el evento que sale de un recurrente de gasto (título, fecha, repetición, monto opcional)
data/io/calendar_bridge                   canal finanzas/calendar: ¿hay calendario?, abrir el evento lleno
features/recurring/presentation/calendar_event_sheet   la hoja del editor
android: CalendarChannel.kt (intent INSERT, primero Google Calendar)   ios: AppDelegate.swift (EventKitUI, iOS 17)
```

Sin permisos de calendario: la app nunca lee ni escribe el calendario, solo abre la app de calendario con el evento.

## Exportar a Google Sheets (D87)

```
domain/sheets/sheets_export               qué columnas, resumen por mes y categoría, totales con enteros, cuándo toca
data/sheets/sheets_client                 API de Sheets y Drive con drive.file (solo los archivos que crea la app)
data/sheets/sheets_layout                 formato de la hoja: encabezados, anchos, formato de número
data/sheets/sheets_export_repository      ajustes e ID de la hoja, en el almacén seguro; no viajan en las copias
data/sheets/sheets_export_service         crea la carpeta y la hoja "Hoymoni" y reescribe Movimientos, Resumen y Léeme
data/io/sheets_schedule                   programa la tarea semanal
app/sheets_export, app/background_sheets  providers y exportación sin pantalla
SheetsExportWorker.kt                     WorkManager, aparte del de las copias: si una falla, la otra sigue
features/sheets/presentation/sheets_export_page   Ajustes › Google Sheets
```

Los textos se escriben siempre como texto (`stringValue`), nunca como fórmulas. La hoja no va cifrada: lo dice la política.

## Compartir (D88)

```
domain/sharing/share_summary              el único modelo de lo que sale: deuda, préstamo, gasto compartido, movimiento, compra a cuotas
app/theme/share_card_palette              colores de la imagen "Resumen Hoymoni"
features/sharing/presentation/share_preview_page   vista previa: imagen o texto, ocultar concepto y nombres, comprobantes
data/io/file_sharer                       hoja de compartir del sistema; la imagen va a la carpeta temporal compartir/,
                                          que la limpieza diaria (attachment_cleaner) vacía
data/io/guarded_io                        al volver de la hoja de compartir no se pide el PIN
```

Lo que se comparte sale solo de `ShareSummary`, nunca de la operación completa: sin saldos, cuentas, bancos, tarjetas ni
SMS. Con intereses, se muestran estimados ("unos $X") y nunca la tasa.

## Accesos directos (D89)

```
data/io/app_shortcuts                     canal finanzas/shortcuts: qué acceso abrió la app (solo expense o income)
app/shell (_readShortcut)                 abre el registro con la app a la vista, después del PIN
android: AppShortcuts.kt (atajos del ícono, desde el código), AddExpenseTile.kt (mosaico de ajustes rápidos),
         MainActivity.removeOtherTasks (una sola copia de la app)        ios: Info.plist + ShortcutChannel
```

## Cuentas, tarjetas y deudas (D90, D96, D99, D104, D105)

```
domain/accounts/account_flow              "Entró" y "Salió" del mes de una cuenta, que cuadran con su saldo (D90)
domain/accounts/payment_key               llave Bre-B: tipos, validación y cómo se muestra a medias (D96)
domain/accounts/card_pocket               bolsillo de la tarjeta débito: disponible + bolsillos = saldo (D104)
domain/institutions/country, institution_catalog   35 países y sus bancos, el país sale de la moneda principal (D96)
domain/recurring/recurring_totals         cuánto se cobra al mes en cada cuenta y tarjeta (D104)
domain/debts/debt_overview, debt_history  el desglose de "Deuda" de Inicio y la historia de cada deuda (D105)
features/accounts/presentation/account_detail_page   la pantalla de cada cuenta (/inicio/cuentas/:id)
features/debts/presentation/debts_page, debt_detail_page   "Deudas" y cada deuda con una persona
```

## Monedas y tasas de referencia (D93, D94)

```
domain/rates/reference_rates              validar y elegir las tasas (banco central primero), sin double
data/rates/frankfurter_source             la petición a Frankfurter: base USD, 15 s, 512 KB como máximo
data/repositories/drift_reference_rates_repository   la caché (reference_rates)
app/reference_rates                       cuándo pedirlas (una vez al día; 6 h tras un fallo)
shared/widgets/currency_picker            el selector de monedas con bandera y buscador
```

## Pagos que se repiten, avances y ahorro (D98, D100, D101, D106)

```
domain/recurring/calendar_event           eventos de recurrentes, préstamos (forLoan) y tarjetas (forCard)
domain/cards/cash_advance                 avance: plan de cuotas con capital fijo y simulación (D100)
features/cards/presentation/cash_advance_sheet   registrar o editar un avance
domain/ledger/gmf                         4×1.000: el 0,4 % sugerido y cuándo recalcularlo (D106)
features/transactions/presentation/gmf_section   el interruptor del registro
```

El aporte a ahorros (D101) es un recurrente de transferencia con `is_savings` y su historial en `recurring_occurrences`.

## Facturas y recibos (D102, D103)

```
domain/invoices/dian_invoice              leer el QR de la DIAN (número, fecha, NIT, valores, CUFE)
domain/invoices/receipt_reader            leer un tiquete o un pantallazo: el TOTAL, la fecha, el NIT, el comercio
data/repositories/drift_invoice_repository   la tabla invoices, todo o nada con el gasto
data/io/text_reader                       canal finanzas/text: el lector de texto de ML Kit (Google Play)
features/invoices/presentation/invoice_scanner_page   la cámara (mobile_scanner), la galería y los archivos
android: TextChannel.kt, MlKitStarter.kt (ML Kit se arranca una sola vez, para todos)
```

Nada se guarda solo: lo leído llena el registro y la persona revisa y guarda.

## Notificaciones y su destino (D107)

`domain/reminders/reminder_planner` da a cada aviso su `ReminderTarget`, y `reminderRoute` (`app/router.dart`) lo
convierte en la pantalla que se abre. Solo se acepta un id con forma de id.

## Recorrido inicial (D95, D110)

```
features/onboarding/presentation/onboarding_features   las seis pantallas de lo que hace la app
features/onboarding/presentation/onboarding_hero       el avatar del recorrido, con el teléfono o el trofeo
domain/profile/setup_progress            cuándo sale "Termina de configurar" en Inicio
```

Los números de los pasos están en un solo lugar (`OnboardingSteps`).

## Dibujo por tipo de movimiento (D83)

`shared/emojis/transaction_drawing` decide el dibujo de lo que no tiene categoría (transferencias, pagos de tarjeta y de
deuda, préstamos). Lo usan la lista de movimientos y la tabla de Datos, para que se vean igual.

## Saldo insuficiente (D70)

`guardFunds` revisa los saldos al final de cada transacción que mueve dinero. Como todas las pantallas escriben por los
repositorios, ninguna puede dejar una cuenta en negativo.

## Identidad de cuentas y tarjetas (D63)

```
domain/institutions/institution           catálogo, 12 colores (claves) y franquicias
domain/institutions/institution_detector  reconoce la entidad en un nombre; iniciales
domain/institutions/account_look          lo que se guarda (AccountLook) y lo que se edita (LookDraft)
app/theme/look_palette                    tonos de los 12 colores
features/institutions/                    sección del formulario, selector y espera al escribir
shared/widgets/entity_avatar, credit_card_face
main_demo.dart, dev/demo_data             modo demo (fuera de la app publicada)
```

## Navegación

`go_router` con `StatefulShellRoute`: 5 pestañas (Inicio, Movimientos, Datos, Informes, Ajustes), cada
una con su pila. Si el recorrido inicial no se completó, el router lleva a `/bienvenida` (D110: 13 pasos en un
`PageView`, que incluye elegir la cuenta); después, si cerró sesión o Google revocó la sesión, a `/cuenta`.
Las piezas del recorrido están en `features/onboarding/presentation/`: `onboarding_widgets` (escenario, fondo,
puntos, botones y paralaje), `onboarding_hero` (el avatar, su lugar y lo que tiene en la mano en cada paso, y
`OnboardingSteps`, el número de cada paso), `onboarding_features` (las seis pantallas de lo que hace la app) y
`onboarding_art` (tarjetas). Todo sigue a un `ValueNotifier` con la posición del `PageView`.

## Preparación para el futuro

- **Sincronización / nube**: ids UUID v7, `createdAt`/`updatedAt` en cada entidad y borrado lógico.
  Los repositorios son interfaces: se puede añadir una implementación remota sin tocar la UI.
- **iOS**: los canales propios tienen versión en Swift y los permisos están declarados, pero falta
  compilar y probar en una Mac (D49).
- **Copia en la nube**: el archivo de copia es autocontenido y se cifra en el teléfono; se guarda
  en Drive con la app de Drive (D56) o sola, con su API (D77).
- **Cifrado de la base de datos**: `sqlite3` 3.x permite usar SQLCipher/SQLite3MultipleCiphers mediante
  opciones de hook; aplazado (D46).
