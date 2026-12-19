package com.church.logosbox.logosbox_app

import android.app.*
import android.content.*
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import java.util.UUID

class LiveAlarm : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val p = context.getSharedPreferences(KEY, Context.MODE_PRIVATE)
        val token = p.getString("token", null) ?: return
        if (intent.action != token) return
        val at = p.getLong("at", 0L)
        val source = CaptureSource.parse(p.getString("source", null)) ?: return
        val kind = p.getString("kind", null) ?: return
        val minutes = p.getInt("minutes", 0)
        val action = CapturePlan.decision(at, intent.getLongExtra("at", 0L),
            System.currentTimeMillis(), LiveCaptureService.isBusy())
        if (action == "ignore") return
        p.edit().remove("at").remove("token").putString("last", action).apply()
        if (action != "start") return
        val status = if (CapturePlan.valid(source.id, kind, minutes))
            LiveCaptureService.command(context, source, "start", kind, minutes, token)
        else "failed"
        p.edit().putString("lastToken", token).putString("last", status).apply()
    }

    companion object {
        private const val KEY = "live_alarm_v1"
        private fun request(c: Context, token: String, at: Long): PendingIntent =
            PendingIntent.getBroadcast(c, 9815, Intent(c, LiveAlarm::class.java)
                .setAction(token).putExtra("at", at), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

        fun finish(c: Context, token: String, result: String) {
            val p = c.getSharedPreferences(KEY, Context.MODE_PRIVATE)
            if (p.getString("lastToken", null) == token)
                p.edit().putString("last", result).remove("lastToken").apply()
        }

        fun command(c: Activity, call: MethodCall): Map<String, Any> {
            val p = c.getSharedPreferences(KEY, Context.MODE_PRIVATE)
            val am = c.getSystemService(AlarmManager::class.java)
            val old = p.getString("token", null)
            val at = p.getLong("at", 0L)
            val boot = Settings.Global.getInt(c.contentResolver, "boot_count", -1)
            val now = System.currentTimeMillis()
            val allowed = Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()
            fun reply(status: String) = mapOf<String, Any>("status" to status)
            when (call.argument<String>("op")) {
                "get" -> {
                    val data = mutableMapOf<String, Any>("status" to "ok",
                        "last" to (p.getString("last", "") ?: ""))
                    if (old != null && at > now && allowed && boot == p.getInt("boot", -2)) {
                        data["at"] = at
                        data["source"] = p.getString("source", "") ?: ""
                        data["kind"] = p.getString("kind", "") ?: ""
                        data["minutes"] = p.getInt("minutes", 0)
                    } else if (old != null && (at + 300000 <= now || !allowed || boot != p.getInt("boot", -2))) {
                        data["last"] = "late"
                    }
                    return data
                }
                "cancel" -> {
                    if (old != null) am.cancel(request(c, old, at))
                    p.edit().remove("at").remove("token").apply()
                    return reply("ok")
                }
                "set" -> {
                    val time = call.argument<Number>("at")?.toLong() ?: 0L
                    val minutes = call.argument<Int>("minutes") ?: 0
                    val source = call.argument<String>("source") ?: ""
                    val kind = call.argument<String>("kind") ?: ""
                    if (!CapturePlan.valid(source, kind, minutes) || !PlaybackWindow.future(time, now))
                        return reply("invalid")
                    if (!allowed) {
                        c.startActivity(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                            Uri.parse("package:" + c.packageName)))
                        return reply("permission")
                    }
                    if (!c.getSystemService(NotificationManager::class.java).areNotificationsEnabled()) {
                        if (Build.VERSION.SDK_INT >= 33 && c.checkSelfPermission("android.permission.POST_NOTIFICATIONS") != 0)
                            c.requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), 804)
                        else c.startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(Settings.EXTRA_APP_PACKAGE, c.packageName))
                        return reply("notify")
                    }
                    val token = UUID.randomUUID().toString()
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, request(c, token, time))
                    p.edit().putString("token", token).putLong("at", time).putInt("boot", boot)
                        .putString("source", source).putString("kind", kind).putInt("minutes", minutes).apply()
                    if (old != null) am.cancel(request(c, old, at))
                    return reply("ok")
                }
                else -> return reply("invalid")
            }
        }
    }
}
