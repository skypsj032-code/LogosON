package com.church.logosbox.logosbox_app

import com.church.recordmod.ChurchQuickWidget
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

class LiveVideoCaptureService : LiveCaptureService()

open class LiveCaptureService : Service() {
    private val track get() = if (this is LiveVideoCaptureService) video else audio
    private val main = Handler(Looper.getMainLooper())
    private var alarmToken: String? = null
    private var job: Thread? = null
    @Volatile private var expired = false
    private var sessionId = 0L
    @Volatile private var stopping = false

    // Owned by the service on the main thread, independent of the player lifecycle.
    private var networkLock: android.net.wifi.WifiManager.WifiLock? = null
    private var captureLock: PowerManager.WakeLock? = null

    private fun keepCpuAwake(minutes: Int) {
        val power = getSystemService(PowerManager::class.java) ?: return
        val lock = power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "LogosOn:LiveCapture")
        lock.setReferenceCounted(false)
        lock.acquire(if (minutes <= 0) 12L * 60 * 60_000L else (minutes + 5L) * 60_000L)
        captureLock = lock
        // Each recording owns its lock so stopping audio never releases video.
        @Suppress("DEPRECATION")
        runCatching {
            val wifi = applicationContext.getSystemService(android.net.wifi.WifiManager::class.java)
            val request = wifi?.createWifiLock(android.net.wifi.WifiManager.WIFI_MODE_FULL_HIGH_PERF,
                "LogosOn:Capture-" + track.kind)
            request?.acquire()
            networkLock = request
        }
    }

    // 5.26.197: diagnostics in the exportable AppLog. Never logs URLs, keys or tokens.
    private fun logInfo(message: String) {
        runCatching { com.church.recordmod.AppLog.i("LiveCapture", message) }
    }

    private fun describe(error: Throwable): String {
        val top = error.stackTrace.firstOrNull()?.let { "${it.className}.${it.methodName}:${it.lineNumber}" } ?: "?"
        val cause = error.cause?.let { " cause=${it.javaClass.name}: ${it.message}" } ?: ""
        return "${error.javaClass.name}: ${error.message}$cause at $top"
    }

    private fun logError(where: String, error: Throwable) {
        runCatching {
            com.church.recordmod.AppLog.e("LiveCapture", "LIVE_CAPTURE_ERROR where=$where kind=${track.kind} ${describe(error)}", error)
        }
    }

    private var lastSavingNoticeAt = 0L
    private var lastSavingPercent = -1
    private var lastSavingStage = ""

    /** 5.26.197: saving notification with progress and WITHOUT the "중지하고 저장" action. */
    private fun updateSavingNotice(source: CaptureSource, stage: String, percent: Int, force: Boolean = false) {
        val now = SystemClock.elapsedRealtime()
        val pct = percent.coerceIn(0, 100)
        if (!force && stage == lastSavingStage && pct - lastSavingPercent < 5 && now - lastSavingNoticeAt < 500L) return
        lastSavingNoticeAt = now
        lastSavingPercent = pct
        lastSavingStage = stage
        val label = if (track === video) "녹화" else "녹음"
        val text = if (stage.isBlank() || pct <= 0) "잠시만 기다려 주세요${if (stage.isBlank()) "" else " ($stage)"}" else "$stage ($pct%)"
        runCatching {
            getSystemService(NotificationManager::class.java)?.notify(track.id, Notification.Builder(this, CHANNEL)
                .setContentTitle("${source.title} 라이브 $label 저장 중")
                .setContentText(text)
                .setOnlyAlertOnce(true)
                .setSmallIcon(android.R.drawable.stat_sys_download)
                .setOngoing(true)
                .setProgress(100, pct, pct <= 0)
                .setContentIntent(openCaptureRoute())
                .build())
        }
    }

    private fun beginSaving(source: CaptureSource) {
        track.saveStage = "파일 확인 중"
        track.savePercent = 0
        lastSavingStage = ""
        lastSavingPercent = -1
        updateSavingNotice(source, "파일 확인 중", 0, true)
    }

    private fun saveWithProgress(source: CaptureSource, journal: CaptureJournal, kind: LiveCaptureFiles.Kind, name: String): android.net.Uri {
        val startedAt = SystemClock.elapsedRealtime()
        logInfo("LIVE_CAPTURE_SAVE_START kind=${kind.name} source=${source.id} committed=${track.bytes} gaps=${track.gaps.size}")
        val uri = LiveCaptureFiles.save(this, journal, kind, name) { stage, percent ->
            if (track.saveStage != stage) logInfo("LIVE_CAPTURE_SAVE_STAGE kind=${kind.name} stage=$stage percent=$percent")
            track.saveStage = stage
            track.savePercent = percent
            main.post { if (track.state == "saving") updateSavingNotice(source, stage, percent) }
        }
        track.savedUri = uri.toString()
        logInfo("LIVE_CAPTURE_SAVE_OK kind=${kind.name} uri=$uri elapsedMs=${SystemClock.elapsedRealtime() - startedAt}")
        return uri
    }

    private fun releaseCpu() {
        val wifi = networkLock
        networkLock = null
        runCatching { if (wifi?.isHeld == true) wifi.release() }
        val lock = captureLock ?: return
        captureLock = null
        if (lock.isHeld) lock.release()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val source = CaptureSource.parse(intent?.getStringExtra("source"))
        logInfo("LIVE_CAPTURE_COMMAND kind=${track.kind} action=${intent?.action} source=${source?.id} state=${track.state} jobActive=${job != null}")
        if (intent?.action == "stop") {
            if (source != null && source == track.activeSource && job != null) {
                stopping = true
                track.state = "saving"
                logInfo("LIVE_CAPTURE_STOP_TAP kind=${track.kind} source=${source.id}")
                // Remove "중지하고 저장" immediately, before the capture loop notices the stop.
                beginSaving(source)
                notifyWidget(this)
            }
            if (job == null) stopSelf()
            return START_NOT_STICKY
        }
        if (job != null) return START_NOT_STICKY
        stopping = false
        sessionId = track.watchToken
        alarmToken = intent?.getStringExtra("alarmToken")
        val kind = if (track === video) LiveCaptureFiles.Kind.VIDEO else LiveCaptureFiles.Kind.AUDIO
        if (source == null || Build.VERSION.SDK_INT < 29) {
            finish("failed")
            return START_NOT_STICKY
        }
        try {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, "로고스온 라이브 저장", NotificationManager.IMPORTANCE_LOW))
            startForeground(track.id, notification(source), ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
            val recover = intent?.action == "recover"
            val minutes = intent?.getIntExtra("minutes", 0) ?: 0
            logInfo("LIVE_CAPTURE_START kind=${track.kind} source=${source.id} " +
                (if (recover || minutes <= 0) "unlimited" else "minutes=$minutes") + " recover=$recover")
            if (recover) beginSaving(source)
            keepCpuAwake(if (intent?.action == "recover") 1 else intent?.getIntExtra("minutes", 0) ?: 0)
            WatchLink.publish(this, true)
            notifyWidget(this)
            job = thread(name = "logoson-live-${track.kind}") {
                val result = try {
                    if (intent?.action == "recover") recover(source) else capture(source, kind)
                } catch (e: NoBroadcast) {
                    logInfo("LIVE_CAPTURE_NO_BROADCAST kind=${track.kind} ${describe(e)}")
                    "offline"
                } catch (e: IllegalArgumentException) {
                    logError("capture-unsupported", e)
                    "unsupported"
                } catch (e: Exception) {
                    logError(if (intent?.action == "recover") "recover" else "capture", e)
                    if (recoverable(this, source, track.kind) != null) "recoverable" else "failed"
                }
                main.post { finish(result) }
            }
        } catch (e: Exception) {
            logError("start-foreground", e)
            finish("failed")
        }
        return START_NOT_STICKY
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        // Android 15 dataSync limit: stop promptly and keep committed parts for recovery.
        runCatching { com.church.recordmod.AppLog.w("LiveCapture", "LIVE_CAPTURE_ERROR where=onTimeout kind=${track.kind} fgsType=$fgsType state=${track.state} bytes=${track.bytes}") }
        expired = true
        stopping = true
        releaseCpu()
        track.state = "saving"
        notifyWidget(this)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun finish(rawResult: String) {
        if (sessionId != track.watchToken) return
        releaseCpu()
        val result = if (track.watchToken != 0L && track.watchToken == track.discardToken) "discarded" else rawResult
        alarmToken?.let { LiveAlarm.finish(this, it, result) }
        alarmToken = null
        job = null
        track.keys = emptyMap()
        track.relayUrl = null
        track.usingRelay = false
        if (track.disconnectedAt != 0L) {
            val clock = SimpleDateFormat("HH:mm:ss", Locale.US)
            track.gaps = (track.gaps + (clock.format(Date(track.disconnectedAt)) + "–" + clock.format(Date()))).takeLast(10)
            track.disconnectedAt = 0L
        }
        runCatching {
            val row = org.json.JSONObject().put("source", track.activeSource?.title).put("kind", track.kind)
                .put("start", track.wallStart).put("end", System.currentTimeMillis())
                .put("bytes", track.bytes).put("result", result).put("gaps", track.gaps.joinToString(", "))
            val prefs = getSharedPreferences("capture_history", Context.MODE_PRIVATE)
            val rows = org.json.JSONArray(prefs.getString("rows", "[]") ?: "[]").put(row)
            while (rows.length() > 30) rows.remove(0)
            prefs.edit().putString("rows", rows.toString()).apply()
        }
        logInfo("LIVE_CAPTURE_FINISH kind=${track.kind} result=$result bytes=${track.bytes} gaps=${track.gaps.size}")
        track.bytes = 0L
        track.saveStage = ""
        track.savePercent = 0
        track.state = result
        shared.clear()
        WatchLink.publish(this, isBusy())
        notifyWidget(this)
        if (result in setOf("saved", "partial", "spaceSaved", "recovered")) mediaSaved?.invoke()
        stopForeground(STOP_FOREGROUND_REMOVE)
        runCatching { reportIssue(result) }
        stopSelf()
    }

    private fun reportIssue(result: String) {
        val reason = when (result) {
            "recoverable" -> "저장이 중단됐어요. 라이브 화면에서 파일을 복구해 주세요."
            "partial" -> "일부 구간만 저장했어요. 보관함에서 확인해 주세요."
            "spaceSaved" -> "저장 공간이 부족해 지금까지 받은 부분만 저장했어요."
            "noSpace" -> "저장 공간이 부족해 시작하지 못했어요."
            "offline", "empty" -> "저장할 방송이 없었어요."
            "unsupported", "failed" -> "저장하지 못했어요. 방송과 저장 공간을 확인해 주세요."
            else -> return
        }
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (!manager.areNotificationsEnabled()) return
        val launch = packageManager.getLaunchIntentForPackage(packageName) ?: return
        launch.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        launch.putExtra("open_tab", if (result == "recoverable") "live" else "library")
        launch.putExtra("logoson_route", if (result == "recoverable") "live" else "library")
        val open = PendingIntent.getActivity(this, track.id, launch, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val title = if (track === audio) "녹음" else "녹화"
        manager.notify("capture-result", track.id, Notification.Builder(this, CHANNEL)
            .setContentTitle("${track.activeSource?.title.orEmpty()} $title 결과")
            .setSmallIcon(android.R.drawable.stat_notify_error)
            .setContentText(reason).setStyle(Notification.BigTextStyle().bigText(reason))
            .setContentIntent(open).setAutoCancel(true).build())
    }

    override fun onDestroy() {
        logInfo("LIVE_CAPTURE_DESTROY kind=${track.kind} state=${track.state} stopping=$stopping")
        stopping = true
        releaseCpu()
        super.onDestroy()
    }

    private fun updateNotice(source: CaptureSource, retry: Boolean) {
        if (track.state !in busy || stopping || track.watchToken != sessionId) return
        getSystemService(NotificationManager::class.java)?.notify(track.id, notification(source, retry))
    }

    private fun notification(source: CaptureSource, retry: Boolean = false): Notification {
        val stop = PendingIntent.getService(this, track.id, Intent(this, javaClass).setAction("stop").putExtra("source", source.id),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        return Notification.Builder(this, CHANNEL)
            .setContentTitle("${source.title} 라이브 ${if (track === video) "녹화" else "녹음"}")
            .setContentText(if (retry) "방송 수신이 끊겨 다시 연결하고 있어요." else "로고스온 방송만 저장해요.")
            .setOnlyAlertOnce(true).setWhen(track.wallStart).setUsesChronometer(true)
            .setSmallIcon(android.R.drawable.ic_media_pause)
            .setOngoing(true)
            .setContentIntent(openCaptureRoute())
            .addAction(Notification.Action.Builder(null, "중지하고 저장", stop).build())
            .build()
    }

    /** Tapping the ongoing capture notification opens the Flutter live tab. */
    private fun openCaptureRoute(): PendingIntent? {
        val launch = packageManager.getLaunchIntentForPackage(packageName) ?: return null
        launch.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        launch.putExtra("logoson_route", "live")
        return PendingIntent.getActivity(this, track.id + 1000, launch,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
    }

    private fun sourceUri(source: CaptureSource): URI {
        if (source == CaptureSource.CTS) return URI.create("https://video.cdn.cts.tv/index.m3u8")
        val response = JSONObject(String(fetch(URI.create(OFFICIAL_LIVE), 64 * 1024).second, Charsets.UTF_8))
        val liveBr = response.optString("livebr", "").trim()
        if (liveBr.isNotEmpty()) lastChurchLiveBr = liveBr
        val flag = response.optString("liveflag").trim()
        if (!flag.equals("Y", true)) {
            val relay = track.relayUrl
            if (flag.equals("N", true) && relay != null && !track.scheduled &&
                SttSecretStore.hasLiveRelayPassword(this)) {
                val uri = LiveRecordingPlaylist.https(URI.create(relay))
                if (probeLiveStream(uri)) {
                    if (track.relayUrl != relay) throw NoBroadcast()
                    track.usingRelay = true
                    return uri
                }
            }
            throw NoBroadcast()
        }
        track.usingRelay = false
        return LiveRecordingPlaylist.https(URI.create(response.getString("url").trim()))
    }

    private fun probeLiveStream(start: URI): Boolean = runCatching {
        var current = start
        repeat(4) {
            val (address, body) = fetch(current, 512 * 1024)
            val parsed = LiveRecordingPlaylist.parse(address, String(body, Charsets.UTF_8))
            val variant = parsed.variant()
            if (variant != null) {
                variant.host?.let { com.church.recordmod.AppLog.hideLiveHost(it) }
                current = variant
            } else {
                return@runCatching !parsed.ended() && parsed.segments().isNotEmpty()
            }
        }
        false
    }.getOrDefault(false)

    private fun capture(source: CaptureSource, kind: LiveCaptureFiles.Kind): String {
        val currentToken = track.watchToken
        if (stopping || currentToken == track.discardToken) return "empty"
        var playlist: URI? = null
        val staging = root(this).also { check(it.isDirectory || it.mkdirs()) }
        val base = File(staging, "${source.id}-${kind.name.lowercase(Locale.US)}-${UUID.randomUUID()}")
        val part = File("${base.path}.part")
        val mark = File("${base.path}.checkpoint")
        val journal = CaptureJournal(part.toPath(), mark.toPath(), LIMIT)
        val started = Date()
        val time = SimpleDateFormat("HH:mm:ss", Locale.US)
        var interrupted = 0L
        fun closeGap() {
            if (interrupted == 0L) return
            val span = time.format(Date(interrupted)) + "–" + time.format(Date())
            track.gaps = (track.gaps + span).takeLast(10)
            interrupted = 0L
            track.disconnectedAt = 0L
            runCatching { updateNotice(source, false) }
        }
        var committed = 0L
        var failures = 0
        var lastKey: String? = null
        var emptyPolls = 0
        var depth = 0
        var partial = false
        var lowSpace = false
        val seen = HashSet<String>()
        try {
            loop@ while (currentToken != track.discardToken && !stopping && (track.unlimited || SystemClock.elapsedRealtime() < track.deadline)) {
                if (track.relayRevoked) {
                    if (committed > 0L) partial = true
                    break
                }
                try {
                    if (!com.church.recordmod.AppSettings.wifiAllowed(this)) {
                        if (committed == 0L) return "wifiOnly"
                        partial = true
                        break
                    }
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
                    track.keys = segments.takeLast(48).associate {
                        it.uri().toString() to "${source.id}\n${it.key()}\n${it.uri()}"
                    }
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
                        if (currentToken == track.discardToken || stopping || (!track.unlimited && SystemClock.elapsedRealtime() >= track.deadline)) break@loop
                        if (segment.key() in seen) continue
                        val key = "${source.id}\n${segment.key()}\n${segment.uri()}"
                        val chunk = shared.read(key) { fetch(segment.uri(), 24 * 1024 * 1024).second }
                        if (stopping || currentToken == track.discardToken) break@loop
                        if (chunk.isEmpty()) throw IOException("Empty segment")
                        val reserved = synchronized(gate) {
                            if (MediaPolicy.fits(staging.usableSpace, audio.bytes, video.bytes, chunk.size.toLong())) {
                                track.bytes = committed + chunk.size
                                true
                            } else false
                        }
                        if (!reserved) {
                            lowSpace = true
                            break@loop
                        }
                        // Never repeat a potentially non-atomic disk write as a network retry.
                        try {
                            journal.appendLive(chunk, SystemClock.elapsedRealtime(), 256L * 1024 * 1024)
                        } catch (error: IOException) {
                            throw IllegalStateException("Capture storage unavailable", error)
                        }
                        lastKey = segment.key().toString()
                        committed += chunk.size
                        wrote = true
                        seen.add(segment.key())
                        synchronized(gate) {
                            if (!stopping && currentToken != track.discardToken) {
                                val nextState = if (kind == LiveCaptureFiles.Kind.VIDEO) "video" else "audio"
                                val changed = track.state != nextState
                                track.state = nextState
                                if (changed) notifyWidget(this)
                            }
                        }
                    }
                    if (wrote) {
                        if (interrupted != 0L) logInfo("LIVE_CAPTURE_RECONNECTED kind=${track.kind} failures=$failures gapMs=${System.currentTimeMillis() - interrupted} committed=$committed")
                        failures = 0
                        closeGap()
                    }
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
                } catch (e: IOException) {
                    if (stopping || currentToken == track.discardToken) break
                    failures++
                    if (interrupted == 0L) {
                        interrupted = System.currentTimeMillis()
                        track.disconnectedAt = interrupted
                        runCatching { com.church.recordmod.AppLog.w("LiveCapture",
                            "LIVE_CAPTURE_GAP kind=${track.kind} failures=$failures committed=$committed ${describe(e)}") }
                    }
                    if (failures == 3) runCatching { updateNotice(source, true) }
                    if (committed == 0L && failures >= 4) throw IOException("Live unavailable")
                    if (failures % 3 == 0 || playlist == null) {
                        playlist = null
                        depth = 0
                    }
                    synchronized(gate) {
                        if (!stopping && currentToken != track.discardToken && track.state != "reconnecting") {
                            track.state = "reconnecting"
                            notifyWidget(this)
                        }
                    }
                    val backoff = minOf(1000L * failures, 5000L)
                    waitToPoll(if (track.unlimited) backoff else minOf(backoff, track.deadline - SystemClock.elapsedRealtime()))
                } catch (e: IllegalArgumentException) {
                    if (committed == 0L) throw e
                    partial = true
                    break
                }
            }
            synchronized(gate) {
                if (currentToken == track.discardToken) return "discarded"
                if (committed == 0L) return if (lowSpace) "noSpace" else "empty"
                if (expired) return "recoverable"
                track.state = "saving"
            }
            closeGap()
            main.post { if (track.state == "saving") beginSaving(source) }
            logInfo("LIVE_CAPTURE_SAVE_INPUT kind=${kind.name} committed=$committed partial=$partial failures=$failures lowSpace=$lowSpace")
            saveWithProgress(source, journal, kind, captureName(source, kind, false, started))
            journal.clearParts()
            if (lowSpace) return "spaceSaved"
            return if (partial || failures > 0) "partial" else "saved"
        } finally {
            if (currentToken == track.discardToken) journal.clearParts()
            else if (committed == 0L && !mark.exists()) part.delete()
        }
    }

    private fun recover(source: CaptureSource): String {
        val (part, mark) = recoverable(this, source, track.kind) ?: return "empty"
        val kind = if (part.name.startsWith("${source.id}-video-")) LiveCaptureFiles.Kind.VIDEO else LiveCaptureFiles.Kind.AUDIO
        val journal = CaptureJournal(part.toPath(), mark.toPath(), LIMIT)
        main.post { if (track.state == "saving") beginSaving(source) }
        saveWithProgress(source, journal, kind, captureName(source, kind, true))
        journal.clearParts()
        return "recovered"
    }

    private fun captureName(
        source: CaptureSource,
        kind: LiveCaptureFiles.Kind,
        recovery: Boolean,
        start: Date = Date(),
    ): String {
        val local = java.util.Calendar.getInstance(java.util.TimeZone.getTimeZone("Asia/Seoul"))
        local.time = start
        // 5.26.223: event-based recording file naming (manual period in 예약 관리 or livebr special event).
        if (source == CaptureSource.CHURCH && !recovery) {
            val eventTitle = runCatching {
                val raw = applicationContext
                    .getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                    .getString("flutter.logoson.recording_event.v1", null)
                val json = if (!raw.isNullOrBlank()) JSONObject(raw) else null
                val manualName = json?.optString("name", "") ?: ""
                val manualStart = json?.optString("startDate", "") ?: ""
                val manualEnd = json?.optString("endDate", "") ?: ""
                val year = local.get(java.util.Calendar.YEAR)
                val month = local.get(java.util.Calendar.MONTH) + 1
                val day = local.get(java.util.Calendar.DAY_OF_MONTH)
                val iso = String.format(Locale.US, "%04d-%02d-%02d", year, month, day)
                val resolved = RecordingEventNaming.resolveEventName(
                    iso, manualName, manualStart, manualEnd, lastChurchLiveBr,
                )
                if (resolved.isNullOrEmpty()) null else {
                    val existing = LiveCaptureFiles.listDisplayNames(this, kind)
                    RecordingEventNaming.buildEventTitle(
                        local.get(java.util.Calendar.DAY_OF_WEEK),
                        year, month, day,
                        local.get(java.util.Calendar.HOUR_OF_DAY),
                        local.get(java.util.Calendar.MINUTE),
                        manualName, manualStart, manualEnd, lastChurchLiveBr, existing,
                    )
                }
            }.getOrNull()
            if (!eventTitle.isNullOrBlank()) return eventTitle
        }
        // 5.26.206: label by worship time slot (manual and scheduled captures share this path).
        val label = if (source != CaptureSource.CHURCH || recovery) WorshipLabel.LIVE else WorshipLabel.worshipLabelFor(
            local.get(java.util.Calendar.DAY_OF_WEEK),
            local.get(java.util.Calendar.HOUR_OF_DAY),
            local.get(java.util.Calendar.MINUTE),
        )
        val stamp = SimpleDateFormat("yyyyMMdd_HHmmss_SSS", Locale.US).apply { timeZone = local.timeZone }
        return source.title + " " + label + " " + stamp.format(start) + if (recovery) " 복구" else ""
    }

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
                            if (n < 0) {
                                val declared = conn.contentLengthLong
                                if (declared > 0 && conn.contentEncoding == null && result.size().toLong() != declared)
                                    throw IOException("Incomplete response")
                                return@use result.toByteArray()
                            }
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
        @Volatile private var lastChurchLiveBr: String = ""
        val shared = SharedSegments(12 * 1024 * 1024)
        private const val LIMIT = 512L * 1024 * 1024
        private const val CHANNEL = "logoson_live_capture"
        private const val ID = 9812
        private class Track(val kind: String, val service: Class<out Service>, val id: Int) {
            @Volatile var keys: Map<String,String> = emptyMap()
            @Volatile var bytes = 0L
            @Volatile var wallStart = 0L
            @Volatile var deadline = 0L
            @Volatile var unlimited = false
            @Volatile var scheduled = false
            @Volatile var gaps: List<String> = emptyList()
            @Volatile var disconnectedAt = 0L
            @Volatile var startedAt = 0L
            @Volatile var watchToken = 0L
            @Volatile var discardToken = 0L
            @Volatile var state = "idle"
            @Volatile var saveStage = ""
            @Volatile var savePercent = 0
            @Volatile var savedUri = ""
            @Volatile var activeSource: CaptureSource? = null
            @Volatile var relayUrl: String? = null
            @Volatile var usingRelay = false
            @Volatile var relayRevoked = false
        }
        private val audio = Track("audio", LiveCaptureService::class.java, ID)
        private val video = Track("video", LiveVideoCaptureService::class.java, 19812)
        private val busy = setOf("starting", "reconnecting", "audio", "video", "saving")
        private val gate = Any()
        // Legacy single-session callers and the watch target the active audio first.
        private fun select(kind: String?) = when (kind) {
            "audio" -> audio
            "video" -> video
            else -> if (audio.state in busy || video.state !in busy) audio else video
        }
        fun watchState(): String = with(select(null)) {
            when {
                state == "saving" -> "finishing"
                state !in busy -> "idle"
                else -> kind
            }
        }
        fun playbackKey(source: String, uri: String): String? {
            for (track in listOf(audio,video)) {
                if (track.activeSource?.id == source && track.state in busy)
                    track.keys[uri]?.let { return it }
            }
            return null
        }
        fun simultaneous() = audio.state in busy && video.state in busy
        fun token() = with(select(null)) { if (state in busy) watchToken else 0L }
        fun watchSave(context: Context, expected: Long): Boolean = synchronized(gate) {
            val target = select(null)
            val source = target.activeSource ?: return false
            if (!MediaPolicy.canSave(expected, token(), watchState())) return false
            command(context, source, "stop", target.kind) == "saving"
        }
        init { RecordingService.captureGuard = RecordingService.CaptureGuard { audio.state in busy || video.state in busy } }
        fun discard(expected: Long): Boolean = synchronized(gate) {
            val target = select(null)
            if (!MediaPolicy.canSave(expected, token(), watchState())) false
            else {
                target.discardToken = expected
                target.state = "saving"
                true
            }
        }
        private fun root(context: Context) = File(context.filesDir, "live_capture")
        private fun recoverable(context: Context, source: CaptureSource, kind: String): Pair<File, File>? {
            val folder = root(context)
            val pattern = Regex("^" + source.id + "-" + kind + "-[a-f0-9-]{36}\\.part$")
            return folder.listFiles()?.asSequence()?.filter { pattern.matches(it.name) }
                ?.sortedByDescending { it.lastModified() }?.mapNotNull { file ->
                    val mark = File(folder, file.name.removeSuffix(".part") + ".checkpoint")
                    val valid = runCatching { CaptureJournal(file.toPath(), mark.toPath(), LIMIT).committedBytes() > 0 }
                        .getOrDefault(false)
                    if (valid) file to mark else null
                }?.firstOrNull()
        }
        fun status(context: Context, source: CaptureSource, kind: String? = null): Map<String, Any> =
            with(select(kind)) { mapOf(
            "state" to (if (RecordingService.activeNow) "busyOther" else if (activeSource == source) state else if (state in busy) "busyOther" else "idle"),
            "elapsed" to (if (activeSource == source && state in busy)
                (SystemClock.elapsedRealtime() - startedAt) / 1000 else 0L),
            "bytes" to (if (activeSource == source && state in busy) bytes else 0L),
            "unlimited" to (activeSource == source && state in busy && unlimited),
            "remaining" to (if (unlimited) -1L else (deadline - SystemClock.elapsedRealtime()).coerceAtLeast(0L) / 1000L),
            "extendable" to (if (!scheduled && !unlimited && activeSource == source) 60 else 0),
            "free" to (context.filesDir.usableSpace - audio.bytes - video.bytes - 128L*1024*1024).coerceAtLeast(0L),
            "combined" to (audio.bytes + video.bytes),
            "gaps" to (if (activeSource == source) gaps.joinToString(", ") else ""),
            "saveStage" to (if (activeSource == source && state == "saving") saveStage else ""),
            "savePercent" to (if (activeSource == source && state == "saving") savePercent else 0),
            "savedUri" to (if (activeSource == source && state in setOf("saved", "partial", "spaceSaved", "recovered")) savedUri else ""),
            "disconnectedAt" to (if (activeSource == source && state == "reconnecting") disconnectedAt else 0L),
            "canRecover" to (state !in busy && recoverable(context, source, this.kind) != null),
        ) }
        fun isBusy(): Boolean = audio.state in busy || video.state in busy || RecordingService.activeNow
        fun busyFor(kind: String?) = select(kind).state in busy || RecordingService.activeNow
        fun clearRelayUrls() = synchronized(gate) {
            for (t in listOf(audio, video)) {
                if (t.relayUrl != null || t.usingRelay) {
                    t.relayUrl = null
                    t.relayRevoked = true
                }
            }
        }
        fun command(context: Context, source: CaptureSource, command: String, kind: String?, minutes: Int = 0, alarmToken: String? = null, relayUrl: String? = null): String {
            synchronized(gate) {
                val track = select(kind)
                with(track) {
                    if (command == "extend") {
                        val now = SystemClock.elapsedRealtime()
                        if (kind !in setOf("audio","video") || activeSource != source || scheduled || unlimited ||
                            state !in setOf("audio","video","reconnecting") || deadline <= now ||
                            minutes !in setOf(30,60)) return "limit"
                        deadline += minutes*60000L
                        return state
                    }
                    if (command == "stop") {
                        if (activeSource == source && state in setOf("starting", "reconnecting", "audio", "video")) {
                            context.startService(Intent(context, track.service).setAction("stop").putExtra("source", source.id))
                            return "saving"
                        }
                        return if (activeSource == source) state else "busyOther"
                    }
                    if (RecordingService.activeNow) return "busyOther"
                    if (state in busy) return if (activeSource == source) state else "busyOther"
                    if (command != "start" && command != "recover") return "failed"
                    if (command == "start" && kind !in setOf("audio", "video")) return "failed"
                    if (command == "start" && !com.church.recordmod.AppSettings.wifiAllowed(context)) return "wifiOnly"
                    // 5.26.209: refuse to start when storage is too low (pre-warning).
                    if (command == "start" && !AudioEffects209.hasRoomForRecording(context)) {
                        if (alarmToken != null) AudioEffects209.notifyScheduleFailure(context, "저장 공간이 부족해요.")
                        return "noSpace"
                    }
                    if (command == "start" && !com.church.recordmod.AppSettings.enabled(context,
                            if (kind == "audio") com.church.recordmod.AppSettings.AUDIO_RECORD
                            else com.church.recordmod.AppSettings.VIDEO_RECORD)) return "disabled"
                    watchToken = maxOf(audio.watchToken + 1, video.watchToken + 1, System.currentTimeMillis())
                    startedAt = SystemClock.elapsedRealtime()
                    wallStart = System.currentTimeMillis()
                    unlimited = alarmToken == null && minutes <= 0
                    deadline = if (unlimited) 0L else startedAt + minutes.coerceAtLeast(1).toLong() * 60000L
                    scheduled = alarmToken != null
                    gaps = emptyList()
                    disconnectedAt = 0L
                    saveStage = ""
                    savePercent = 0
                    savedUri = ""
                    activeSource = source
                    val acceptedRelay = relayUrl?.takeIf {
                        command == "start" && source == CaptureSource.CHURCH && alarmToken == null &&
                            it.startsWith("https://") && it.endsWith(".m3u8") &&
                            SttSecretStore.hasLiveRelayPassword(context)
                    }
                    track.relayUrl = acceptedRelay
                    usingRelay = false
                    relayRevoked = false
                    acceptedRelay?.let { value ->
                        runCatching { URI.create(value).host }.getOrNull()?.let {
                            com.church.recordmod.AppLog.hideLiveHost(it)
                        }
                    }
                    state = if (command == "recover") "saving" else "starting"
                    val out = try {
                        context.startForegroundService(Intent(context, track.service)
                            .setAction(command).putExtra("source", source.id).putExtra("kind", kind)
                            .putExtra("minutes", minutes).putExtra("alarmToken", alarmToken))
                        state
                    } catch (_: Exception) {
                        state = "failed"
                        state
                    }
                    notifyWidget(context)
                    return out
                }
            }
        }

        fun notifyWidget(context: Context) {
            runCatching { ChurchQuickWidget.updateAll(context.applicationContext) }
        }

        fun isFlutterActive(): Boolean = audio.state in busy || video.state in busy

        fun isFlutterEnding(): Boolean {
            val activeTracks = listOf(audio, video).filter { it.state in busy }
            return activeTracks.isNotEmpty() && activeTracks.all { it.state == "saving" }
        }

        fun widgetStatusText(): String {
            if (simultaneous()) return "라이브 녹음·녹화 중"
            val t = select(null)
            return when (t.state) {
                "saving" -> "저장 마무리 중"
                "starting" -> "라이브 저장 준비 중"
                "reconnecting" -> "방송 다시 연결 중"
                "video" -> "라이브 녹화 중"
                "audio" -> "라이브 녹음 중"
                else -> ""
            }
        }

        fun stopAllActive(context: Context, expectedToken: Long = 0L): Boolean = synchronized(gate) {
            if (expectedToken != 0L && expectedToken != token()) return false
            var stopped = false
            for (t in listOf(audio, video)) {
                val src = t.activeSource ?: continue
                if (t.state in setOf("starting", "reconnecting", "audio", "video")) {
                    if (command(context, src, "stop", t.kind) == "saving") stopped = true
                }
            }
            if (stopped) notifyWidget(context)
            stopped
        }
    }
}

/** Public reflection entry point for ChurchQuickWidget (no compile-time Java->Kotlin dependency). */
object LiveCaptureWidgetBridge {
    @JvmStatic fun isActive(): Boolean = LiveCaptureService.isFlutterActive()
    @JvmStatic fun isEnding(): Boolean = LiveCaptureService.isFlutterEnding()
    @JvmStatic fun token(): Long = LiveCaptureService.token()
    @JvmStatic fun statusText(): String = LiveCaptureService.widgetStatusText()
    @JvmStatic fun start(context: Context, kind: String, minutes: Int): String =
        LiveCaptureService.command(context.applicationContext, CaptureSource.CHURCH, "start", kind, minutes)
    @JvmStatic fun stop(context: Context, token: Long): Boolean =
        LiveCaptureService.stopAllActive(context.applicationContext, token)
}
