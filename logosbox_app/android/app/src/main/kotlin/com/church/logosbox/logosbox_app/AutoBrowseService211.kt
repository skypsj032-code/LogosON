package com.church.logosbox.logosbox_app

import android.content.Context
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.media.MediaBrowserService
import android.media.MediaDescription
import android.media.MediaMetadata
import android.media.browse.MediaBrowser
import android.media.session.MediaSession
import android.media.session.PlaybackState
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * 5.26.211: Android Auto media browsing.
 *
 * Browse tree (read from the app's own local data, no network):
 *   root -> 최근 재생 | 내 재생목록 | 저장한 파일
 *   최근 재생   -> flutter.logosbox.resume_map (FlutterSharedPreferences)
 *   내 재생목록 -> flutter.logosbox.user_playlists -> items
 *   저장한 파일 -> SavedMedia.list (보관함 recordings / downloads)
 *
 * playFromMediaId is forwarded to the Dart PlaybackController through
 * [AutoBridge211]. When the Flutter engine is not running the request is kept
 * and MainActivity is opened so Dart can pick it up on start.
 */
class AutoBrowseService211 : MediaBrowserService() {
    private lateinit var session: MediaSession
    private val main = Handler(Looper.getMainLooper())

    override fun onCreate() {
        super.onCreate()
        session = MediaSession(this, "LogosOnAuto")
        session.setCallback(object : MediaSession.Callback() {
            override fun onPlayFromMediaId(mediaId: String?, extras: Bundle?) {
                val payload = mediaId?.let { AutoCatalog211.resolve(this@AutoBrowseService211, it) } ?: return
                session.isActive = true
                AutoBridge211.requestPlay(applicationContext, payload)
            }

            override fun onPlay() = AutoBridge211.command("play")
            override fun onPause() = AutoBridge211.command("pause")
            override fun onStop() = AutoBridge211.command("stop")
            override fun onSkipToNext() = AutoBridge211.command("next")
            override fun onSkipToPrevious() = AutoBridge211.command("previous")
            override fun onSeekTo(pos: Long) = AutoBridge211.command("seek", pos.coerceAtLeast(0L))
        }, main)
        sessionToken = session.sessionToken
        AutoBridge211.attachSession(session)
    }

    override fun onDestroy() {
        AutoBridge211.detachSession(session)
        runCatching {
            session.isActive = false
            session.release()
        }
        super.onDestroy()
    }

    override fun onGetRoot(clientPackageName: String, clientUid: Int, rootHints: Bundle?): BrowserRoot =
        BrowserRoot(AutoCatalog211.ROOT, null)

    override fun onLoadChildren(parentId: String, result: Result<MutableList<MediaBrowser.MediaItem>>) {
        val items = try {
            AutoCatalog211.children(this, parentId)
        } catch (_: Exception) {
            mutableListOf()
        }
        result.sendResult(items)
    }
}

internal object AutoBridge211 {
    const val CHANNEL = "logoson/auto211"
    private val main = Handler(Looper.getMainLooper())
    private var channel: MethodChannel? = null
    private var dartReady = false
    private var pendingPlay: Map<String, Any?>? = null
    private var session: MediaSession? = null

    fun attach(ch: MethodChannel) {
        channel = ch
        dartReady = false
        ch.setMethodCallHandler { call, result ->
            when (call.method) {
                "ready" -> {
                    dartReady = true
                    val p = pendingPlay
                    pendingPlay = null
                    result.success(p)
                }
                "notReady" -> {
                    dartReady = false
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun detach(ch: MethodChannel?) {
        if (ch == null || channel === ch) {
            channel?.setMethodCallHandler(null)
            channel = null
            dartReady = false
        }
    }

    fun attachSession(s: MediaSession) {
        session = s
    }

    fun detachSession(s: MediaSession) {
        if (session === s) session = null
    }

    fun requestPlay(context: Context, payload: Map<String, Any?>) {
        main.post {
            val ch = channel
            if (ch != null && dartReady) {
                ch.invokeMethod("play", payload)
            } else {
                pendingPlay = payload
                runCatching {
                    val launch = context.packageManager.getLaunchIntentForPackage(context.packageName)
                    if (launch != null) {
                        launch.addFlags(
                            android.content.Intent.FLAG_ACTIVITY_NEW_TASK or
                                android.content.Intent.FLAG_ACTIVITY_SINGLE_TOP,
                        )
                        context.startActivity(launch)
                    }
                }
            }
        }
    }

    fun command(name: String, positionMs: Long? = null) {
        main.post {
            val ch = channel ?: return@post
            if (!dartReady) return@post
            val args = mutableMapOf<String, Any>("command" to name)
            if (positionMs != null) args["positionMs"] = positionMs
            ch.invokeMethod("command", args)
        }
    }

    /** Mirrors the Flutter playback state onto the Android Auto session. */
    fun publish(title: String, playing: Boolean, live: Boolean, pos: Long, dur: Long, speed: Float) {
        val s = session ?: return
        main.post {
            runCatching {
                val meta = MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE, title)
                if (!live && dur > 0L) meta.putLong(MediaMetadata.METADATA_KEY_DURATION, dur)
                s.setMetadata(meta.build())
                var actions = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
                    PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_STOP or
                    PlaybackState.ACTION_PLAY_FROM_MEDIA_ID or
                    PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_SKIP_TO_PREVIOUS
                if (!live && dur > 0L) actions = actions or PlaybackState.ACTION_SEEK_TO
                s.setPlaybackState(
                    PlaybackState.Builder()
                        .setActions(actions)
                        .setState(
                            if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                            if (live) PlaybackState.PLAYBACK_POSITION_UNKNOWN else pos.coerceAtLeast(0L),
                            if (playing) speed else 0f,
                        )
                        .build(),
                )
                s.isActive = true
            }
        }
    }

    fun publishStopped() {
        val s = session ?: return
        main.post {
            runCatching {
                s.setPlaybackState(
                    PlaybackState.Builder()
                        .setActions(PlaybackState.ACTION_PLAY_FROM_MEDIA_ID)
                        .setState(PlaybackState.STATE_STOPPED, 0L, 0f)
                        .build(),
                )
            }
        }
    }
}

internal object AutoCatalog211 {
    const val ROOT = "logoson_root"
    const val RECENT = "cat_recent"
    const val PLAYLISTS = "cat_playlists"
    const val SAVED = "cat_saved"
    private const val PREFS = "FlutterSharedPreferences"

    data class Entry(
        val id: String,
        val title: String,
        val subtitle: String,
        val url: String,
        val date: String = "",
        val seq: String = "",
        val detailUrl: String = "",
        val thumbnail: String = "",
        val category: String = "",
        val source: String = "logos",
        val positionMs: Long = 0L,
        val saved: Boolean = false,
    )

    private fun prefs(context: Context) = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun recent(context: Context): List<Entry> {
        val raw = prefs(context).getString("flutter.logosbox.resume_map", null) ?: return emptyList()
        return runCatching {
            val obj = JSONObject(raw)
            val rows = mutableListOf<Pair<Long, Entry>>()
            for (key in obj.keys()) {
                val r = obj.optJSONObject(key) ?: continue
                val url = r.optString("url")
                val title = r.optString("title").ifBlank { "최근 재생" }
                if (url.isBlank()) continue
                val updated = r.optLong("updatedAtMs", 0L)
                rows.add(
                    updated to Entry(
                        id = "recent:" + Uri.encode(key),
                        title = title,
                        subtitle = r.optString("date"),
                        url = url,
                        date = r.optString("date"),
                        thumbnail = r.optString("thumbnail"),
                        positionMs = r.optLong("positionMs", 0L),
                    ),
                )
            }
            rows.sortedByDescending { it.first }.map { it.second }
        }.getOrDefault(emptyList())
    }

    private fun videoEntry(id: String, v: JSONObject, subtitle: String): Entry? {
        val url = v.optString("url")
        val title = v.optString("title")
        if (url.isBlank() || title.isBlank()) return null
        return Entry(
            id = id,
            title = title,
            subtitle = subtitle.ifBlank { v.optString("date") },
            url = url,
            date = v.optString("date"),
            seq = v.optString("seq"),
            detailUrl = v.optString("detailUrl"),
            thumbnail = v.optString("thumbnail"),
            category = v.optString("category"),
            source = v.optString("source").ifBlank { "logos" },
        )
    }

    /** Playlists with their playable entries, in stored order. */
    fun playlists(context: Context): List<Pair<String, List<Entry>>> {
        val raw = prefs(context).getString("flutter.logosbox.user_playlists", null) ?: return emptyList()
        return runCatching {
            val arr = JSONArray(raw)
            val out = mutableListOf<Pair<String, List<Entry>>>()
            for (i in 0 until arr.length()) {
                val p = arr.optJSONObject(i) ?: continue
                val name = p.optString("name").ifBlank { "재생목록" }
                val vids = p.optJSONArray("videos") ?: JSONArray()
                val items = mutableListOf<Entry>()
                for (j in 0 until vids.length()) {
                    val v = vids.optJSONObject(j) ?: continue
                    videoEntry("pitem:$i:$j", v, name)?.let { items.add(it) }
                }
                out.add(name to items)
            }
            out
        }.getOrDefault(emptyList())
    }

    fun saved(context: Context): List<Entry> = runCatching {
        SavedMedia.list(context).mapIndexedNotNull { index, row ->
            val uri = row["uri"]?.toString().orEmpty()
            if (uri.isBlank()) return@mapIndexedNotNull null
            val kind = row["kind"]?.toString().orEmpty()
            Entry(
                id = "saved:$index",
                title = row["name"]?.toString()?.ifBlank { "저장 파일" } ?: "저장 파일",
                subtitle = if (kind == "video") "저장한 영상" else "저장한 음성",
                url = uri,
                saved = true,
            )
        }
    }.getOrDefault(emptyList())

    private fun browsable(id: String, title: String, subtitle: String) = MediaBrowser.MediaItem(
        MediaDescription.Builder().setMediaId(id).setTitle(title).setSubtitle(subtitle).build(),
        MediaBrowser.MediaItem.FLAG_BROWSABLE,
    )

    private fun playable(e: Entry) = MediaBrowser.MediaItem(
        MediaDescription.Builder().setMediaId(e.id).setTitle(e.title).setSubtitle(e.subtitle).build(),
        MediaBrowser.MediaItem.FLAG_PLAYABLE,
    )

    fun children(context: Context, parentId: String): MutableList<MediaBrowser.MediaItem> {
        val out = mutableListOf<MediaBrowser.MediaItem>()
        when {
            parentId == ROOT -> {
                out.add(browsable(RECENT, "최근 재생", "${recent(context).size}편"))
                out.add(browsable(PLAYLISTS, "내 재생목록", "${playlists(context).size}개"))
                out.add(browsable(SAVED, "저장한 파일", "${saved(context).size}개"))
            }
            parentId == RECENT -> recent(context).forEach { out.add(playable(it)) }
            parentId == PLAYLISTS -> playlists(context).forEachIndexed { i, (name, items) ->
                out.add(browsable("plist:$i", name, "${items.size}편"))
            }
            parentId.startsWith("plist:") -> {
                val i = parentId.removePrefix("plist:").toIntOrNull() ?: return out
                playlists(context).getOrNull(i)?.second?.forEach { out.add(playable(it)) }
            }
            parentId == SAVED -> saved(context).forEach { out.add(playable(it)) }
        }
        return out
    }

    private fun Entry.toMap(queue: List<Entry>): Map<String, Any?> = mapOf(
        "mediaId" to id,
        "title" to title,
        "url" to url,
        "date" to date,
        "seq" to seq,
        "detailUrl" to detailUrl,
        "thumbnail" to thumbnail,
        "category" to category,
        "source" to source,
        "positionMs" to positionMs,
        "saved" to saved,
        "queue" to queue.map {
            mapOf(
                "title" to it.title, "url" to it.url, "date" to it.date, "seq" to it.seq,
                "detailUrl" to it.detailUrl, "thumbnail" to it.thumbnail,
                "category" to it.category, "source" to it.source,
            )
        },
    )

    fun resolve(context: Context, mediaId: String): Map<String, Any?>? {
        return when {
            mediaId.startsWith("recent:") -> {
                val list = recent(context)
                list.firstOrNull { it.id == mediaId }?.toMap(list)
            }
            mediaId.startsWith("pitem:") -> {
                val parts = mediaId.split(":")
                val pi = parts.getOrNull(1)?.toIntOrNull() ?: return null
                val items = playlists(context).getOrNull(pi)?.second ?: return null
                items.firstOrNull { it.id == mediaId }?.toMap(items)
            }
            mediaId.startsWith("saved:") -> {
                val list = saved(context)
                list.firstOrNull { it.id == mediaId }?.toMap(emptyList())
            }
            else -> null
        }
    }
}
