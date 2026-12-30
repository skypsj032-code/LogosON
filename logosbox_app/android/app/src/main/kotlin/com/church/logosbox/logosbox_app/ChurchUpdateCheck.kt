package com.church.logosbox.logosbox_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.os.Build
import org.json.JSONArray
import java.net.HttpURLConnection
import java.net.URL
import java.util.Calendar

/**
 * 5.26.202: `교우소식` · `교회 주보` new-post alerts.
 *
 * State is shared with Flutter (ChurchUpdateAlerts) through this preferences
 * file. The background check uses JobScheduler, so no extra dependency is
 * needed. The baseline / diff rule mirrors evaluateChurchUpdate() in Dart.
 */
object ChurchUpdateCheck {
    const val PREFS = "logoson_church_updates"
    const val JOB_ID = 526202
    // 5.26.205: check every 15 minutes (was 3 hours).
    private const val PERIOD_MS = 15L * 60L * 1000L
    private const val SEEN_LIMIT = 120
    private const val CHANNEL = "logoson_church_updates"
    private const val BULLETINS = "https://app.yonsei.or.kr/page/subp.html?cd=YN002&pno=1"
    private const val NEWS = "https://www.yonsei.or.kr/mc/page/subp.html?cd=YNO02&pno=1"

    data class Item(val id: String, val title: String)

    enum class Kind(
        val key: String,
        val notificationTitle: String,
        val screen: String,
        val notifyId: Int,
        val pendingCount: String,
        val pendingTitle: String,
        val pendingSeq: String,
    ) {
        NEWS("news", "새 교우소식이 올라왔어요", "news", 5262021, "pendingNewsCount", "pendingNewsTitle", "pendingNewsSeq"),
        BULLETIN("bulletin", "새 교회주보가 올라왔어요", "bulletins", 5262022, "pendingBulletinCount", "pendingBulletinTitle", "pendingBulletinSeq"),
    }

    /** 5.26.205: quiet hours are 22:00 <= now < 07:00 local time. */
    fun isQuietTime(now: Calendar = Calendar.getInstance()): Boolean {
        val hour = now.get(Calendar.HOUR_OF_DAY)
        return hour >= 22 || hour < 7
    }

    private fun quietNow(p: SharedPreferences) =
        isQuietTime()

    private fun clearPending(e: SharedPreferences.Editor, kind: Kind): SharedPreferences.Editor =
        e.putInt(kind.pendingCount, 0).putString(kind.pendingTitle, "").putString(kind.pendingSeq, "")

    /**
     * 5.26.205: posts [fresh] now, or holds it back during quiet hours.
     * Held-back posts are merged into one notification on the first delivery
     * outside quiet hours. The in-app N badge is set by applyResult regardless.
     */
    @Synchronized
    fun deliver(c: Context, kind: Kind, fresh: List<Item>) {
        val p = prefs(c)
        if (!enabled(p, kind)) {
            if (p.getInt(kind.pendingCount, 0) > 0) clearPending(p.edit(), kind).commit()
            return
        }
        val pendingCount = p.getInt(kind.pendingCount, 0)
        if (quietNow(p)) {
            if (fresh.isEmpty()) return
            val e = p.edit().putInt(kind.pendingCount, pendingCount + fresh.size)
            // Keep the newest held-back post (fresh is newest first).
            e.putString(kind.pendingTitle, fresh.first().title)
            e.putString(kind.pendingSeq, fresh.first().id)
            e.commit()
            return
        }
        if (fresh.isEmpty() && pendingCount == 0) return
        val count = pendingCount + fresh.size
        val newest = fresh.firstOrNull()
        val title = newest?.title ?: (p.getString(kind.pendingTitle, "") ?: "")
        val seq = newest?.id ?: (p.getString(kind.pendingSeq, "") ?: "")
        val body = if (count <= 1) title.trim() else "${title.trim()} 외 ${count - 1}건"
        // Keep held-back posts while the device blocks notifications.
        if (!notificationsEnabled(c)) return
        post(c, kind, body, if (count == 1) seq else "", title)
        if (pendingCount > 0) clearPending(p.edit(), kind).commit()
    }

