package com.hoymoni.app

import android.content.Context
import android.os.Handler
import android.os.Looper
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/// Exportación semanal a Google Sheets (D87). Es una tarea aparte de las
/// copias en Drive (`DriveBackupWorker`), con su propio nombre, su propio
/// Dart sin pantalla (`sheetsMain`) y su propio canal: si una falla o está
/// apagada, la otra sigue igual. No lleva ningún dato.
class SheetsExportWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    private val main = Handler(Looper.getMainLooper())
    private val done = CountDownLatch(1)

    @Volatile
    private var outcome = RETRY
    private var engine: FlutterEngine? = null

    override fun doWork(): Result {
        main.post { start() }
        // Android corta el trabajo a los 10 minutos.
        done.await(LIMIT_MINUTES, TimeUnit.MINUTES)
        main.post { stop() }
        return if (outcome == RETRY && runAttemptCount < MAX_RETRIES) {
            Result.retry()
        } else {
            Result.success()
        }
    }

    override fun onStopped() {
        done.countDown()
    }

    private fun start() {
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(applicationContext)
            loader.ensureInitializationComplete(applicationContext, null)
            val started = FlutterEngine(applicationContext)
            engine = started
            MethodChannel(started.dartExecutor.binaryMessenger, CHANNEL)
                .setMethodCallHandler { call, result ->
                    if (call.method == "finished") {
                        outcome = call.arguments as? String ?: RETRY
                        result.success(null)
                        done.countDown()
                    } else {
                        result.notImplemented()
                    }
                }
            started.dartExecutor.executeDartEntrypoint(
                DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "sheetsMain"),
            )
        } catch (e: Exception) {
            done.countDown()
        }
    }

    private fun stop() {
        engine?.destroy()
        engine = null
    }

    companion object {
        private const val CHANNEL = "finanzas/sheets"
        private const val PERIODIC = "hoja-sheets"
        private const val LATE = "hoja-sheets-atrasada"
        private const val RETRY = "retry"
        private const val MAX_RETRIES = 3
        private const val RETRY_HOURS = 2L
        private const val LIMIT_MINUTES = 9L
        private const val WEEK_DAYS = 7L

        /// Lo que la app le pide al teléfono.
        fun attach(context: Context, messenger: BinaryMessenger) {
            val app = context.applicationContext
            MethodChannel(messenger, CHANNEL).setMethodCallHandler { call, result ->
                when (call.method) {
                    "schedule" -> {
                        schedule(
                            app,
                            call.argument<Int>("delayMinutes")!!.toLong(),
                            call.argument<Boolean>("wifiOnly")!!,
                            call.argument<Boolean>("replace")!!,
                        )
                        result.success(null)
                    }
                    "catchUp" -> {
                        catchUp(app, call.argument<Boolean>("wifiOnly")!!)
                        result.success(null)
                    }
                    "cancel" -> {
                        WorkManager.getInstance(app).cancelUniqueWork(PERIODIC)
                        WorkManager.getInstance(app).cancelUniqueWork(LATE)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        private fun constraints(wifiOnly: Boolean) = Constraints.Builder()
            .setRequiredNetworkType(
                if (wifiOnly) NetworkType.UNMETERED else NetworkType.CONNECTED,
            )
            .setRequiresBatteryNotLow(true)
            .build()

        /// Cada semana; la primera, el día que le toca a la próxima copia
        /// (lo calcula la app).
        private fun schedule(context: Context, delayMinutes: Long, wifiOnly: Boolean, replace: Boolean) {
            val work = PeriodicWorkRequestBuilder<SheetsExportWorker>(WEEK_DAYS, TimeUnit.DAYS)
                .setConstraints(constraints(wifiOnly))
                .setInitialDelay(delayMinutes, TimeUnit.MINUTES)
                .setBackoffCriteria(BackoffPolicy.LINEAR, RETRY_HOURS, TimeUnit.HOURS)
                .build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                PERIODIC,
                if (replace) {
                    ExistingPeriodicWorkPolicy.CANCEL_AND_REENQUEUE
                } else {
                    ExistingPeriodicWorkPolicy.KEEP
                },
                work,
            )
        }

        /// Una exportación que el teléfono no hizo a tiempo: apenas se pueda.
        private fun catchUp(context: Context, wifiOnly: Boolean) {
            val work = OneTimeWorkRequestBuilder<SheetsExportWorker>()
                .setConstraints(constraints(wifiOnly))
                .setBackoffCriteria(BackoffPolicy.LINEAR, RETRY_HOURS, TimeUnit.HOURS)
                .build()
            WorkManager.getInstance(context)
                .enqueueUniqueWork(LATE, ExistingWorkPolicy.KEEP, work)
        }
    }
}
