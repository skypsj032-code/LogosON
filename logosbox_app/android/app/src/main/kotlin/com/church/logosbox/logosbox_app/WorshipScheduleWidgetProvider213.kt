package com.church.logosbox.logosbox_app

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.SystemClock
import android.widget.RemoteViews
import java.util.Calendar

/**
 * 5.26.213: home-screen widget "오늘·다음 예배 안내".
 * Uses the official 연세중앙교회 worship timetable (same source as WorshipLabel):
 *   새벽예배 매일 05:10 · 주일 1부 07:50, 2부 09:50, 3부 12:40, 4부 15:40, 5부 19:20
 *   수요(삼일) 1부 14:30, 2부 19:10 · 금요철야 20:40
 * Shows today's next service (or the next day's first one), its time and a live
 * countdown (Chronometer). Tapping opens the 라이브 tab.
 */
class WorshipScheduleWidgetProvider213 : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, build(context))
        scheduleNextRefresh(context)
    }

    override fun onEnabled(context: Context) {
        scheduleNextRefresh(context)
    }

    override fun onDisabled(context: Context) {
        cancelRefresh(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        val a = intent.action
        if (a == ACTION_REFRESH || a == Intent.ACTION_TIME_CHANGED ||
            a == Intent.ACTION_TIMEZONE_CHANGED || a == Intent.ACTION_DATE_CHANGED ||
            a == Intent.ACTION_BOOT_COMPLETED
        ) {
            refreshAll(context)
            return
        }
        super.onReceive(context, intent)
    }

    companion object {
        const val ACTION_REFRESH = "com.church.logosbox.logosbox_app.WIDGET213_SCHEDULE_REFRESH"

        fun refreshAll(context: Context) {
            runCatching {
                val manager = AppWidgetManager.getInstance(context) ?: return
                val ids = manager.getAppWidgetIds(
                    ComponentName(context, WorshipScheduleWidgetProvider213::class.java),
                )
                if (ids.isEmpty()) return
                val views = build(context)
                for (id in ids) manager.updateAppWidget(id, views)
                scheduleNextRefresh(context)
            }
        }

        private fun build(context: Context): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_worship_schedule_213)
            val now = System.currentTimeMillis()
            val next = WorshipTimetable213.next(now)
            val today = Calendar.getInstance().apply { timeInMillis = now }
            val at = Calendar.getInstance().apply { timeInMillis = next.startMs }
            val sameDay = today.get(Calendar.YEAR) == at.get(Calendar.YEAR) &&
                today.get(Calendar.DAY_OF_YEAR) == at.get(Calendar.DAY_OF_YEAR)
            views.setTextViewText(R.id.widget213_sched_header, if (sameDay) "오늘 예배" else "다음 예배")
            views.setTextViewText(R.id.widget213_sched_name, next.name)
            val dayLabel = if (sameDay) "" else WorshipTimetable213.dayLabel(at) + " "
            views.setTextViewText(R.id.widget213_sched_time, dayLabel + WorshipTimetable213.timeLabel(at))
            val remaining = (next.startMs - now).coerceAtLeast(0L)
            views.setChronometer(
                R.id.widget213_sched_countdown,
                SystemClock.elapsedRealtime() + remaining,
                "%s 후 시작",
                true,
            )
            if (Build.VERSION.SDK_INT >= 24) {
                views.setChronometerCountDown(R.id.widget213_sched_countdown, true)
            }
            val open = PendingIntent.getActivity(
                context,
                21303,
                Intent(context, MainActivity::class.java)
                    .addFlags(
                        Intent.FLAG_ACTIVITY_NEW_TASK or
                            Intent.FLAG_ACTIVITY_SINGLE_TOP or
                            Intent.FLAG_ACTIVITY_CLEAR_TOP,
                    )
                    .putExtra("logoson_route", "live"),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            views.setOnClickPendingIntent(R.id.widget213_sched_root, open)
            return views
        }

        private fun refreshIntent(context: Context): PendingIntent =
            PendingIntent.getBroadcast(
                context,
                21304,
                Intent(context, WorshipScheduleWidgetProvider213::class.java).setAction(ACTION_REFRESH),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )

        /** Refresh right after the next service starts so "다음 예배" rolls forward. */
        private fun scheduleNextRefresh(context: Context) {
            runCatching {
                val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                val at = WorshipTimetable213.next(System.currentTimeMillis()).startMs + 60_000L
                // Inexact on purpose: no exact-alarm permission needed.
                am.set(AlarmManager.RTC, at, refreshIntent(context))
            }
        }

        private fun cancelRefresh(context: Context) {
            runCatching {
                val am = context.getSystemService(Context.ALARM_SERVICE) as? AlarmManager ?: return
                am.cancel(refreshIntent(context))
            }
        }
    }
}

