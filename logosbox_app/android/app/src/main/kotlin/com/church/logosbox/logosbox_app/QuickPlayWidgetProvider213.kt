package com.church.logosbox.logosbox_app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.widget.RemoteViews
import org.json.JSONObject

/**
 * 5.26.213: home-screen widget "빠른 이어듣기/재생".
 *
 * Shows the most recent sermon / praise title and its progress.
 *  - tapping the body opens the app's continue-listening / player screen
 *  - the play/pause button toggles playback when the app process is alive,
 *    otherwise it opens the app and resumes the latest item.
 *
 * State comes from [QuickPlayState213], written by [MediaControlSession] whenever
 * playback state changes; when nothing is loaded it falls back to the newest
 * entry of flutter.logosbox.resume_map.
 */
class QuickPlayWidgetProvider213 : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) manager.updateAppWidget(id, build(context, manager, id))
    }

    override fun onAppWidgetOptionsChanged(
        context: Context,
        manager: AppWidgetManager,
        id: Int,
        newOptions: Bundle?,
    ) {
        manager.updateAppWidget(id, build(context, manager, id))
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action == ACTION_TOGGLE) {
            val handled = runCatching { WidgetPlayback213.toggle() }.getOrDefault(false)
            if (!handled) {
                runCatching { context.startActivity(launchIntent(context, ROUTE_TOGGLE)) }
            }
            // Optimistically flip the icon; the media session republishes the real state.
            if (handled) QuickPlayState213.flipPlaying(context)
            refreshAll(context)
            return
        }
        if (intent.action == ACTION_REFRESH) {
            refreshAll(context)
            return
        }
        super.onReceive(context, intent)
    }

    companion object {
        const val ACTION_TOGGLE = "com.church.logosbox.logosbox_app.WIDGET213_TOGGLE"
        const val ACTION_REFRESH = "com.church.logosbox.logosbox_app.WIDGET213_REFRESH"
        const val ROUTE_RESUME = "widget_resume"
        const val ROUTE_TOGGLE = "widget_toggle"

        fun launchIntent(context: Context, route: String): Intent =
            Intent(context, MainActivity::class.java)
                .addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP,
                )
                .putExtra("logoson_route", route)

        fun refreshAll(context: Context) {
            runCatching {
                val manager = AppWidgetManager.getInstance(context) ?: return
                val ids = manager.getAppWidgetIds(ComponentName(context, QuickPlayWidgetProvider213::class.java))
                for (id in ids) manager.updateAppWidget(id, build(context, manager, id))
            }
        }

        private fun build(context: Context, manager: AppWidgetManager, id: Int): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_quick_play_213)
            val snap = QuickPlayState213.snapshot(context)
            views.setTextViewText(R.id.widget213_quick_title, snap.title)
            views.setTextViewText(R.id.widget213_quick_status, snap.status)
            views.setProgressBar(R.id.widget213_quick_progress, 1000, snap.progressPermille, false)
            views.setTextViewText(
                R.id.widget213_quick_toggle,
                if (snap.playing) "일시정지" else "재생",
            )
            views.setContentDescription(
                R.id.widget213_quick_toggle,
                if (snap.playing) "일시정지" else "재생",
            )
            val open = PendingIntent.getActivity(
                context,
                21301,
                launchIntent(context, ROUTE_RESUME),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            views.setOnClickPendingIntent(R.id.widget213_quick_root, open)
            views.setOnClickPendingIntent(R.id.widget213_quick_text, open)
            val toggle = PendingIntent.getBroadcast(
                context,
                21302,
                Intent(context, QuickPlayWidgetProvider213::class.java).setAction(ACTION_TOGGLE),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            views.setOnClickPendingIntent(R.id.widget213_quick_toggle, toggle)
            return views
        }
    }
}

/** Playback snapshot shown on the quick-play widget. */
internal object QuickPlayState213 {
    private const val PREFS = "logoson_widget_213"
    private const val FLUTTER_PREFS = "FlutterSharedPreferences"

    data class Snapshot(
        val title: String,
        val status: String,
        val playing: Boolean,
        val progressPermille: Int,
    )

