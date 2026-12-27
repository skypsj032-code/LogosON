package com.church.logosbox.logosbox_app

import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 5.26.213: "예배 10분 전 알림" — per-category local reminders
 * (주일예배 · 수요예배 · 금요철야/기도회 · 새벽예배), all OFF by default.
 *
 * One alarm per enabled category is kept for its next reminder (service start - 10 min).
 * Exact alarms are used only when allowed (canScheduleExactAlarms on API 31+);
 * otherwise an inexact setAndAllowWhileIdle alarm is used, so a missing
 * SCHEDULE_EXACT_ALARM permission never crashes the app.
 */
internal object WorshipReminderScheduler213 {
    const val CHANNEL = "logoson/worship213"
    const val PREFS = "logoson_worship_reminder_213"
    const val ACTION_FIRE = "com.church.logosbox.logosbox_app.WORSHIP_REMINDER_213"
    const val EXTRA_CATEGORY = "category"
    const val LEAD_MS = 10L * 60L * 1000L
    private const val NOTIF_CHANNEL = "logoson_worship_reminder_213"
    private const val NOTIF_BASE = 21300

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun isEnabled(c: Context, cat: WorshipTimetable213.Category): Boolean =
        prefs(c).getBoolean("enabled_" + cat.key, false)

    fun setEnabled(c: Context, cat: WorshipTimetable213.Category, enabled: Boolean) {
        prefs(c).edit().putBoolean("enabled_" + cat.key, enabled).apply()
        if (enabled) scheduleCategory(c, cat) else cancelCategory(c, cat)
    }

    private fun categoryOf(key: String?): WorshipTimetable213.Category? =
        WorshipTimetable213.Category.entries.firstOrNull { it.key == key }

    /** Next reminder time for a category (service start - 10 min), or 0 when none. */
    fun nextReminderMs(cat: WorshipTimetable213.Category, nowMs: Long): Long {
        // A reminder fires 10 min before start, so look for services starting after now + 10 min
        // that have not started; if the reminder moment already passed but service not started,
        // skip to the following occurrence.
        val next = WorshipTimetable213.occurrencesAfter(nowMs + LEAD_MS) { it.category == cat }
        return next.firstOrNull()?.startMs?.minus(LEAD_MS) ?: 0L
    }

    fun nextServiceName(cat: WorshipTimetable213.Category, nowMs: Long): String =
        WorshipTimetable213.occurrencesAfter(nowMs + LEAD_MS) { it.category == cat }.firstOrNull()?.name.orEmpty()

    private fun alarmIntent(c: Context, cat: WorshipTimetable213.Category): PendingIntent =
        PendingIntent.getBroadcast(
            c,
            NOTIF_BASE + cat.ordinal,
            Intent(c, WorshipReminderReceiver213::class.java).setAction(ACTION_FIRE).putExtra(EXTRA_CATEGORY, cat.key),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    fun canUseExact(am: AlarmManager): Boolean =
        Build.VERSION.SDK_INT < 31 || runCatching { am.canScheduleExactAlarms() }.getOrDefault(false)

    fun scheduleCategory(c: Context, cat: WorshipTimetable213.Category) {
        runCatching {
            val am = c.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            val at = nextReminderMs(cat, System.currentTimeMillis())
            if (at <= 0L) return
            val pi = alarmIntent(c, cat)
            if (canUseExact(am)) {
                try {
                    if (Build.VERSION.SDK_INT >= 23) {
                        am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
                    } else {
                        am.setExact(AlarmManager.RTC_WAKEUP, at, pi)
                    }
                    return
                } catch (_: SecurityException) {
                    // Fall through to inexact.
                }
            }
            if (Build.VERSION.SDK_INT >= 23) {
                am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, pi)
            } else {
                am.set(AlarmManager.RTC_WAKEUP, at, pi)
            }
        }
    }

    fun cancelCategory(c: Context, cat: WorshipTimetable213.Category) {
        runCatching {
            val am = c.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
            am.cancel(alarmIntent(c, cat))
        }
    }

    /** Re-arms every enabled category (boot, time change, app start, permission change). */
    fun rescheduleAll(c: Context) {
        for (cat in WorshipTimetable213.Category.entries) {
            if (isEnabled(c, cat)) scheduleCategory(c, cat) else cancelCategory(c, cat)
        }
    }

    fun notificationsAllowed(c: Context): Boolean {
        val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return true
        return if (Build.VERSION.SDK_INT >= 24) nm.areNotificationsEnabled() else true
    }