/** Official weekly worship timetable shared by the widget and the reminder scheduler. */
internal object WorshipTimetable213 {
    enum class Category(val key: String, val label: String) {
        SUNDAY("sunday", "주일예배"),
        WEDNESDAY("wednesday", "수요예배"),
        FRIDAY("friday", "금요철야/기도회"),
        DAWN("dawn", "새벽예배"),
    }

    data class Slot(val category: Category, val name: String, val weekday: Int, val hour: Int, val minute: Int)
    data class Occurrence(val slot: Slot, val name: String, val startMs: Long)

    // Calendar.SUNDAY = 1 ... SATURDAY = 7; weekday 0 = every day.
    val slots: List<Slot> = listOf(
        Slot(Category.DAWN, "새벽예배", 0, 5, 10),
        Slot(Category.SUNDAY, "주일 1부 예배", Calendar.SUNDAY, 7, 50),
        Slot(Category.SUNDAY, "주일 2부 예배", Calendar.SUNDAY, 9, 50),
        Slot(Category.SUNDAY, "주일 3부 예배", Calendar.SUNDAY, 12, 40),
        Slot(Category.SUNDAY, "주일 4부 예배", Calendar.SUNDAY, 15, 40),
        Slot(Category.SUNDAY, "주일 5부 예배", Calendar.SUNDAY, 19, 20),
        Slot(Category.WEDNESDAY, "수요 1부 예배", Calendar.WEDNESDAY, 14, 30),
        Slot(Category.WEDNESDAY, "수요 2부 예배", Calendar.WEDNESDAY, 19, 10),
        Slot(Category.FRIDAY, "금요철야예배", Calendar.FRIDAY, 20, 40),
    )

    /** Next occurrence strictly after [afterMs] for each slot (within 8 days). */
    fun occurrencesAfter(afterMs: Long, filter: (Slot) -> Boolean = { true }): List<Occurrence> {
        val out = mutableListOf<Occurrence>()
        for (slot in slots) {
            if (!filter(slot)) continue
            for (d in 0..8) {
                val c = Calendar.getInstance().apply {
                    timeInMillis = afterMs
                    add(Calendar.DAY_OF_YEAR, d)
                    set(Calendar.HOUR_OF_DAY, slot.hour)
                    set(Calendar.MINUTE, slot.minute)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                }
                if (slot.weekday != 0 && c.get(Calendar.DAY_OF_WEEK) != slot.weekday) continue
                if (c.timeInMillis > afterMs) {
                    out.add(Occurrence(slot, slot.name, c.timeInMillis))
                    break
                }
            }
        }
        return out.sortedBy { it.startMs }
    }

    fun next(nowMs: Long): Occurrence = occurrencesAfter(nowMs).first()

    fun dayLabel(c: Calendar): String = when (c.get(Calendar.DAY_OF_WEEK)) {
        Calendar.SUNDAY -> "주일"
        Calendar.MONDAY -> "월"
        Calendar.TUESDAY -> "화"
        Calendar.WEDNESDAY -> "수"
        Calendar.THURSDAY -> "목"
        Calendar.FRIDAY -> "금"
        else -> "토"
    } + "요일"

    fun timeLabel(c: Calendar): String {
        val h = c.get(Calendar.HOUR_OF_DAY)
        val m = c.get(Calendar.MINUTE)
        val ampm = if (h < 12) "오전" else "오후"
        val h12 = when {
            h == 0 -> 12
            h > 12 -> h - 12
            else -> h
        }
        return String.format("%s %d:%02d", ampm, h12, m)
    }
}
