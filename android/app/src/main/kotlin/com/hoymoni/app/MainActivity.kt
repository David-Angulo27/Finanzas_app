package com.hoymoni.app

import android.Manifest
import android.app.Activity
import android.app.ActivityManager
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.provider.Settings
import android.view.WindowManager
import androidx.core.app.ActivityCompat
import androidx.core.content.FileProvider
import com.google.mlkit.common.MlKit
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.concurrent.thread

/// Canal "finanzas/files" (D34):
/// - pickFile: selector de documentos del sistema; devuelve nombre y bytes.
/// - pickBackup: copia de seguridad elegida; se copia a la caché de la app
///   por partes (puede pesar decenas de MB) y se devuelve su ruta.
/// - saveToDrive: abre "Subir a Drive" de Google Drive con la copia recién
///   creada; `false` si Drive no está instalado (D56).
/// - saveBackupAs: "Guardar como" del sistema; copia la copia por partes al
///   lugar elegido; `false` si la persona cancela.
/// No pide permisos de almacenamiento: el usuario concede acceso solo al
/// archivo elegido. Los comprobantes van aparte (AttachmentChannel).
///
/// Canal "finanzas/security" (D46):
/// - setSecure: oculta la app en "recientes" y bloquea capturas
///   (FLAG_SECURE).
/// - notificationPrompt: si Android todavía deja preguntar por las
///   notificaciones (D72).
/// - openNotificationSettings, openAppSettings: los ajustes del teléfono.
/// - openMail: un correo nuevo.
/// - cameraGranted, askCamera: el permiso de cámara (D102), que piden el
///   escáner de facturas y la foto de un comprobante al usarlos. askCamera
///   responde "granted", "denied" o "blocked".
/// - prepareScanner: arranca ML Kit para leer QR (D102). Su arranque automático
///   está quitado del manifiesto para no demorar la apertura (D66); arrancarlo
///   otra vez no hace nada.
///
/// Es una FlutterFragmentActivity porque la huella (local_auth) la necesita.
class MainActivity : FlutterFragmentActivity() {
    private var pending: MethodChannel.Result? = null
    private var copyToCache = false
    private val attachments = AttachmentChannel(this)
    private val calendar = CalendarChannel(this)
    private val textReader = TextChannel(this)
    private var saveSource: File? = null
    private var capture: MethodChannel? = null
    private var pendingScreen: MethodChannel.Result? = null
    private var pendingPermission: MethodChannel.Result? = null
    private var ai: DeviceAi? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        removeOtherTasks()
        AppShortcuts.publish(this)
        if (savedInstanceState == null) {
            CaptureNotices.readOpened(intent)
            AppShortcuts.read(intent)
        }
    }

    /// Una sola copia de la app (D89). Después de forzar el cierre, "recientes"
    /// conserva la tarea vieja, y un acceso directo abre otra: al tocar la vieja
    /// quedarían dos copias, cada una con su base abierta y sus tareas diarias.
    /// Se quitan las demás tareas de esta pantalla.
    private fun removeOtherTasks() {
        val manager = getSystemService(ActivityManager::class.java) ?: return
        for (task in manager.appTasks) {
            val info = try {
                task.taskInfo
            } catch (e: IllegalArgumentException) {
                null
            } ?: continue
            val id = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                info.taskId
            } else {
                @Suppress("DEPRECATION")
                info.persistentId
            }
            if (id == taskId) continue
            // Sin la app viva, la tarea no informa baseActivity; el Intent con
            // que se creó sí queda.
            val root = info.baseActivity ?: info.baseIntent?.component
            if (root?.className != MainActivity::class.java.name) continue
            task.finishAndRemoveTask()
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        CaptureNotices.readOpened(intent)
        AppShortcuts.read(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        configureCapture(flutterEngine)
        TodayWidgetStore.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        DriveBackupWorker.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        SheetsExportWorker.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        attachments.attach(flutterEngine.dartExecutor.binaryMessenger)
        calendar.attach(flutterEngine.dartExecutor.binaryMessenger)
        textReader.attach(flutterEngine.dartExecutor.binaryMessenger)
        AppShortcuts.attach(this, flutterEngine.dartExecutor.binaryMessenger)
        ai = DeviceAi(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "finanzas/files")
            .setMethodCallHandler { call, result ->
                if (call.method !in setOf(
                        "pickFile", "pickBackup", "saveToDrive", "saveBackupAs",
                    )
                ) {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                if (pending != null) {
                    result.error("busy", "Ya hay un selector abierto", null)
                    return@setMethodCallHandler
                }
                try {
                    if (call.method == "saveToDrive") {
                        saveToDrive(File(call.argument<String>("path")!!), result)
                    } else if (call.method == "saveBackupAs") {
                        saveBackupAs(File(call.argument<String>("path")!!), result)
                    } else {
                        val types = call.argument<List<String>>("mimeTypes") ?: listOf("*/*")
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(Intent.EXTRA_MIME_TYPES, types.toTypedArray())
                        }
                        copyToCache = call.method == "pickBackup"
                        pending = result
                        startActivityForResult(intent, PICK_FILE)
                    }
                } catch (e: ActivityNotFoundException) {
                    pending = null
                    result.error("unavailable", "No hay una app para hacer esto", null)
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "finanzas/security")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "setSecure" -> {
                        if (call.argument<Boolean>("enabled") == true) {
                            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        } else {
                            window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        }
                        result.success(null)
                    }
                    "notificationPrompt" -> result.success(notificationPrompt())
                    "openNotificationSettings" ->
                        openSystemScreen(listOf(notificationSettings(), appSettings()), result)
                    "openMail" -> result.success(openMail(call.argument<String>("uri")))
                    "openSheet" -> result.success(openSheet(call.argument<String>("uri")))
                    "openAppSettings" -> openSystemScreen(listOf(appSettings()), result)
                    "appVersion" -> result.success(appVersion())
                    "cameraGranted" -> result.success(
                        CaptureSettings.isGranted(this, Manifest.permission.CAMERA),
                    )
                    "askCamera" -> ask(Manifest.permission.CAMERA, result)
                    "prepareScanner" -> {
                        MlKit.initialize(applicationContext)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    /// Canal "finanzas/capture" (D66):
    /// - takeSharedText: el mensaje que se compartió desde otra app.
    /// - takeCaptures: los mensajes que llegaron con la app abierta.
    /// - listen: qué apps escuchar.
    /// - showNotice, closeNotice, keepNotices, takeConfirmations, takeOpened:
    ///   los avisos de lo detectado (CaptureNotices).
    /// - isAllowed / openPermission: acceso a las notificaciones.
    /// - reconnect, autoStart, openAutoStart, phoneCare, openBattery: que el
    ///   teléfono no detenga la captura (CaptureLink).
    /// - canReceiveSms, askReceiveSms, askReadSms: los dos permisos de SMS (D76).
    ///   Los que preguntan responden "granted", "denied" o "blocked" (el
    ///   teléfono ya no pregunta: solo se cambia en sus ajustes).
    /// - bankMessages: los SMS de bancos que ya están en el teléfono.
    /// - messagingApps, installedApps: para elegir las apps de bancos.
    private fun configureCapture(flutterEngine: FlutterEngine) {
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CaptureHub.CHANNEL,
        )
        capture = channel
        CaptureHub.app = channel
        channel.setMethodCallHandler { call, result ->
            if (CaptureNotices.handle(this, call, result)) return@setMethodCallHandler
            when (call.method) {
                "takeSharedText" -> result.success(SharedText.take())
                "takeCaptures" -> result.success(CaptureHub.take())
                "takeConfirmations" -> result.success(CaptureHub.takeConfirmations())
                "listen" -> {
                    val wallet = call.argument<List<String>>(CaptureSettings.WALLET).orEmpty()
                    val banks = call.argument<List<String>>(CaptureSettings.BANK).orEmpty()
                    val sms = call.argument<Boolean>(CaptureSettings.SMS) ?: false
                    if (wallet.isNotEmpty() || banks.isNotEmpty() || sms) {
                        CaptureNotices.createChannels(this)
                    }
                    CaptureSettings.save(this, wallet, banks, sms)
                    result.success(null)
                }
                "canReceiveSms" -> result.success(
                    CaptureSettings.isGranted(this, Manifest.permission.RECEIVE_SMS),
                )
                "askReceiveSms" -> ask(Manifest.permission.RECEIVE_SMS, result)
                "askReadSms" -> ask(Manifest.permission.READ_SMS, result)
                "bankMessages" -> readBankMessages(call.argument<Long>("since") ?: 0, result)
                "messagingApps" -> result.success(MessagingApps.of(this).toList())
                "installedApps" -> result.success(
                    MessagingApps.installed(this, call.argument<List<String>>("apps").orEmpty()),
                )
                "isAllowed" -> result.success(CaptureSettings.isAllowed(this))
                "openPermission" ->
                    openSystemScreen(CaptureSettings.permissionScreens(this), result)
                "reconnect" -> CaptureLink.reconnect(this) { result.success(it) }
                "autoStart" -> result.success(CaptureLink.autoStart(this))
                "openAutoStart" ->
                    openSystemScreen(CaptureLink.autoStartScreens(this), result)
                "phoneCare" -> result.success(CaptureLink.phoneCare(this))
                "openBattery" -> openSystemScreen(CaptureLink.batteryScreens(), result)
                else -> result.notImplemented()
            }
        }
    }

    /// Pide un permiso y responde cuando la persona contesta.
    private fun ask(permission: String, result: MethodChannel.Result) {
        if (CaptureSettings.isGranted(this, permission)) return result.success("granted")
        pendingPermission?.success("denied")
        pendingPermission = result
        ActivityCompat.requestPermissions(this, arrayOf(permission), ASK_PERMISSION)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != ASK_PERMISSION) return
        val result = pendingPermission ?: return
        pendingPermission = null
        val permission = permissions.firstOrNull()
        result.success(
            when {
                // Cerró la pregunta sin contestar.
                permission == null -> "denied"
                CaptureSettings.isGranted(this, permission) -> "granted"
                shouldShowRequestPermissionRationale(permission) -> "denied"
                else -> "blocked"
            },
        )
    }

    private fun readBankMessages(since: Long, result: MethodChannel.Result) {
        if (!CaptureSettings.isGranted(this, Manifest.permission.READ_SMS)) {
            return result.error("denied", "Falta el permiso", null)
        }
        val context = applicationContext
        thread {
            // Solo el tipo del error: el mensaje podría traer datos.
            val found = runCatching { SmsInbox.since(context, since) }
            runOnUiThread {
                found.fold(
                    { result.success(it) },
                    { result.error("read", it.javaClass.simpleName, null) },
                )
            }
        }
    }

    /// "none": antes de Android 13 no hay pregunta, solo ajustes. "again": ya
    /// dijo que no una vez y Android deja preguntar otra. "unknown": nunca se ha
    /// preguntado, o Android ya no deja (no hay forma de distinguirlo).
    private fun notificationPrompt(): String = when {
        Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU -> "none"
        shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS) -> "again"
        else -> "unknown"
    }

    /// Abre la app de correo; `false` si no hay ninguna.
    /// La versión instalada ("1.0.0"), la de `version:` en pubspec.yaml.
    private fun appVersion(): String? = try {
        val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, 0)
        }
        info.versionName
    } catch (e: PackageManager.NameNotFoundException) {
        null
    }

    private fun openMail(uri: String?): Boolean {
        if (uri == null || !uri.startsWith("mailto:")) return false
        return try {
            startActivity(Intent(Intent.ACTION_SENDTO, Uri.parse(uri)))
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    /// Abre la hoja de Google Sheets que creó la app (D87), en la app de
    /// Sheets o en el navegador, o el formulario de sugerencias (D92). Solo
    /// enlaces https de docs.google.com.
    private fun openSheet(uri: String?): Boolean {
        val parsed = uri?.let(Uri::parse) ?: return false
        if (parsed.scheme != "https" || parsed.host != "docs.google.com") return false
        return try {
            startActivity(Intent(Intent.ACTION_VIEW, parsed))
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    private fun appSettings() = Intent(
        Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
        Uri.fromParts("package", packageName, null),
    )

    private fun notificationSettings(): Intent =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
        } else {
            appSettings()
        }

    /// Se espera a que la persona vuelva, para que el regreso no pida el PIN.
    private fun openSystemScreen(screens: List<Intent>, result: MethodChannel.Result) {
        pendingScreen?.success(null)
        pendingScreen = null
        for (screen in screens) {
            try {
                startActivityForResult(screen, SYSTEM_SCREEN)
                pendingScreen = result
                return
            } catch (e: ActivityNotFoundException) {
                continue
            } catch (e: SecurityException) {
                continue
            }
        }
        result.error("unavailable", "No hay una app para hacer esto", null)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        // Sin la app, los mensajes se leen aparte (CaptureHub).
        if (CaptureHub.app === capture) CaptureHub.app = null
        attachments.detach()
        calendar.detach()
        textReader.detach()
        AppShortcuts.detach()
        ai?.close()
        ai = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /// "Subir a Drive" con la copia. Se espera a que la persona vuelva de
    /// Drive (startActivityForResult) para que el regreso no pida el PIN.
    private fun saveToDrive(file: File, result: MethodChannel.Result) {
        val uri = FileProvider.getUriForFile(this, "$packageName.files", file)
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = "application/octet-stream"
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_TITLE, file.name)
            clipData = ClipData.newRawUri(file.name, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            setPackage(DRIVE_PACKAGE)
        }
        try {
            pending = result
            startActivityForResult(intent, SAVE_DRIVE)
        } catch (e: ActivityNotFoundException) {
            pending = null
            result.success(false)
        }
    }

    private fun saveBackupAs(file: File, result: MethodChannel.Result) {
        val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "application/octet-stream"
            putExtra(Intent.EXTRA_TITLE, file.name)
        }
        saveSource = file
        pending = result
        startActivityForResult(intent, SAVE_FILE)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == SYSTEM_SCREEN) {
            pendingScreen?.success(null)
            pendingScreen = null
            return
        }
        if (requestCode !in setOf(PICK_FILE, SAVE_DRIVE, SAVE_FILE)) return
        val result = pending ?: return
        pending = null
        if (requestCode == SAVE_DRIVE) {
            // Drive no informa si subió el archivo: basta con que se abrió.
            result.success(true)
            return
        }
        if (requestCode == SAVE_FILE) {
            val source = saveSource
            saveSource = null
            onSaveAs(result, resultCode, data?.data, source)
            return
        }
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            copyToCache = false
            result.success(null)
            return
        }
        if (copyToCache) {
            copyToCache = false
            try {
                result.success(copyBackup(uri))
            } catch (e: Exception) {
                result.error("read", e.message, null)
            }
            return
        }
        try {
            val name = displayName(uri)
            val mime = contentResolver.getType(uri) ?: "application/octet-stream"
            val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
            if (bytes == null) {
                result.error("read", "No se pudo leer el archivo", null)
                return
            }
            if (bytes.size > MAX_BYTES) {
                result.error("size", "El archivo es demasiado grande (máx. 20 MB)", null)
                return
            }
            result.success(mapOf("name" to name, "mimeType" to mime, "bytes" to bytes))
        } catch (e: Exception) {
            result.error("read", e.message, null)
        }
    }

    private fun onSaveAs(result: MethodChannel.Result, resultCode: Int, uri: Uri?, source: File?) {
        if (resultCode != Activity.RESULT_OK || uri == null || source == null) {
            result.success(false)
            return
        }
        try {
            val output = contentResolver.openOutputStream(uri, "w")
                ?: throw IllegalStateException("No se pudo escribir en ese lugar")
            output.use { out -> source.inputStream().use { it.copyTo(out) } }
            result.success(true)
        } catch (e: Exception) {
            result.error("write", "No se pudo guardar la copia en ese lugar", null)
        }
    }

    /// Copia el archivo elegido a cache/respaldo-entrante (vaciada antes)
    /// sin cargarlo entero en memoria y devuelve la ruta.
    private fun copyBackup(uri: Uri): String {
        val dir = File(cacheDir, "respaldo-entrante")
        dir.deleteRecursively()
        dir.mkdirs()
        val safeName = displayName(uri).replace(Regex("[^A-Za-z0-9._-]"), "_")
        val target = File(dir, safeName.ifBlank { "copia" })
        val input = contentResolver.openInputStream(uri)
            ?: throw IllegalStateException("No se pudo leer el archivo")
        input.use { source -> target.outputStream().use { source.copyTo(it) } }
        return target.absolutePath
    }

    private fun displayName(uri: Uri): String {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
            ?.use { cursor ->
                if (cursor.moveToFirst()) {
                    val name = cursor.getString(0)
                    if (!name.isNullOrBlank()) return name
                }
            }
        return uri.lastPathSegment ?: "archivo"
    }

    companion object {
        private const val PICK_FILE = 4201
        private const val SYSTEM_SCREEN = 4210
        private const val ASK_PERMISSION = 4211
        private const val SAVE_DRIVE = 4203
        private const val SAVE_FILE = 4204
        private const val DRIVE_PACKAGE = "com.google.android.apps.docs"
        private const val MAX_BYTES = 20 * 1024 * 1024
    }
}