    /** Sends alerts held back overnight once quiet hours are over. */
    fun flushPending(c: Context) {
        for (kind in Kind.values()) deliver(c, kind, emptyList())
    }

    private fun prefs(c: Context): SharedPreferences =
        c.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun readIds(p: SharedPreferences, key: String): List<String> {
        val raw = p.getString(key, "") ?: ""
        if (raw.isEmpty()) return emptyList()
        return runCatching {
            val arr = JSONArray(raw)
            (0 until arr.length()).map { arr.optString(it) }.filter { it.isNotEmpty() }
        }.getOrDefault(emptyList())
    }

    private fun writeIds(ids: List<String>): String = JSONArray(ids).toString()

    @Synchronized
    fun stateMap(c: Context): Map<String, Any> {
        val p = prefs(c)
        return mapOf(
            "newsEnabled" to true,
            "bulletinEnabled" to true,
            "onboardingDone" to p.getBoolean("onboardingDone", false),
            "newsSeen" to writeIds(readIds(p, "newsSeen")),
            "bulletinSeen" to writeIds(readIds(p, "bulletinSeen")),
            "newsUnread" to p.getBoolean("newsUnread", false),
            "bulletinUnread" to p.getBoolean("bulletinUnread", false),
            // 5.26.205: last successful check (epoch millis, 0 = never).
            "lastCheckedAtMs" to p.getLong("lastCheckedAtMs", 0L),
            // 5.26.205: quiet hours (22:00-07:00) and alerts held back overnight.
            "quietHoursEnabled" to true,
            "pendingNewsCount" to p.getInt("pendingNewsCount", 0),
            "pendingBulletinCount" to p.getInt("pendingBulletinCount", 0),
            "pendingNewsTitle" to (p.getString("pendingNewsTitle", "") ?: ""),
            "pendingBulletinTitle" to (p.getString("pendingBulletinTitle", "") ?: ""),
            "pendingNewsSeq" to (p.getString("pendingNewsSeq", "") ?: ""),
            "pendingBulletinSeq" to (p.getString("pendingBulletinSeq", "") ?: ""),
        )
    }

    @Synchronized
    fun saveState(c: Context, m: Map<*, *>) {
        val e = prefs(c).edit()
        for (k in listOf("newsEnabled", "bulletinEnabled", "onboardingDone", "newsUnread", "bulletinUnread", "quietHoursEnabled")) {
            (m[k] as? Boolean)?.let { e.putBoolean(k, it) }
        }
        for (k in listOf("newsSeen", "bulletinSeen")) {
            (m[k] as? String)?.let { e.putString(k, it) }
        }
        (m["lastCheckedAtMs"] as? Number)?.let { e.putLong("lastCheckedAtMs", it.toLong()) }
        for (k in listOf("pendingNewsCount", "pendingBulletinCount")) {
            (m[k] as? Number)?.let { e.putInt(k, it.toInt()) }
        }
        for (k in listOf("pendingNewsTitle", "pendingBulletinTitle", "pendingNewsSeq", "pendingBulletinSeq")) {
            (m[k] as? String)?.let { e.putString(k, it) }
        }
        e.commit()
    }

    private fun enabled(p: SharedPreferences, kind: Kind) =
        true

