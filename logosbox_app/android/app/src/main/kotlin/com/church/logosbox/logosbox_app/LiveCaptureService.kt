package com.church.logosbox.logosbox_app

import com.church.recordmod.RecordingService
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.os.PowerManager
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.net.URI
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.UUID
import javax.net.ssl.HttpsURLConnection
import kotlin.concurrent.thread
import org.json.JSONObject

internal enum class CaptureSource(val id: String, val title: String) {
    CHURCH("church", "연세중앙교회"), CTS("cts", "CTS 기독교TV");
    companion object { fun parse(id: String?) = entries.firstOrNull { it.id == id } }
}

class LiveCaptureService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private var alarmToken: String? = null
    private var job: Thread? = null
    @Volatile private var stopping = false

    // Owned by the service on the main thread, independent of the player lifecycle.
    private var captureLock: PowerManager.WakeLock? = null

    private fun keepCpuAwake(minutes: Int) {
        val power = getSystemService(PowerManager::class.java) ?: return
        val lock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "LogosOn:LiveCapture")
        lock.setReferenceCounted(false)
        lock.acquire((minutes + 5L) * 60_000L)
        captureLock = lock
    }

    private fun releaseCpu() {
        val lock = captureLock ?: return
        captureLock = null
        if (lock.isHeld) lock.release()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val source = CaptureSource.parse(intent?.getStringExtra("source"))
        if (intent?.action == "stop") {
            if (source == activeSource && job != null) {
                stopping = true
                state = "saving"
            }
            if (job == null) stopSelf()
            return START_NOT_STICKY
        }
        if (job != null) return START_NOT_STICKY
        stopping = false
        alarmToken = intent?.getStringExtra("alarmToken")
        val duration = (intent?.getIntExtra("minutes", 60) ?: 60).coerceIn(1, 60)
        val kind = if (intent?.getStringExtra("kind") == "video") LiveCaptureFiles.Kind.VIDEO else LiveCaptureFiles.Kind.AUDIO
        if (source == null || Build.VERSION.SDK_INT < 29) {
            finish("failed")
            return START_NOT_STICKY
        }
        try {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, "로고스온 라이브 저장", NotificationManager.IMPORTANCE_LOW))
            startForeground(ID, notification(source), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            keepCpuAwake(if (intent?.action == "recover") 1 else duration)
            WatchLink.publish(this, true)
            job = thread(name = "logoson-live-capture") {
                val result = try {
                    if (intent?.action == "recover") recover(source) else capture(source, kind, duration)
                } catch (_: NoBroadcast) {
                    "offline"
                } catch (_: IllegalArgumentException) {
                    "unsupported"
                } catch (_: Exception) {
                    if (recoverable(this, source) != null) "recoverable" else "failed"
                }
                main.post { finish(result) }
            }
        } catch (_: Exception) {
            finish("failed")
        }
        return START_NOT_STICKY
    }

    private fun finish(rawResult: String) {
        releaseCpu()
        val result = if (watchToken != 0L && watchToken == discardToken) "discarded" else rawResult
        WatchLink.publish(this, false)
        alarmToken?.let { LiveAlarm.finish(this, it, result) }
        alarmToken = null
        job = null
        state = result
        if (result in setOf("saved", "partial", "recovered")) mediaSaved?.invoke()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        stopping = true
        releaseCpu()
        super.onDestroy()
    }

    private fun notification(source: CaptureSource): Notification {
        val stop = PendingIntent.getService(this, 1, Intent(this, javaClass).setAction("stop").putExtra("source", source.id),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        return Notification.Builder(this, CHANNEL)
            .setContentTitle("${source.title} 라이브 저장")
            .setContentText("로고스온 방송만 저장해요.")
            .setWhen(System.currentTimeMillis()).setUsesChronometer(true)
            .setSmallIcon(android.R.drawable.ic_media_pause)
            .setOngoing(true)
            .addAction(Notification.Action.Builder(null, "중지하고 저장", stop).build())
            .build()
    }

    private fun sourceUri(source: CaptureSource): URI {
        if (source == CaptureSource.CTS) return URI.create("https://video.cdn.cts.tv/index.m3u8")
        val response = JSONObject(String(fetch(URI.create(OFFICIAL_LIVE), 64 * 1024).second, Charsets.UTF_8))
        if (!response.optString("liveflag").trim().equals("Y", true)) throw NoBroadcast()
        return LiveRecordingPlaylist.https(URI.create(response.getString("url").trim()))
    }

    private fun capture(source: CaptureSource, kind: LiveCaptureFiles.Kind, minutes: Int): String {
        val currentToken = watchToken
        if (stopping || currentToken == discardToken) return "empty"
        var playlist: URI? = null
        val staging = root(this).also { check(it.isDirectory || it.mkdirs()) }
        val base = File(staging, "${source.id}-${kind.name.lowercase(Locale.US)}-${UUID.randomUUID()}")
        val part = File("${base.path}.part")
        val mark = File("${base.path}.checkpoint")
        val journal = CaptureJournal(part.toPath(), mark.toPath(), LIMIT)
        val deadline = SystemClock.elapsedRealtime() + minutes * 60 * 1000L
        var committed = 0L
        var failures = 0
        var lastKey: String? = null
        var emptyPolls = 0
        var depth = 0
        var partial = false
        val seen = HashSet<String>()
        try {
            loop@ while (currentToken != discardToken && !stopping && SystemClock.elapsedRealtime() < deadline) {
                try {
                    val endpoint = playlist ?: sourceUri(source).also { playlist = it }
                    val (address, body) = fetch(endpoint, 512 * 1024)
                    val list = LiveRecordingPlaylist.parse(address, String(body, Charsets.UTF_8))
                    val variant = list.variant()
                    if (variant != null) {
                        require(++depth <= 4)
                        playlist = variant
                        continue
                    }
                    if (list.ended() && committed == 0L) throw NoBroadcast()
                    var segments = list.segments()
                    if (committed == 0L && segments.isNotEmpty()) {
                        segments.dropLast(1).forEach { seen.add(it.key()) }
                        segments = segments.takeLast(1)
                    }
                    // A sliding playlist may have lost segments during an outage.
                    if (failures > 0 && lastKey != null && segments.isNotEmpty() && segments.none { it.key().toString() == lastKey }) {
                        partial = true
                    }
                    var wrote = false
                    for (segment in segments) {
                        if (currentToken == discardToken || stopping || SystemClock.elapsedRealtime() >= deadline) break@loop
                        if (segment.key() in seen) continue
                        if (staging.usableSpace < 100L * 1024 * 1024 + committed * 3) {
                            partial = true
                            break@loop
                        }
                        val chunk = fetch(segment.uri(), 24 * 1024 * 1024).second
                        if (chunk.isEmpty()) throw IOException("Empty segment")
                        if (committed + chunk.size > LIMIT) { partial = true; break@loop }
                        // Never repeat a potentially non-atomic disk write as a network retry.
                        try {
                            journal.append(chunk)
                        } catch (error: IOException) {
                            throw IllegalStateException("Capture storage unavailable", error)
                        }
                        lastKey = segment.key().toString()
                        committed += chunk.size
                        wrote = true
                        seen.add(segment.key())
                        synchronized(gate) {
                            if (!stopping && currentToken != discardToken)
                                state = if (kind == LiveCaptureFiles.Kind.VIDEO) "video" else "audio"
                        }
                    }
                    if (wrote) failures = 0
                    emptyPolls = if (wrote) 0 else emptyPolls + 1
                    if (list.ended()) break
                    if (emptyPolls >= 20) {
                        if (committed == 0L) return "empty"
                        emptyPolls = 0
                        throw IOException("Stalled live stream")
                    }
                    waitToPoll(list.pollMillis())
                } catch (_: NoBroadcast) {
                    if (committed == 0L) throw NoBroadcast()
                    break
                } catch (_: IOException) {
                    if (stopping || currentToken == discardToken) break
                    failures++
                    if (committed == 0L && failures >= 4) throw IOException("Live unavailable")
                    if (failures % 3 == 0 || playlist == null) {
                        playlist = null
                        depth = 0
                    }
                    synchronized(gate) {
                        if (!stopping && currentToken != discardToken) state = "reconnecting"
                    }
                    waitToPoll(minOf(1000L * failures, 5000L,
                        deadline - SystemClock.elapsedRealtime()))
                } catch (e: IllegalArgumentException) {
                    if (committed == 0L) throw e
                    partial = true
                    break
                }
            }
            synchronized(gate) {
                if (currentToken == discardToken) return "discarded"
                if (committed == 0L) return "empty"
                state = "saving"
            }
            LiveCaptureFiles.save(this, journal, kind, captureName(source, false))
            mark.delete()
            part.delete()
            return if (partial || failures > 0) "partial" else "saved"
        } finally {
            if (currentToken == discardToken) { mark.delete(); part.delete() }
            else if (committed == 0L && !mark.exists()) part.delete()
        }
    }

    private fun recover(source: CaptureSource): String {
        val (part, mark) = recoverable(this, source) ?: return "empty"
        val kind = if (part.name.startsWith("${source.id}-video-")) LiveCaptureFiles.Kind.VIDEO else LiveCaptureFiles.Kind.AUDIO
        LiveCaptureFiles.save(this, CaptureJournal(part.toPath(), mark.toPath(), LIMIT), kind, captureName(source, true))
        mark.delete()
        part.delete()
        return "recovered"
    }

    private fun captureName(source: CaptureSource, recovery: Boolean): String =
        "${source.title} 라이브 " + SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.US).format(Date()) +
            if (recovery) " 복구" else ""

    private fun waitToPoll(ms: Long) {
        val until = SystemClock.elapsedRealtime() + ms
        while (!stopping && SystemClock.elapsedRealtime() < until) Thread.sleep(100)
    }

    private fun fetch(start: URI, cap: Int): Pair<URI, ByteArray> {
        var uri = LiveRecordingPlaylist.https(start)
        val deadline = SystemClock.elapsedRealtime() + 20_000
        repeat(5) {
            if (stopping) throw IOException("Stopped")
            val conn = uri.toURL().openConnection() as HttpsURLConnection
            try {
                conn.instanceFollowRedirects = false
                conn.connectTimeout = 5000
                conn.readTimeout = 5000
                if (uri.toString() == OFFICIAL_LIVE) {
                    conn.setRequestProperty("User-Agent", "YonseiChurchMobile/1.0 Flutter")
                    conn.setRequestProperty("Accept", "application/json")
                }
                val status = conn.responseCode
                if (status in setOf(301,302,303,307,308)) {
                    uri = LiveRecordingPlaylist.https(uri.resolve(conn.getHeaderField("Location") ?: throw IOException("No redirect")))
                } else {
                    if (status != 200 || conn.contentLengthLong > cap) throw IOException("Invalid response")
                    return uri to conn.inputStream.use { stream ->
                        val result = ByteArrayOutputStream()
                        val data = ByteArray(8192)
                        while (!stopping && SystemClock.elapsedRealtime() < deadline) {
                            val n = stream.read(data)
                            if (n < 0) return@use result.toByteArray()
                            if (result.size() + n > cap) throw IOException("Segment exceeds limit")
                            result.write(data, 0, n)
                        }
                        throw IOException("Read interrupted")
                    }
                }
            } finally { conn.disconnect() }
        }
        throw IOException("Too many redirects")
    }

    private class NoBroadcast : Exception()
    internal companion object {
        var mediaSaved: (() -> Unit)? = null
        private const val OFFICIAL_LIVE = "https://app.yonsei.or.kr/pro/liveurl.php?userid="
        private const val LIMIT = 512L * 1024 * 1024
        private const val CHANNEL = "logoson_live_capture"
        private const val ID = 9812
        @Volatile private var startedAt = 0L
        private var watchToken = 0L
        private var recordingAudio = false
        fun watchState(): String = when {
            state == "saving" -> "finishing"
            state !in busy -> "idle"
            recordingAudio -> "audio"
            else -> "video"
        }
        fun token() = if (state in busy) watchToken else 0L
        fun watchSave(context: Context, expected: Long): Boolean {
            val source = activeSource ?: return false
            if (!MediaPolicy.canSave(expected, token(), watchState())) return false
            return command(context, source, "stop", null) == "saving"
        }
        private val busy = setOf("starting", "reconnecting", "audio", "video", "saving")
        @Volatile private var state = "idle"
        @Volatile private var activeSource: CaptureSource? = null
        private val gate = Any()
        @Volatile private var discardToken = 0L
        init { RecordingService.captureGuard = RecordingService.CaptureGuard { state in busy } }
        fun discard(expected: Long): Boolean = synchronized(gate) {
            if (!MediaPolicy.canSave(expected, token(), watchState())) false
            else {
                discardToken = expected
                state = "saving"
                true
            }
        }
        private fun root(context: Context) = File(context.filesDir, "live_capture")
        private fun recoverable(context: Context, source: CaptureSource): Pair<File, File>? {
            val folder = root(context)
            val pattern = Regex("^" + source.id + "-(audio|video)-[a-f0-9-]{36}\\.part$")
            return folder.listFiles()?.asSequence()?.filter { pattern.matches(it.name) }
                ?.sortedByDescending { it.lastModified() }?.mapNotNull { file ->
                    val mark = File(folder, file.name.removeSuffix(".part") + ".checkpoint")
                    val valid = runCatching { CaptureJournal(file.toPath(), mark.toPath(), LIMIT).committedBytes() > 0 }
                        .getOrDefault(false)
                    if (valid) file to mark else null
                }?.firstOrNull()
        }
        fun status(context: Context, source: CaptureSource): Map<String, Any> = mapOf(
            "state" to (if (RecordingService.activeNow) "busyOther" else if (activeSource == source) state else if (state in busy) "busyOther" else "idle"),
            "elapsed" to (if (activeSource == source && state in busy)
                (SystemClock.elapsedRealtime() - startedAt) / 1000 else 0L),
            "canRecover" to (state !in busy && recoverable(context, source) != null),
        )
        fun isBusy(): Boolean = state in busy || RecordingService.activeNow
        fun command(context: Context, source: CaptureSource, command: String, kind: String?, minutes: Int = 60, alarmToken: String? = null): String {
            if (command == "stop") {
                if (activeSource == source && state in setOf("starting", "reconnecting", "audio", "video")) {
                    context.startService(Intent(context, LiveCaptureService::class.java).setAction("stop").putExtra("source", source.id))
                    return "saving"
                }
                return if (activeSource == source) state else "busyOther"
            }
            if (RecordingService.activeNow) return "busyOther"
            if (state in busy) return if (activeSource == source) state else "busyOther"
            if (command != "start" && command != "recover") return "failed"
            if (command == "start" && kind !in setOf("audio", "video")) return "failed"
            if (command == "start" && !com.church.recordmod.AppSettings.wifiAllowed(context)) return "wifiOnly"
            if (command == "start" && !com.church.recordmod.AppSettings.enabled(context,
                    if (kind == "audio") com.church.recordmod.AppSettings.AUDIO_RECORD
                    else com.church.recordmod.AppSettings.VIDEO_RECORD)) return "disabled"
            watchToken = maxOf(watchToken + 1, System.currentTimeMillis())
            recordingAudio = kind == "audio"
            startedAt = SystemClock.elapsedRealtime()
            activeSource = source
            state = if (command == "recover") "saving" else "starting"
            return try {
                context.startForegroundService(Intent(context, LiveCaptureService::class.java)
                    .setAction(command).putExtra("source", source.id).putExtra("kind", kind)
                    .putExtra("minutes", minutes).putExtra("alarmToken", alarmToken))
                state
            } catch (_: Exception) {
                state = "failed"
                state
            }
        }
    }
}
