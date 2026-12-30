package com.church.logosbox.logosbox_app

import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.SharedPreferences
import android.os.Build
import com.church.recordmod.AppSettings
import com.church.recordmod.PhoneFeatures
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * 5.26.215: Periodic Wi-Fi background check for automatic sermon downloads.
 * Mirrors AutoDownloadService in Dart (audioOnly, maxKeep, autoClean).
 */
object AutoDownloadCheck215 {
    const val CHANNEL = "logoson/auto-download"
    const val PREFS = "logoson_auto_download_215"
    const val JOB_ID = 526215
    private const val PERIOD_MS = 6L * 60L * 60L * 1000L
    private const val FEED_URL = "https://app.yonsei.or.kr/pro/tv_list.php?mt=&pg=1&key=B139&list_qty=100"

    private fun prefs(c: Context): SharedPreferences =
        c.applicationContext.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun saveConfig(c: Context, enabled: Boolean, maxKeep: Int, audioOnly: Boolean, autoClean: Boolean) {
        prefs(c).edit()
            .putBoolean("enabled", enabled)
            .putInt("maxKeep", maxKeep.coerceIn(1, 999))
            .putBoolean("audioOnly", audioOnly)
            .putBoolean("autoClean", autoClean)
            .apply()
        syncSchedule(c)
    }

    fun syncSchedule(c: Context) {
        val p = prefs(c)
        val scheduler = c.getSystemService(Context.JOB_SCHEDULER_SERVICE) as? JobScheduler ?: return
        val wanted = p.getBoolean("enabled", false)
        val existing = runCatching { scheduler.getPendingJob(JOB_ID) }.getOrNull()
        if (!wanted) {
            if (existing != null) scheduler.cancel(JOB_ID)
            return
        }
        if (existing != null && existing.intervalMillis == PERIOD_MS) return
        if (existing != null) scheduler.cancel(JOB_ID)
        runCatching {
            scheduler.schedule(
                JobInfo.Builder(JOB_ID, ComponentName(c.applicationContext, AutoDownloadJobService215::class.java))
                    .setPeriodic(PERIOD_MS)
                    .setRequiredNetworkType(JobInfo.NETWORK_TYPE_UNMETERED)
                    .setPersisted(true)
                    .build()
            )
        }
    }

    private fun readTracked(p: SharedPreferences): MutableList<String> {
        val raw = p.getString("tracked", "[]") ?: "[]"
        return runCatching {
            val arr = JSONArray(raw)
            MutableList(arr.length()) { arr.optString(it) }.filter { it.isNotBlank() }.toMutableList()
        }.getOrDefault(mutableListOf())
    }

    private fun writeTracked(p: SharedPreferences, items: List<String>) {
        p.edit().putString("tracked", JSONArray(items).toString()).apply()
    }

    private val EXCLUDED_SERMON_FILE = Regex(
        "(?:^|/)se[0-9]{8}(?:_[0-9]+)?-(?:sun5|sign|chn)\\.mp4(?=$|[/?#])",
        RegexOption.IGNORE_CASE,
    )

    private fun isSermonTitle(title: String): Boolean {
        val t = title.trim()
        if (t.isEmpty()) return false
        val excluded = listOf("뉴스", "광고", "특송", "찬양대", "예물찬양", "주보")
        if (excluded.any { t.contains(it) }) return false
        val included = listOf("예배", "설교", "성회", "집회", "통독", "부흥")
        return included.any { t.contains(it) }
    }