    fun postReminder(c: Context, cat: WorshipTimetable213.Category, test: Boolean) {
        runCatching {
            val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
            if (!notificationsAllowed(c)) return
            if (Build.VERSION.SDK_INT >= 26) {
                nm.createNotificationChannel(
                    NotificationChannel(NOTIF_CHANNEL, "예배 10분 전 알림", NotificationManager.IMPORTANCE_HIGH),
                )
            }
            val name = if (test) {
                cat.label
            } else {
                WorshipTimetable213.occurrencesAfter(System.currentTimeMillis()) { it.category == cat }
                    .firstOrNull()?.name ?: cat.label
            }
            val text = if (test) "예배 10분 전 알림 미리 보기예요" else name + " 10분 전이에요"
            val launch = Intent(c, MainActivity::class.java)
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP,
                )
                .putExtra("logoson_route", "live")
            val pi = PendingIntent.getActivity(
                c,
                NOTIF_BASE + 10 + cat.ordinal + if (test) 10 else 0,
                launch,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                Notification.Builder(c, NOTIF_CHANNEL)
            } else {
                @Suppress("DEPRECATION") Notification.Builder(c)
            }
            builder.setSmallIcon(R.drawable.ic_stat_logoson)
                .setContentTitle("예배 10분 전 알림")
                .setContentText(text)
                .setStyle(Notification.BigTextStyle().bigText(text))
                .setContentIntent(pi)
                .addAction(Notification.Action.Builder(null, "라이브 바로 열기", pi).build())
                .setAutoCancel(true)
                .setCategory(Notification.CATEGORY_REMINDER)
            nm.notify(NOTIF_BASE + 20 + cat.ordinal + if (test) 10 else 0, builder.build())
        }
    }

    fun handle(c: Context, call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "getSettings" -> {
                    rescheduleAll(c)
                    result.success(settingsMap(c))
                }
                "setEnabled" -> {
                    val cat = categoryOf(call.argument<String>("category"))
                    if (cat == null) {
                        result.success(settingsMap(c))
                        return
                    }
                    setEnabled(c, cat, call.argument<Boolean>("enabled") == true)
                    result.success(settingsMap(c))
                }
                "testNotification" -> {
                    val cat = categoryOf(call.argument<String>("category")) ?: WorshipTimetable213.Category.SUNDAY
                    val allowed = notificationsAllowed(c)
                    if (allowed) postReminder(c, cat, test = true)
                    result.success(allowed)
                }
                "notificationsAllowed" -> result.success(notificationsAllowed(c))
                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            result.success(null)
        }
    }

    private fun settingsMap(c: Context): Map<String, Any?> {
        val now = System.currentTimeMillis()
        val enabled = mutableMapOf<String, Boolean>()
        val next = mutableMapOf<String, Long>()
        val names = mutableMapOf<String, String>()
        for (cat in WorshipTimetable213.Category.entries) {
            enabled[cat.key] = isEnabled(c, cat)
            next[cat.key] = nextReminderMs(cat, now)
            names[cat.key] = nextServiceName(cat, now)
        }
        val am = c.getSystemService(Context.ALARM_SERVICE) as? AlarmManager
        return mapOf(
            "enabled" to enabled,
            "nextReminderMs" to next,
            "nextServiceName" to names,
            "notificationsAllowed" to notificationsAllowed(c),
            "exactAlarmsAllowed" to (am == null || canUseExact(am)),
        )
    }
}

/** Receives reminder alarms and re-arms reminders after reboot / time changes. */
class WorshipReminderReceiver213 : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.applicationContext
        runCatching {
            when (intent.action) {
                WorshipReminderScheduler213.ACTION_FIRE -> {
                    val key = intent.getStringExtra(WorshipReminderScheduler213.EXTRA_CATEGORY)
                    val cat = WorshipTimetable213.Category.entries.firstOrNull { it.key == key } ?: return
                    if (WorshipReminderScheduler213.isEnabled(app, cat)) {
                        WorshipReminderScheduler213.postReminder(app, cat, test = false)
                        WorshipReminderScheduler213.scheduleCategory(app, cat)
                    }
                }
                Intent.ACTION_BOOT_COMPLETED,
                Intent.ACTION_MY_PACKAGE_REPLACED,
                Intent.ACTION_TIME_CHANGED,
                Intent.ACTION_TIMEZONE_CHANGED,
                "android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED",
                -> {
                    WorshipReminderScheduler213.rescheduleAll(app)
                    WorshipScheduleWidgetProvider213.refreshAll(app)
                }
            }
        }
    }
}
