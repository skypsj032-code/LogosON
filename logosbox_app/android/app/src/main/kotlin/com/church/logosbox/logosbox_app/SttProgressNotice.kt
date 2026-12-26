package com.church.logosbox.logosbox_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build

/** 5.26.202: AI 음성 받아쓰기(STT) progress in the Android notification shade. */
object SttProgressNotice {
    private const val CHANNEL = "logoson_stt_progress"
    private const val NOTIFY_ID = 5262023

    private fun manager(c: Context) =
        c.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager

    private fun ensureChannel(nm: NotificationManager) {
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "음성 받아쓰기 진행", NotificationManager.IMPORTANCE_LOW).apply {
                    setShowBadge(false)
                }
            )
        }
    }

    private fun contentIntent(c: Context): PendingIntent {
        val launch = Intent(c, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        return PendingIntent.getActivity(
            c, NOTIFY_ID, launch,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    @Suppress("DEPRECATION")
    private fun builder(c: Context): Notification.Builder =
        if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, CHANNEL) else Notification.Builder(c)

    fun show(c: Context, title: String, stage: String, percent: Int, indeterminate: Boolean) {
        val nm = manager(c) ?: return
        ensureChannel(nm)
        val pct = percent.coerceIn(0, 99)
        val text = if (indeterminate || pct <= 0) stage else "$stage · $pct%"
        val n = builder(c)
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title.ifBlank { "음성 받아쓰기 진행 중" })
            .setContentText(text)
            .setProgress(100, pct, indeterminate)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(contentIntent(c))
            .setCategory(Notification.CATEGORY_PROGRESS)
            .build()
        runCatching { nm.notify(NOTIFY_ID, n) }
    }

    fun complete(c: Context, success: Boolean, message: String) {
        val nm = manager(c) ?: return
        ensureChannel(nm)
        val n = builder(c)
            .setSmallIcon(if (success) android.R.drawable.stat_sys_download_done else android.R.drawable.stat_notify_error)
            .setContentTitle(if (success) "음성 받아쓰기 완료" else "음성 받아쓰기 실패")
            .setContentText(message)
            .setStyle(Notification.BigTextStyle().bigText(message))
            .setOngoing(false)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(contentIntent(c))
            .build()
        runCatching { nm.notify(NOTIFY_ID, n) }
    }

    fun cancel(c: Context) {
        runCatching { manager(c)?.cancel(NOTIFY_ID) }
    }
}