    private fun fetchLatest(): List<Map<String, String>> {
        var conn: HttpURLConnection? = null
        return try {
            conn = (URL(FEED_URL).openConnection() as HttpURLConnection).apply {
                connectTimeout = 15000
                readTimeout = 20000
                instanceFollowRedirects = true
                setRequestProperty("User-Agent", "Mozilla/5.0 (Linux; Android) LogosON")
            }
            if (conn.responseCode !in 200..299) return emptyList()
            val body = conn.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
            val arr = JSONArray(body)
            val out = mutableListOf<Map<String, String>>()
            fun collect(obj: JSONObject) {
                val url = obj.optString("url").trim()
                val title = obj.optString("title").trim()
                if (url.startsWith("http") && title.isNotEmpty() && isSermonTitle(title) &&
                    !EXCLUDED_SERMON_FILE.containsMatchIn(url)) {
                    out.add(
                        mapOf(
                            "url" to url.replaceFirst(Regex("^http://"), "https://"),
                            "title" to title,
                            "date" to obj.optString("date"),
                            "seq" to obj.optString("seq"),
                            "alternate" to obj.optString("detail_url"),
                            "thumbnail" to obj.optString("thumbnail"),
                        ),
                    )
                }
            }
            for (i in 0 until arr.length()) {
                val node = arr.optJSONObject(i) ?: continue
                val items = node.optJSONArray("items")
                if (items != null) {
                    for (j in 0 until items.length()) {
                        val grp = items.optJSONObject(j) ?: continue
                        val vids = grp.optJSONArray("videos")
                        if (vids != null) {
                            for (k in 0 until vids.length()) vids.optJSONObject(k)?.let(::collect)
                        } else {
                            collect(grp)
                        }
                    }
                } else {
                    val vids = node.optJSONArray("videos")
                    if (vids != null) {
                        for (k in 0 until vids.length()) vids.optJSONObject(k)?.let(::collect)
                    } else {
                        collect(node)
                    }
                }
            }
            out
        } catch (_: Exception) {
            emptyList()
        } finally {
            conn?.disconnect()
        }
    }

    fun runCheck(c: Context) {
        if (Build.VERSION.SDK_INT < 29) return
        val p = prefs(c)
        if (!p.getBoolean("enabled", false)) return
        if (!AppSettings.downloadWifiAllowed(c)) return
        val maxKeep = p.getInt("maxKeep", 5).coerceIn(1, 999)
        val audioOnly = p.getBoolean("audioOnly", false)
        val autoClean = p.getBoolean("autoClean", true)

        val savedRows = runCatching { SavedMedia.list(c) }.getOrDefault(emptyList())
        val savedNames = mutableSetOf<String>()
        val nameToUri = mutableMapOf<String, String>()
        for (row in savedRows) {
            val name = row["name"]?.toString()?.lowercase().orEmpty()
            val uri = row["uri"]?.toString().orEmpty()
            val imported = row["origin"]?.toString() == "imported"
            val legacy = row["legacy"] == true || (row["external"] == true && !imported)
            if (name.isNotEmpty()) {
                savedNames.add(name)
                if (uri.isNotEmpty() && !legacy) nameToUri[name] = uri
            }
        }
        val queued = runCatching {
            PhoneFeatures.downloadQueue(c).mapNotNull { it["title"]?.toString()?.trim()?.lowercase() }.toSet()
        }.getOrDefault(emptySet())

        val tracked = readTracked(p).filter { t -> savedNames.any { it.contains(t) } }.toMutableList()
        val latest = fetchLatest()
        if (latest.isEmpty()) {
            writeTracked(p, tracked)
            return
        }

        val candidates = latest.filter { item ->
            val key = item["title"].orEmpty().trim().lowercase()
            key.isNotEmpty() && savedNames.none { it.contains(key) } && key !in queued
        }
        if (autoClean && candidates.isNotEmpty() && tracked.isNotEmpty()) {
            val overflow = (tracked.size + minOf(candidates.size, maxKeep)) - maxKeep
            if (overflow > 0) {
                var removed = 0
                val iter = tracked.iterator()
                while (iter.hasNext() && removed < overflow) {
                    val key = iter.next()
                    val match = nameToUri.entries.firstOrNull { it.key.contains(key) } ?: continue
                    if (runCatching { SavedMedia.delete(c, match.value) }.getOrDefault(false)) {
                        nameToUri.remove(match.key)
                        savedNames.remove(match.key)
                        iter.remove()
                        removed++
                    }
                }
            }
        }

        val room = maxKeep - tracked.size
        if (room <= 0) {
            writeTracked(p, tracked)
            return
        }
        for (item in candidates.take(room)) {
            val args = mapOf(
                "url" to item["url"].orEmpty(),
                "title" to item["title"].orEmpty(),
                "date" to item["date"].orEmpty(),
                "seq" to item["seq"].orEmpty(),
                "alternate" to item["alternate"].orEmpty(),
                "thumbnail" to item["thumbnail"].orEmpty(),
                "audio" to audioOnly,
            )
            if (runCatching { PhoneFeatures.download(c, args) }.isSuccess) {
                tracked.add(item["title"].orEmpty().trim().lowercase())
            }
        }
        writeTracked(p, tracked)
    }
}

class AutoDownloadJobService215 : JobService() {
    @Volatile private var worker: Thread? = null

    override fun onStartJob(params: JobParameters?): Boolean {
        val app = applicationContext
        val t = Thread {
            runCatching { AutoDownloadCheck215.runCheck(app) }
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
