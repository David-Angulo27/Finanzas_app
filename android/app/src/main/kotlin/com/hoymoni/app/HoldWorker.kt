package com.hoymoni.app

import android.content.Context
import android.os.Build
import androidx.work.ExistingWorkPolicy
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.OutOfQuotaPolicy
import androidx.work.WorkManager
import androidx.work.Worker
import androidx.work.WorkerParameters

/// Le pide a Android que no apague la app mientras termina de leer un SMS, por
/// si tarda más que lo que dura el aviso de que llegó. No lleva el mensaje ni
/// ningún dato: WorkManager los guardaría en disco.
class HoldWorker(context: Context, params: WorkerParameters) : Worker(context, params) {
    override fun doWork(): Result {
        val end = System.currentTimeMillis() + MAX_WAIT
        while (!isStopped && !CaptureHub.isIdle && System.currentTimeMillis() < end) {
            Thread.sleep(CHECK_EVERY)
        }
        return Result.success()
    }

    companion object {
        private const val NAME = "leer-sms"
        private const val MAX_WAIT = 60_000L
        private const val CHECK_EVERY = 250L

        fun start(context: Context) {
            val work = OneTimeWorkRequestBuilder<HoldWorker>().apply {
                // Antes de Android 12 pediría una notificación fija.
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    setExpedited(OutOfQuotaPolicy.RUN_AS_NON_EXPEDITED_WORK_REQUEST)
                }
            }.build()
            WorkManager.getInstance(context)
                .enqueueUniqueWork(NAME, ExistingWorkPolicy.KEEP, work)
        }
    }
}
