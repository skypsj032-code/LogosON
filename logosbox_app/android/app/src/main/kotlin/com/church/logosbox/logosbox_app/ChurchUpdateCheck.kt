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
    private const val PERIOD_MS = 3L * 60L * 60L * 1000L
    private const val SEEN_LIMIT = 120
    private const val CHANNEL = "logoson_church_updates"
    private const val BULLETINS = "https://app.yonsei.or.kr/page/subp.html?cd=YN002&pno=1"
    private const val NEWS = "https://www.yonsei.or.kr/mc/page/subp.html?cd=YNO02&pno=1"

    data class Item(val id: String, val title: String)

    enum class Kind(val key: String, val notificationTitle: String, val screen: String, val notifyId: Int) {
        NEWS("news", "새 교우소식이 올라왔어요", "news", 5262021),
        BULLETIN("bulletin", "새 교회주보가 올라왔어요", "bulletins", 5262022),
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
            "newsEnabled" to p.getBoolean("newsEnabled", true),
            "bulletinEnabled" to p.getBoolean("bulletinEnabled", true),
            "onboardingDone" to p.getBoolean("onboardingDone", false),
            "newsSeen" to writeIds(readIds(p, "newsSeen")),
            "bulletinSeen" to writeIds(readIds(p, "bulletinSeen")),
            "newsUnread" to p.getBoolean("newsUnread", false),
            "bulletinUnread" to p.getBoolean("bulletinUnread", false),
        )
    }

    @Synchronized
    fun saveState(c: Context, m: Map<*, *>) {
        val e = prefs(c).edit()
        for (k in listOf("newsEnabled", "bulletinEnabled", "onboardingDone", "newsUnread", "bulletinUnread")) {
            (m[k] as? Boolean)?.let { e.putBoolean(k, it) }
        }
        for (k in listOf("newsSeen", "bulletinSeen")) {
            (m[k] as? String)?.let { e.putString(k, it) }
        }
        e.commit()
    }

    private fun enabled(p: SharedPreferences, kind: Kind) =
        p.getBoolean(if (kind == Kind.NEWS) "newsEnabled" else "bulletinEnabled", true)

    /** Schedules the periodic check while at least one alert is on, else cancels it. */
    fun syncSchedule(c: Context) {
        val p = prefs(c)
        val scheduler = c.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler ?: return
        val wanted = p.getBoolean("onboardingDone", false) &&
            (p.getBoolean("newsEnabled", true) || p.getBoolean("bulletinEnabled", true))
        val existing = runCatching { scheduler.getPendingJob(JOB_ID) }.getOrNull()
        if (!wanted) {
            if (existing != null) scheduler.cancel(JOB_ID)
            return
        }
        if (existing != null) return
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
        for (kind in Kind.values()) {
            val html = fetch(if (kind == Kind.NEWS) NEWS else BULLETINS) ?: continue
            val latest = if (kind == Kind.NEWS) parseNews(html) else parseBulletins(html)
            if (latest.isEmpty()) continue
            val fresh = applyResult(c, kind, latest)
            if (fresh.isNotEmpty()) post(c, kind, body(fresh))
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

    fun post(c: Context, kind: Kind, body: String) {
        val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        if (Build.VERSION.SDK_INT >= 24 && !nm.areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel(CHANNEL, "교우소식 · 교회 주보 알림", NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        val launch = Intent(c, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            .putExtra("open_screen", kind.screen)
            .putExtra("open_tab", "more")
        val pi = PendingIntent.getActivity(
            c, kind.notifyId, launch,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(c, CHANNEL) else {
            @Suppress("DEPRECATION") Notification.Builder(c)
        }
        builder.setSmallIcon(android.R.drawable.stat_notify_more)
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
