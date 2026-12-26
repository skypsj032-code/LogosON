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
        // 5.26.205: after an update or reboot, (re)schedule the 교우소식 · 교회주보
        // check with the current period even if the app is not opened.
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) {
            runCatching { ChurchUpdateCheck.syncSchedule(context) }
        }
        if (Build.VERSION.SDK_INT < 26) return
        migratePlayback(context)
        val now = System.currentTimeMillis()
        val action = intent.action ?: return
        val restoring = action in setOf(Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED,
            AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED, Intent.ACTION_MY_PACKAGE_REPLACED)
        for (id in ids(context)) {
            val p = prefs(context, id)
            val token = p.getString("token", null) ?: continue
            val at = p.getLong("at", 0L)
            val days = p.getInt("days", 0)
            val minute = p.getInt("minute", -1)
            if (restoring) {
                val next = LiveWeek.restore(now, at, days, minute, java.time.ZoneId.systemDefault())
                if (next > 0) install(context, p, next)
                else p.edit().remove("at").remove("token").putString("last", "late").apply()
                continue
            }
            if (action != token) continue
            val audio = p.getString("kind", "") == "play"
            val decision = CapturePlan.decision(at, intent.getLongExtra("at", 0L), now,
                !audio && LiveCaptureService.busyFor(p.getString("kind", "")))
            if (decision == "ignore") return
            if (days == 0) p.edit().remove("at").remove("token").apply()
            else install(context, p, LiveWeek.next(now, days, minute, java.time.ZoneId.systemDefault()))
            p.edit().putString("last", decision).putString("lastToken", token).apply()
            if (decision != "start") return
            if (!audio && !com.church.recordmod.AppSettings.enabled(context, com.church.recordmod.AppSettings.SCHEDULE_ENABLED)) {
                p.edit().putString("last", "disabled").apply()
                return
            }
            val status = try {
                if (audio) {
                    context.startForegroundService(Intent(context, ScheduledAudio::class.java)
                        .setAction("queued").putExtra("token", token)
                        .putExtra("title", p.getString("title", ""))
                        .putExtra("url", p.getString("url", "")))
                    "starting"
                } else {
                    val source = CaptureSource.parse(p.getString("source", null)) ?: return
                    val kind = p.getString("kind", "") ?: return
                    val minutes = p.getInt("minutes", 0)
                    if (CapturePlan.validScheduled(source.id, kind, minutes))
                        LiveCaptureService.command(context, source, "start", kind, minutes, token)
                    else "failed"
                }
            } catch (_: Exception) { "failed" }
            p.edit().putString("last", status).apply()
            // 5.26.209: tell the user when a scheduled recording did not start.
            if (!audio && status !in setOf("starting", "audio", "video", "queued")) {
                AudioEffects209.notifyScheduleFailure(context, status)
            }
            return
        }
    }

    companion object {
        private const val KEY = "live_alarm_v1"
        private fun prefs(c: Context, id: String) =
            c.getSharedPreferences(if (id == "legacy") KEY else "schedule_" + id, Context.MODE_PRIVATE)
        private fun index(c: Context) = c.getSharedPreferences("schedule_ids", Context.MODE_PRIVATE)
        private fun ids(c: Context) = index(c).all.keys + "legacy"

        private fun migratePlayback(c: Context) {
            if (Build.VERSION.SDK_INT < 26) return
            val legacy = c.getSharedPreferences("scheduled_audio", Context.MODE_PRIVATE)
            val at = legacy.getLong("at", 0L)
            if (at <= System.currentTimeMillis()) return
            val am = c.getSystemService(AlarmManager::class.java)
            if (Build.VERSION.SDK_INT >= 31 && !am.canScheduleExactAlarms()) return
            val id = "previous_playback"
            val token = UUID.randomUUID().toString()
            try {
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, request(c,token,at))
            } catch (_: RuntimeException) { return }
            prefs(c,id).edit().clear().putLong("at",at).putString("token",token)
                .putString("title",legacy.getString("title","")).putString("url",legacy.getString("url",""))
                .putString("kind","play").putInt("days",0).apply()
            index(c).edit().putBoolean(id,true).apply()
            legacy.edit().clear().apply()
            PendingIntent.getForegroundService(c,42,
                Intent(c,ScheduledAudio::class.java).setAction("play:" + at),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE)?.let { am.cancel(it) }
        }

        fun list(c: Context): List<Map<String, Any>> {
            migratePlayback(c)
            return ids(c).mapNotNull { id ->
            val p = prefs(c, id)
            if (!p.contains("at") && !p.contains("last")) return@mapNotNull null
            val row = mutableMapOf<String, Any>("id" to id)
            p.all.forEach { (key, v) ->
                if (key in setOf("title","url","source","kind","at","days","minute","minutes","last","restoreFailed")
                    && v != null) row[key] = v
            }
            if (p.contains("at") && Build.VERSION.SDK_INT >= 31 &&
                !c.getSystemService(AlarmManager::class.java).canScheduleExactAlarms()) row["restoreFailed"] = true
            row.toMap()
        }.sortedBy { (it["at"] as? Long) ?: Long.MAX_VALUE }

        }

        /** 5.26.187: schedules for JSON backup (includes both Flutter alarms and legacy recording jobs). */
        fun exportForBackup(c: Context): List<Map<String, Any>> {
            val modern = list(c).filter { it.containsKey("at") && it["legacy"] != true }.map { row ->
                row.filterKeys { it in setOf("id", "title", "url", "source", "kind", "at", "days", "minute", "minutes") }
            }
            val legacy = runCatching {
                com.church.recordmod.ScheduledRecordingManager.list(c).map { job ->
                    mapOf<String, Any>(
                        "legacy" to true,
                        "legacyId" to job.id,
                        "kind" to if (com.church.recordmod.RecordingService.MODE_AUDIO == job.mode) "audio" else "video",
                        "at" to job.atMillis,
                        "minutes" to job.durationMinutes,
                        "repeat" to job.repeat,
                        "waitForLive" to job.waitForLive,
                    )
                }
            }.getOrDefault(emptyList())
            return modern + legacy
        }

        /**
         * 5.26.183: replace all current schedules with the backup rows.
         * Past one-shot rows are skipped. Returns false only on an unexpected error
         * (then previous schedules are restored).
         */
        fun restoreFromBackup(c: Context, rows: List<Map<String, Any?>>): Boolean {
            if (Build.VERSION.SDK_INT < 26) return rows.isEmpty()
            val before = snapshot(c)
            return try {
                clearAll(c)
                val now = System.currentTimeMillis()
                val zone = java.time.ZoneId.systemDefault()
                val am = c.getSystemService(AlarmManager::class.java)
                val exact = Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()
                val modernRows = rows.filter { it["legacy"] != true }
                val legacyRows = rows.filter { it["legacy"] == true }
                for (row in modernRows) {
                    val kind = row["kind"] as? String ?: continue
                    val days = (row["days"] as? Number)?.toInt() ?: 0
                    val minute = (row["minute"] as? Number)?.toInt() ?: -1
                    val minutes = (row["minutes"] as? Number)?.toInt() ?: 0
                    val source = row["source"] as? String ?: ""
                    val url = row["url"] as? String ?: ""
                    val title = row["title"] as? String ?: ""
                    val savedAt = (row["at"] as? Number)?.toLong() ?: 0L
                    val at = if (days == 0) (if (savedAt > now) savedAt else 0L) else LiveWeek.next(now, days, minute, zone)
                    if (at <= 0) continue
                    val valid = if (kind == "play") Uri.parse(url).let {
                        it.scheme in setOf("https", "http") && !it.host.isNullOrEmpty()
                    } else Build.VERSION.SDK_INT >= 29 && CapturePlan.validScheduled(source, kind, minutes)
                    if (!valid) continue
                    val rawId = (row["id"] as? String).orEmpty()
                    val id = if (rawId.isNotEmpty() && rawId != "legacy" && rawId.all { it.isLetterOrDigit() || it == '_' || it == '-' })
                        rawId else UUID.randomUUID().toString()
                    val p = prefs(c, id)
                    p.edit().clear().putString("title", title).putString("url", url).putLong("at", at)
                        .putInt("days", days).putInt("minute", minute).putString("source", source)
                        .putString("kind", kind).putInt("minutes", minutes).apply()
                    index(c).edit().putBoolean(id, true).apply()
                    if (exact) {
                        try {
                            val token = UUID.randomUUID().toString()
                            am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, request(c, token, at))
                            p.edit().putString("token", token)
                                .putInt("boot", Settings.Global.getInt(c.contentResolver, "boot_count", -1)).apply()
                        } catch (_: RuntimeException) {
                            p.edit().putBoolean("restoreFailed", true).apply()
                        }
                    } else {
                        p.edit().putBoolean("restoreFailed", true).apply()
                    }
                }
                restoreLegacySchedules(c, legacyRows, now)
                true
            } catch (_: Exception) {
                runCatching { clearAll(c); writeSnapshot(c, before) }
                false
            }
        }

        private fun restoreLegacySchedules(c: Context, rows: List<Map<String, Any?>>, now: Long) {
            if (rows.isEmpty()) return
            for (row in rows) {
                runCatching {
                    val kind = row["kind"] as? String ?: return@runCatching
                    val mode = if (kind == "audio") com.church.recordmod.RecordingService.MODE_AUDIO else "video"
                    val minutes = (row["minutes"] as? Number)?.toInt() ?: return@runCatching
                    if (minutes < 1) return@runCatching
                    val repeat = (row["repeat"] as? String)?.takeIf {
                        it == com.church.recordmod.ScheduledRecordingManager.ONCE ||
                            it == com.church.recordmod.ScheduledRecordingManager.DAILY ||
                            it == com.church.recordmod.ScheduledRecordingManager.WEEKLY
                    } ?: com.church.recordmod.ScheduledRecordingManager.ONCE
                    val waitForLive = (row["waitForLive"] as? Boolean) ?: true
                    val savedAt = (row["at"] as? Number)?.toLong() ?: return@runCatching
                    if (savedAt <= 0L) return@runCatching
                    val targetAt = if (savedAt > now + 5000L) savedAt
                    else if (repeat == com.church.recordmod.ScheduledRecordingManager.ONCE) return@runCatching
                    else com.church.recordmod.SchedulePolicy.nextOccurrence(savedAt, repeat, now)
                    if (targetAt <= now + 5000L) return@runCatching
                    val existing = com.church.recordmod.ScheduledRecordingManager.list(c)
                    val duplicate = existing.any { job ->
                        (job.mode == mode && job.repeat == repeat && job.durationMinutes == minutes &&
                            kotlin.math.abs(com.church.recordmod.ScheduledRecordingManager.nextStart(job, now) - targetAt) < 60_000L) ||
                            com.church.recordmod.SchedulePolicy.overlaps(
                                targetAt, minutes, repeat, job.atMillis, job.durationMinutes, job.repeat, now
                            )
                    }
                    if (!duplicate) {
                        com.church.recordmod.ScheduledRecordingManager.add(c, targetAt, minutes, repeat, mode, waitForLive)
                    }
                }
            }
        }

        private fun snapshot(c: Context): Map<String, Map<String, Any?>> =
            ids(c).associateWith { id -> prefs(c, id).all.toMap() }.filterValues { it.isNotEmpty() }

        private fun writeSnapshot(c: Context, snap: Map<String, Map<String, Any?>>) {
            for ((id, values) in snap) {
                val e = prefs(c, id).edit().clear()
                for ((k, v) in values) when (v) {
                    is String -> e.putString(k, v)
                    is Boolean -> e.putBoolean(k, v)
                    is Int -> e.putInt(k, v)
                    is Long -> e.putLong(k, v)
                    is Float -> e.putFloat(k, v)
                }
                e.apply()
                if (id != "legacy") index(c).edit().putBoolean(id, true).apply()
            }
        }

        private fun clearAll(c: Context) {
            val am = c.getSystemService(AlarmManager::class.java)
            for (id in ids(c)) {
                if (id == "legacy") continue
                val p = prefs(c, id)
                val token = p.getString("token", null)
                if (token != null) am.cancel(request(c, token, p.getLong("at", 0L)))
                p.edit().clear().apply()
                if (id != "legacy") index(c).edit().remove(id).apply()
            }
        }

        private fun request(c: Context, token: String, at: Long): PendingIntent =
            PendingIntent.getBroadcast(c, 9815, Intent(c, LiveAlarm::class.java)
                .setAction(token).putExtra("at", at), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

        private fun install(c: Context, p: SharedPreferences, next: Long) {
            val am = c.getSystemService(AlarmManager::class.java)
            val old = p.getString("token", null) ?: return
            val previous = p.getLong("at", 0L)
            try {
                require(next > 0)
                val token = UUID.randomUUID().toString()
                am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, request(c, token, next))
                p.edit().putString("token", token).putLong("at", next)
                    .putInt("boot", Settings.Global.getInt(c.contentResolver, "boot_count", -1))
                    .remove("restoreFailed").apply()
                am.cancel(request(c, old, previous))
            } catch (_: RuntimeException) {
                p.edit().putBoolean("restoreFailed", true).apply()
            }
        }

        @JvmStatic fun finish(c: Context, token: String, result: String) {
            for (id in ids(c)) {
                val p = prefs(c, id)
                if (p.getString("lastToken", null) == token)
                    p.edit().putString("last", result).remove("lastToken").apply()
            }
        }

        fun command(c: Activity, call: MethodCall): Map<String, Any> {
            val requested = call.argument<String>("id")
            if (requested != null && requested !in ids(c)) return mapOf("status" to "invalid")
            val id = requested ?: UUID.randomUUID().toString()
            val p = prefs(c, id)
            val am = c.getSystemService(AlarmManager::class.java)
            val old = p.getString("token", null)
            val at = p.getLong("at", 0L)
            val boot = Settings.Global.getInt(c.contentResolver, "boot_count", -1)
            val now = System.currentTimeMillis()
            val allowed = Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms()
            fun reply(status: String) = mapOf<String, Any>("status" to status)
            when (call.argument<String>("op")) {
                "cancel" -> {
                    p.edit().clear().apply()
                    index(c).edit().remove(id).apply()
                    if (old != null) am.cancel(request(c, old, at))
                    return reply("ok")
                }
                "set" -> {
                    val time = call.argument<Number>("at")?.toLong() ?: 0L
                    val minutes = call.argument<Int>("minutes") ?: 0
                    val source = call.argument<String>("source") ?: ""
                    val kind = call.argument<String>("kind") ?: ""
                    val days = call.argument<Int>("days") ?: 0
                    val minute = call.argument<Int>("minute") ?: -1
                    val validTime = if (days == 0) PlaybackWindow.future(time, now)
                        else time > now && time == LiveWeek.next(now, days, minute, java.time.ZoneId.systemDefault())
                    val url = call.argument<String>("url") ?: ""
                    val title = call.argument<String>("title") ?: ""
                    val valid = if (kind == "play") Uri.parse(url).let {
                        it.scheme in setOf("https","http") && !it.host.isNullOrEmpty()
                    } else Build.VERSION.SDK_INT >= 29 && CapturePlan.validScheduled(source, kind, minutes)
                    if (!valid || !validTime)
                        return reply("invalid")
                    if (list(c).any { row ->
                        val other = row["at"] as? Long ?: return@any false
                        row["id"] != id && CapturePlan.conflicts(row["kind"] as? String, other,
                            row["days"] as? Int ?: 0, if (row["kind"] == "play") 1 else row["minutes"] as? Int ?: 1,
                            kind, time, days, if (kind == "play") 1 else minutes, java.time.ZoneId.systemDefault())
                    }) return reply("conflict")
                    if (kind != "play") {
                        val legacyHit = runCatching { com.church.recordmod.PhoneFeatures.legacySchedules(c) }.getOrNull().orEmpty().any { row ->
                            val other = row["at"] as? Long ?: return@any false
                            val rep = when (row["repeat"]) { "daily" -> 127; "weekly" -> {
                                val dow = java.time.Instant.ofEpochMilli(other).atZone(java.time.ZoneId.systemDefault()).dayOfWeek.value
                                1 shl (dow - 1)
                            }; else -> 0 }
                            CapturePlan.conflicts(row["kind"] as? String, other, rep,
                                row["minutes"] as? Int ?: 1, kind, time, days, minutes, java.time.ZoneId.systemDefault())
                        }
                        if (legacyHit) return reply("conflict")
                    }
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
                    index(c).edit().putBoolean(id, true).apply()
                    p.edit().clear().putString("title", title).putString("url", url).putString("token", token).putLong("at", time).putInt("boot", boot)
                        .putInt("days", days).putInt("minute", minute).remove("restoreFailed")
                        .putString("source", source).putString("kind", kind).putInt("minutes", minutes).apply()
                    if (old != null) am.cancel(request(c, old, at))
                    return reply("ok")
                }
                else -> return reply("invalid")
            }
        }
    }
}
