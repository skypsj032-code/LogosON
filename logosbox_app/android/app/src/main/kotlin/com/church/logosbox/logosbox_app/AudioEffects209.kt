package com.church.logosbox.logosbox_app

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.media.audiofx.DynamicsProcessing
import android.media.audiofx.Equalizer
import android.media.audiofx.LoudnessEnhancer
import android.os.Build
import android.os.StatFs
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 5.26.209: volume stabilization (DynamicsProcessing + LoudnessEnhancer),
 * vocal boost EQ, free storage check, and scheduled-recording failure notice.
 *
 * Effects attach to the global output mix (session 0). Some devices refuse
 * session 0; failures are swallowed and reported back as "applied=false".
 */
internal object AudioEffects209 {
    const val CHANNEL = "logoson/audio209"
    private const val NOTICE_CHANNEL = "logoson_schedule_failure"

    private var loudness: LoudnessEnhancer? = null
    private var dynamics: DynamicsProcessing? = null
    private var equalizer: Equalizer? = null

    fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "apply" -> {
                val stabilize = call.argument<Boolean>("stabilize") == true
                val vocal = call.argument<Boolean>("vocalBoost") == true
                result.success(apply(stabilize, vocal))
            }
            "freeBytes" -> result.success(freeBytes(context))
            "notifyScheduleFailure" -> {
                notifyScheduleFailure(context, call.argument<String>("reason").orEmpty())
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    @Synchronized
    fun apply(stabilize: Boolean, vocal: Boolean): Boolean {
        var ok = true
        ok = runCatching { applyStabilizer(stabilize) }.isSuccess && ok
        ok = runCatching { applyVocal(vocal) }.isSuccess && ok
        return ok
    }

    @Synchronized
    fun releaseAll() {
        runCatching { applyStabilizer(false) }
        runCatching { applyVocal(false) }
    }

    private fun applyStabilizer(enabled: Boolean) {
        if (!enabled) {
            loudness?.runCatchingRelease { it.enabled = false; it.release() }
            loudness = null
            if (Build.VERSION.SDK_INT >= 28) {
                dynamics?.runCatchingRelease { it.enabled = false; it.release() }
            }
            dynamics = null
            return
        }
        if (loudness == null) {
            loudness = LoudnessEnhancer(0).apply {
                setTargetGain(600) // +6 dB make-up gain for quiet speech
                this.enabled = true
            }
        }
        if (Build.VERSION.SDK_INT >= 28 && dynamics == null) {
            val config = DynamicsProcessing.Config.Builder(
                DynamicsProcessing.VARIANT_FAVOR_FREQUENCY_RESOLUTION,
                1, true, 1, true, 1, true, 1, true,
            ).build()
            dynamics = DynamicsProcessing(0, 0, config).apply {
                val limiter = DynamicsProcessing.Limiter(
                    true, true, 0, 1f, 60f, 10f, -2f, 0f,
                )
                setLimiterAllChannelsTo(limiter)
                this.enabled = true
            }
        }
    }

    private fun applyVocal(enabled: Boolean) {
        if (!enabled) {
            equalizer?.runCatchingRelease { it.enabled = false; it.release() }
            equalizer = null
            return
        }
        if (equalizer != null) return
        equalizer = Equalizer(0, 0).apply {
            val range = bandLevelRange
            val boost = (range[1] / 2).toShort()
            val cut = (range[0] / 3).toShort()
            for (band in 0 until numberOfBands) {
                val hz = getCenterFreq(band.toShort()) / 1000
                val level = when {
                    hz in 1000..4000 -> boost
                    hz < 200 -> cut
                    else -> 0
                }
                setBandLevel(band.toShort(), level)
            }
            this.enabled = true
        }
    }

    private inline fun <T> T.runCatchingRelease(block: (T) -> Unit) {
        try { block(this) } catch (_: Throwable) {}
    }

    fun freeBytes(context: Context): Long = try {
        val stat = StatFs(context.filesDir.absolutePath)
        stat.availableBytes
    } catch (_: Throwable) {
        -1L
    }

    /** Posts a visible notice when a scheduled recording could not start or failed. */
    fun notifyScheduleFailure(context: Context, reason: String) {
        runCatching {
            val nm = context.getSystemService(NotificationManager::class.java) ?: return
            if (Build.VERSION.SDK_INT >= 26) {
                nm.createNotificationChannel(
                    NotificationChannel(NOTICE_CHANNEL, "예약 녹화 알림", NotificationManager.IMPORTANCE_DEFAULT),
                )
            }
            val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
            val pi = launch?.let {
                PendingIntent.getActivity(
                    context, 20901, it,
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
            }
            val text = if (reason.isBlank()) "예약 녹화를 시작하지 못했어요." else "예약 녹화를 시작하지 못했어요. $reason"
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                android.app.Notification.Builder(context, NOTICE_CHANNEL)
            } else {
                @Suppress("DEPRECATION") android.app.Notification.Builder(context)
            }
            builder.setSmallIcon(android.R.drawable.stat_notify_error)
                .setContentTitle("예약 녹화 실패")
                .setContentText(text)
                .setAutoCancel(true)
            if (pi != null) builder.setContentIntent(pi)
            nm.notify(20902, builder.build())
        }
    }

    /** Minimum free space required before a recording starts (150 MB). */
    const val MIN_FREE_BYTES = 150L * 1024L * 1024L

    fun hasRoomForRecording(context: Context): Boolean {
        val free = freeBytes(context)
        return free < 0 || free >= MIN_FREE_BYTES
    }
}