    /**
     * Schedules the periodic check while at least one alert is on, else cancels it.
     * 5.26.205: independent of onboarding completion, and a job left over from an
     * older period (3 hours) is replaced with the current [PERIOD_MS].
     */
    fun syncSchedule(c: Context) {
        val p = prefs(c)
        val scheduler = c.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler ?: return
        val wanted = true
        val existing = runCatching { scheduler.getPendingJob(JOB_ID) }.getOrNull()
        if (!wanted) {
            if (existing != null) scheduler.cancel(JOB_ID)
            return
        }
        if (existing != null && existing.intervalMillis == PERIOD_MS) return
        if (existing != null) scheduler.cancel(JOB_ID)
        runCatching {
            scheduler.schedule(
                JobInfo.Builder(JOB_ID, ComponentName(c.applicationContext, ChurchUpdateJobService::class.java))
                    .setPeriodic(PERIOD_MS)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_ANY)
                    .setPersisted(true)
                    .build()
            )
        }
    }

    private fun fetch(address: String): String? {
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(address).openConnection() as HttpURLConnection).apply {
                connectTimeout = 15000
                readTimeout = 20000
                instanceFollowRedirects = true
                setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android) LogosON")
            }
            if (conn.responseCode !in 200..299) return null
            conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
        } catch (_: Exception) {
            null
        } finally {
            conn?.disconnect()
        }
    }

    private fun clean(raw: String): String =
        raw.replace(Regex("<!--.*?-->", RegexOption.DOT_MATCHES_ALL), "")
            .replace(Regex("<[^>]*>"), " ")
            .replace("&nbsp;", " ").replace("&amp;", "&")
            .replace("&lt;", "<").replace("&gt;", ">").replace("&quot;", "\"").replace("&#39;", "'")
            .replace(Regex("\\s+"), " ").trim()

    private val bulletinLink = Regex(
        "<div\\b[^>]*\\bonclick\\s*=\\s*\"location\\.href='/page/subp\\.html\\?cd=YN002(?:&amp;|&)mo=_view(?:&amp;|&)seq=([0-9]+)[^']*'[^>]*>",
        setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL),
    )
    private val bulletinTitle = Regex(
        "<p\\b[^>]*\\bclass\\s*=\\s*['\"][^'\"]*\\btext-overflo\\b[^'\"]*['\"][^>]*>(.*?)</p>",
        setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL),
    )
    private val yearTag = Regex(
        "<h5\\b[^>]*>(.*?)</h5>",
        setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL),
    )
    private val newsLink = Regex(
        "href\\s*=\\s*['\"](/mc/page/subp\\.html\\?cd=YNO02(?:&amp;|&)mo=_view(?:&amp;|&)seq=([0-9]{1,12})(?:&amp;|&)pno=[0-9]{1,6})['\"][^>]*>(.*?)</a>",
        setOf(RegexOption.IGNORE_CASE, RegexOption.DOT_MATCHES_ALL),
    )

    fun parseBulletins(html: String): List<Item> {
        val out = mutableListOf<Item>()
        val matches = bulletinLink.findAll(html).toList()
        for ((i, m) in matches.withIndex()) {
            val id = m.groupValues[1]
            val start = m.range.last + 1
            val end = if (i + 1 < matches.size) matches[i + 1].range.first else minOf(start + 3500, html.length)
            val card = html.substring(start, maxOf(start, end))
            var title = bulletinTitle.find(card)?.groupValues?.get(1)?.let { clean(it) } ?: ""
            if (title.isNotEmpty()) {
                val year = yearTag.find(card)?.groupValues?.get(1)?.let { clean(it) } ?: ""
                if (year.isNotEmpty() && !title.startsWith(year)) title = "$year $title"
                if (out.none { it.id == id }) out.add(Item(id, title))
            }
        }
        return out
    }

    fun parseNews(html: String): List<Item> {
        val out = mutableListOf<Item>()
        for (m in newsLink.findAll(html)) {
            val id = m.groupValues[2]
            val title = clean(m.groupValues[3])
            if (title.isNotEmpty() && out.none { it.id == id }) out.add(Item(id, title))
        }
        return out
    }

    fun body(items: List<Item>): String {
        if (items.isEmpty()) return ""
        val title = items.first().title.trim()
        return if (items.size == 1) title else "$title 외 ${items.size - 1}건"
    }

    /** Runs one check for both kinds. Safe to call from any background thread. */
    fun runCheck(c: Context) {
        var reached = false
        for (kind in Kind.values()) {
            val html = fetch(if (kind == Kind.NEWS) NEWS else BULLETINS) ?: continue
            reached = true
            val latest = if (kind == Kind.NEWS) parseNews(html) else parseBulletins(html)
            if (latest.isEmpty()) continue
            val fresh = applyResult(c, kind, latest)
            deliver(c, kind, fresh)
        }
        flushPending(c)
        // 5.26.205: remember when the server was last reached successfully.
        if (reached) {
            prefs(c).edit().putLong("lastCheckedAtMs", System.currentTimeMillis()).commit()
        }
    }

    @Synchronized
    private fun applyResult(c: Context, kind: Kind, latest: List<Item>): List<Item> {
        val p = prefs(c)
        val seenKey = if (kind == Kind.NEWS) "newsSeen" else "bulletinSeen"
        val unreadKey = if (kind == Kind.NEWS) "newsUnread" else "bulletinUnread"
        val seen = readIds(p, seenKey)
        val currentIds = latest.map { it.id }.distinct()
        if (seen.isEmpty()) {
            p.edit().putString(seenKey, writeIds(currentIds.take(SEEN_LIMIT))).commit()
            return emptyList()
        }
        val seenSet = seen.toSet()
        val fresh = latest.filter { it.id !in seenSet }
        val merged = (currentIds + seen.filter { it !in currentIds }).take(SEEN_LIMIT)
        val e = p.edit().putString(seenKey, writeIds(merged))
        val notify = fresh.isNotEmpty() && enabled(p, kind)
        if (notify) e.putBoolean(unreadKey, true)
        e.commit()
        return if (notify) fresh else emptyList()
    }

    fun post(c: Context, kind: Kind, body: String, seq: String = "", title: String = "") {
        val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= 24 && !nm.areNotificationsEnabled()) return
        val channel = if (kind == Kind.NEWS) "logoson_church_news_222" else "logoson_church_bulletin_222"
        if (Build.VERSION.SDK_INT >= 26) {
            // 5.26.222: separate channels let the user control each alert in Android settings.
            // Carry over a disabled legacy combined channel.
            val old = nm.getNotificationChannel(CHANNEL)
            for ((id, name) in listOf("logoson_church_news_222" to "교우소식 알림", "logoson_church_bulletin_222" to "교회 주보 알림")) {
                if (nm.getNotificationChannel(id) == null) {
                    val importance = if (old?.importance == NotificationManager.IMPORTANCE_NONE)
                        NotificationManager.IMPORTANCE_NONE else NotificationManager.IMPORTANCE_DEFAULT
                    nm.createNotificationChannel(NotificationChannel(id, name, importance))
                }
            }
            if (old != null) nm.deleteNotificationChannel(CHANNEL)
        }
        val launch = Intent(c, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            .putExtra("open_screen", kind.screen)
            .putExtra("open_tab", "more")
        // 5.26.205: a single new post opens its article directly.
        if (seq.isNotEmpty()) {
            launch.putExtra("open_seq", seq).putExtra("open_title", title)
        } else {
            launch.removeExtra("open_seq")
            launch.removeExtra("open_title")
        }
        val pi = PendingIntent.getActivity(
            c, kind.notifyId, launch,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, channel) else {
            @Suppress("DEPRECATION") Notification.Builder(c)
        }
        builder.setSmallIcon(R.drawable.ic_stat_logoson)
            .setContentTitle(kind.notificationTitle)
            .setContentText(body)
            .setStyle(Notification.BigTextStyle().bigText(body))
            .setContentIntent(pi)
            .setAutoCancel(true)
        runCatching { nm.notify(kind.notifyId, builder.build()) }
    }

    fun notificationsEnabled(c: Context): Boolean {
        val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return true
        return if (Build.VERSION.SDK_INT >= 24) nm.areNotificationsEnabled() else true
    }
}

/** 5.26.202: periodic background check for new `교우소식` · `교회 주보` posts. */
class ChurchUpdateJobService : JobService() {
    @Volatile private var worker: Thread? = null

    override fun onStartJob(params: JobParameters?): Boolean {
        val app = applicationContext
        val t = Thread {
            runCatching { ChurchUpdateCheck.runCheck(app) }
            runCatching { jobFinished(params, false) }
        }
        worker = t
        t.start()
        return true
    }

    override fun onStopJob(params: JobParameters?): Boolean {
        worker?.interrupt()
        return true
    }
}