    private fun prefs(c: Context) = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    /** Called from the media session on every state change. */
    fun publish(c: Context, title: String, playing: Boolean, live: Boolean, pos: Long, dur: Long) {
        runCatching {
            val p = prefs(c)
            val changed = p.getString("title", null) != title ||
                p.getBoolean("playing", false) != playing ||
                p.getBoolean("active", false).not() ||
                p.getBoolean("live", false) != live ||
                kotlin.math.abs(p.getLong("positionMs", -1L) - pos) > 15_000L
            p.edit()
                .putBoolean("active", true)
                .putString("title", title)
                .putBoolean("playing", playing)
                .putBoolean("live", live)
                .putLong("positionMs", pos)
                .putLong("durationMs", dur)
                .apply()
            if (changed) QuickPlayWidgetProvider213.refreshAll(c)
        }
    }

    fun clear(c: Context) {
        runCatching {
            prefs(c).edit().putBoolean("active", false).putBoolean("playing", false).apply()
            QuickPlayWidgetProvider213.refreshAll(c)
        }
    }

    fun flipPlaying(c: Context) {
        runCatching {
            val p = prefs(c)
            if (p.getBoolean("active", false)) {
                p.edit().putBoolean("playing", !p.getBoolean("playing", false)).apply()
            }
        }
    }

    fun snapshot(c: Context): Snapshot {
        val p = prefs(c)
        if (p.getBoolean("active", false)) {
            val title = p.getString("title", "").orEmpty().ifBlank { "재생 중" }
            val playing = p.getBoolean("playing", false)
            val live = p.getBoolean("live", false)
            val pos = p.getLong("positionMs", 0L)
            val dur = p.getLong("durationMs", 0L)
            if (live) return Snapshot(title, if (playing) "라이브 재생 중" else "라이브 일시정지", playing, 0)
            val permille = if (dur > 0L) ((pos * 1000L) / dur).toInt().coerceIn(0, 1000) else 0
            val status = (if (playing) "재생 중" else "일시정지") +
                if (dur > 0L) " · " + clock(pos) + " / " + clock(dur) else ""
            return Snapshot(title, status, playing, permille)
        }
        val recent = latestResume(c)
        if (recent != null) {
            val (title, pos, dur) = recent
            val permille = if (dur > 0L) ((pos * 1000L) / dur).toInt().coerceIn(0, 1000) else 0
            val status = "이어듣기" + if (pos > 0L) " · " + clock(pos) + "부터" else ""
            return Snapshot(title, status, false, permille)
        }
        return Snapshot("최근 재생한 설교·찬양이 없어요", "눌러서 로고스온 열기", false, 0)
    }

    private fun latestResume(c: Context): Triple<String, Long, Long>? = runCatching {
        val raw = c.getSharedPreferences(FLUTTER_PREFS, Context.MODE_PRIVATE)
            .getString("flutter.logosbox.resume_map", null) ?: return null
        val obj = JSONObject(raw)
        var best: Triple<String, Long, Long>? = null
        var bestAt = -1L
        for (key in obj.keys()) {
            val r = obj.optJSONObject(key) ?: continue
            if (r.optString("url").isBlank()) continue
            val at = r.optLong("updatedAtMs", 0L)
            if (at > bestAt) {
                bestAt = at
                best = Triple(
                    r.optString("title").ifBlank { "최근 재생" },
                    r.optLong("positionMs", 0L),
                    r.optLong("durationMs", 0L),
                )
            }
        }
        best
    }.getOrNull()

    fun clock(ms: Long): String {
        val total = (ms / 1000L).coerceAtLeast(0L)
        val h = total / 3600
        val m = (total % 3600) / 60
        val s = total % 60
        return if (h > 0) String.format("%d:%02d:%02d", h, m, s) else String.format("%d:%02d", m, s)
    }
}

/** Lets the widget toggle playback through the active media session owner. */
internal object WidgetPlayback213 {
    @Volatile
    private var handler: (() -> Boolean)? = null

    fun register(h: () -> Boolean) {
        handler = h
    }

    fun unregister(h: (() -> Boolean)?) {
        if (h == null || handler === h) handler = null
    }

    /** True when a live playback session handled the toggle. */
    fun toggle(): Boolean = handler?.invoke() == true
}
