package com.church.logosbox.logosbox_app

import android.app.*
import android.content.*
import android.content.pm.ServiceInfo
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.net.Uri
import android.os.*
import androidx.media3.common.*
import androidx.media3.datasource.*
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.hls.HlsMediaSource
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.ByteArrayOutputStream
import java.io.IOException

// Only whole, clear segments advertised by an active capture are eligible.
// Manifests, keys, byte ranges and other renditions retain the normal Media3 path.
@androidx.annotation.OptIn(markerClass = [androidx.media3.common.util.UnstableApi::class])
private class LiveData(private val source: String, private val upstream: DataSource) : DataSource by upstream {
    private var data: ByteArray? = null
    private var address: Uri? = null
    private var offset = 0
    private var direct = false

    override fun open(spec: DataSpec): Long {
        val key = if (spec.position == 0L && spec.length == -1L && spec.httpMethod == DataSpec.HTTP_METHOD_GET)
            LiveCaptureService.playbackKey(source, spec.uri.toString()) else null
        if (key == null) {
            direct = true
            return upstream.open(spec)
        }
        val bytes = LiveCaptureService.shared.read(key) {
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(32768)
            try {
                val length = upstream.open(spec)
                if (length > 24L * 1024 * 1024) throw IOException("Oversized segment")
                while (true) {
                    if (Thread.currentThread().isInterrupted) throw java.io.InterruptedIOException()
                    val n = upstream.read(buffer, 0, buffer.size)
                    if (n < 0) break
                    if (output.size() + n > 24 * 1024 * 1024) throw IOException("Oversized segment")
                    output.write(buffer, 0, n)
                }
                if (length >= 0 && output.size().toLong() != length) throw IOException("Incomplete segment")
                output.toByteArray()
            } finally { upstream.close() }
        }
        offset = 0
        data = bytes
        address = spec.uri
        return bytes.size.toLong()
    }
    override fun getUri(): Uri? = address ?: upstream.uri
    override fun read(target: ByteArray, start: Int, length: Int): Int {
        val bytes = data ?: return upstream.read(target, start, length)
        if (length == 0) return 0
        if (offset == bytes.size) return -1
        val n = minOf(length, bytes.size - offset)
        bytes.copyInto(target, start, offset, offset + n)
        offset += n
        return n
    }
    override fun close() {
        data = null
        address = null
        if (direct) { direct = false; upstream.close() }
    }
}

@androidx.annotation.OptIn(markerClass = [androidx.media3.common.util.UnstableApi::class])
internal class LiveEngine(
    private val context: Context,
    private val engine: FlutterEngine,
    private val onOpening: (() -> Unit)? = null,
) {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "logoson/live-engine")
    private val main = Handler(Looper.getMainLooper())
    private var texture: TextureRegistry.SurfaceProducer? = null
    private var player: ExoPlayer? = null
    private var session: MediaSession? = null
    private var generation = -1L
    private var waiting: MethodChannel.Result? = null
    private var retries = 0
    private var hidden = false
    private var listen = false
    private var lastState: Map<String, Any>? = null
    private var title = ""
    private var foreground = false
    val isActive: Boolean get() = player != null

    init {
        channel.setMethodCallHandler { call, result ->
            try {
                val id = call.argument<Number>("id")?.toLong() ?: error("id")
                if (call.method == "open") {
                    onOpening?.invoke()
                    close()
                    generation = id
                    waiting = result
                    val uri = Uri.parse(call.argument<String>("url") ?: error("url"))
                    val source = call.argument<String>("source") ?: error("source")
                    require(uri.scheme == "https" && !uri.host.isNullOrEmpty() && source in setOf("church", "cts"))
                    title = call.argument<String>("title").orEmpty()
                    listen = call.argument<Boolean>("listen") == true
                    hidden = call.argument<Boolean>("hidden") == true
                    open(uri,source)
                } else if (id != generation) result.success(null)
                else {
                    when (call.method) {
                        "play" -> player?.play()
                        "pause" -> player?.pause()
                        "volume" -> player?.volume = call.argument<Number>("volume")!!.toFloat().coerceIn(0f,1f)
                        "quality" -> {
                            val height = call.argument<Number>("height")?.toInt() ?: 0
                            val current = player
                            if (current != null) {
                                val params = current.trackSelectionParameters.buildUpon()
                                if (height in setOf(360,480,720,1080)) params.setMaxVideoSize(Int.MAX_VALUE, height)
                                else params.clearVideoSizeConstraints()
                                current.trackSelectionParameters = params.build()
                            }
                        }
                        "visibility" -> {
                            val prevListen = listen
                            listen = call.argument<Boolean>("listen") == true
                            hidden = call.argument<Boolean>("hidden") == true
                            if (hidden || listen) updateTracks() else restoreVideo()
                            if (prevListen != listen && foreground) {
                                val current = player
                                val s = session
                                if (current != null && s != null) {
                                    LivePlaybackNotice.show(
                                        context = context,
                                        token = s.sessionToken,
                                        title = title,
                                        subtitle = if (listen) "라이브 듣기 중" else "라이브 재생 중",
                                        playing = true,
                                        allowSeek = false,
                                        onAction = { action ->
                                            main.post {
                                                if (player !== current) return@post
                                                when (action) {
                                                    LivePlaybackNotice.ACTION_PLAY -> current.play()
                                                    LivePlaybackNotice.ACTION_PAUSE, LivePlaybackNotice.ACTION_STOP -> current.pause()
                                                }
                                            }
                                        },
                                    )
                                }
                            }
                        }
                        "dispose" -> close()
                        else -> { result.notImplemented(); return@setMethodCallHandler }
                    }
                    result.success(null)
                }
            } catch (_: Exception) {
                if (waiting === result) { waiting = null; close() }
                result.error("live", "라이브 재생을 시작하지 못했습니다.", null)
            }
        }
    }

    private fun open(uri: Uri, source: String) {
        val producer = engine.renderer.createSurfaceProducer()
        texture = producer
        producer.setSize(640,360)
        val http = DefaultHttpDataSource.Factory().setConnectTimeoutMs(6000).setReadTimeoutMs(8000)
        val factory = DataSource.Factory { LiveData(source,http.createDataSource()) }
        val p = ExoPlayer.Builder(context).build()
        player = p
        p.setAudioAttributes(AudioAttributes.DEFAULT,true)
        p.setHandleAudioBecomingNoisy(true)
        p.setWakeMode(C.WAKE_MODE_NETWORK)
        producer.setCallback(object : TextureRegistry.SurfaceProducer.Callback {
            override fun onSurfaceAvailable() { if (player === p) p.setVideoSurface(producer.surface) }
            override fun onSurfaceCleanup() { if (player === p) p.clearVideoSurface() }
        })
        p.setVideoSurface(producer.surface)
        updateTracks()
        p.addListener(object : Player.Listener {
            override fun onVideoSizeChanged(size: VideoSize) {
                if (player === p && size.width > 0 && size.height > 0) producer.setSize(size.width,size.height)
            }
            override fun onEvents(changed: Player, events: Player.Events) {
                if (player !== p || p.playerError != null) return
                if (p.playbackState == Player.STATE_READY && waiting != null) {
                    waiting?.success(producer.id())
                    waiting = null
                    runCatching { installControls(p) }
                }
                if (waiting == null) publish(p)
            }
            override fun onPlayerError(error: PlaybackException) {
                if (player !== p) return
                runCatching {
                    com.church.recordmod.AppLog.w("LiveEngine", "LIVE_PLAYER_ERROR ${error.errorCodeName} retries=${retries} playWhenReady=${p.playWhenReady}", error)
                }
                if (waiting != null) {
                    main.post { if (player === p && waiting != null) close() }
                } else if (retries < 3 && p.playWhenReady) {
                    val delay = 1500L shl retries
                    retries++
                    main.postDelayed({ if (player === p && p.playWhenReady) p.prepare() }, delay)
                } else publish(p, true)
            }
        })
        p.setMediaSource(HlsMediaSource.Factory(factory).createMediaSource(MediaItem.fromUri(uri)))
        p.prepare()
        main.postDelayed({ if (player === p && waiting != null) close() }, 12000L)
    }

    fun restoreVideo() {
        val p = player ?: return
        val producer = texture ?: return
        if (listen) return
        hidden = false
        updateTracks()
        val surface = producer.surface
        if (surface.isValid) p.setVideoSurface(surface)
    }

    private fun updateTracks() {
        val p = player ?: return
        if (p.trackSelectionParameters.disabledTrackTypes.contains(C.TRACK_TYPE_VIDEO) == (hidden || listen)) return
        p.trackSelectionParameters = p.trackSelectionParameters.buildUpon()
            .setTrackTypeDisabled(C.TRACK_TYPE_VIDEO, hidden || listen).build()
    }

    private fun installControls(p: ExoPlayer) {
        val s = MediaSession(context,"LogosOnLive")
        session = s
        s.setMetadata(MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE,title).build())
        s.setCallback(object : MediaSession.Callback() {
            override fun onPlay() { if (player === p) p.play() }
            override fun onPause() { if (player === p) p.pause() }
            override fun onStop() { if (player === p) p.pause() }
        }, main)
        s.isActive = true
    }

    private fun publish(p: ExoPlayer, failed: Boolean = false) {
        val size = p.videoSize
        val playing = p.playWhenReady && p.playbackState != Player.STATE_ENDED && !failed

        val state = mapOf<String,Any>("id" to generation, "playing" to playing,
            "width" to size.width, "height" to size.height, "failed" to failed,
            "buffering" to (p.playbackState == Player.STATE_BUFFERING))
        if (state == lastState) return
        lastState = state
        if (p.playbackState == Player.STATE_READY && retries > 0) {
            main.postDelayed({ if (player === p && p.playbackState == Player.STATE_READY) retries = 0 }, 30000L)
        }
        if (playing != foreground) {
            foreground = playing
            if (playing) {
                session?.let { s ->
                    LivePlaybackNotice.show(
                        context = context,
                        token = s.sessionToken,
                        title = title,
                        subtitle = if (listen) "라이브 듣기 중" else "라이브 재생 중",
                        playing = true,
                        allowSeek = false,
                        onAction = { action ->
                            main.post {
                                if (player !== p) return@post
                                when (action) {
                                    LivePlaybackNotice.ACTION_PLAY -> p.play()
                                    LivePlaybackNotice.ACTION_PAUSE, LivePlaybackNotice.ACTION_STOP -> p.pause()
                                }
                            }
                        },
                    )
                }
            } else LivePlaybackNotice.hide(context, session?.sessionToken)
        }
        session?.setPlaybackState(PlaybackState.Builder().setActions(PlaybackState.ACTION_PLAY or
            PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_STOP)
            .setState(if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                PlaybackState.PLAYBACK_POSITION_UNKNOWN,1f).build())
        channel.invokeMethod("state",state)
    }

    private fun close() {
        waiting?.error("unavailable","기본 플레이어로 전환합니다.",null)
        waiting = null
        main.removeCallbacksAndMessages(null)
        val old = player
        player = null
        if (foreground) LivePlaybackNotice.hide(context, session?.sessionToken)
        foreground = false
        session?.release()
        session = null
        old?.release()
        texture?.release()
        texture = null
        retries = 0
        lastState = null
    }
    fun dispose() { channel.setMethodCallHandler(null); close() }
}

// Carries only the system controls. LiveEngine or MediaControlSession owns the player.
class LivePlaybackNotice : Service() {
    companion object {
        private const val CHANNEL = "logoson_playing"
        private const val ID = 19814
        const val ACTION_PLAY = "logoson.notice.PLAY"
        const val ACTION_PAUSE = "logoson.notice.PAUSE"
        const val ACTION_REWIND = "logoson.notice.REWIND"
        const val ACTION_FORWARD = "logoson.notice.FORWARD"
        const val ACTION_STOP = "logoson.notice.STOP"
        private val lock = Any()
        private var wanted: MediaSession.Token? = null
        private var actionHandler: ((String) -> Unit)? = null
        // True while a LivePlaybackNotice instance is running as a foreground service.
        @Volatile private var runningInForeground = false
        // True between startForegroundService() and its matching onStartCommand().
        @Volatile private var pendingStart = false
        @Volatile private var pendingIntent: Intent? = null
        @Volatile private var instance: LivePlaybackNotice? = null

        fun show(
            context: Context,
            token: MediaSession.Token,
            title: String,
            subtitle: String = "라이브 재생 중",
            playing: Boolean = true,
            allowSeek: Boolean = false,
            onAction: ((String) -> Unit)? = null,
        ) {
            if (Build.VERSION.SDK_INT < 26) return
            val intent = Intent(context, LivePlaybackNotice::class.java)
                .putExtra("token", token)
                .putExtra("title", title)
                .putExtra("subtitle", subtitle)
                .putExtra("playing", playing)
                .putExtra("allowSeek", allowSeek)
            var shouldStart = false
            var running: LivePlaybackNotice? = null
            synchronized(lock) {
                wanted = token
                actionHandler = onAction
                running = instance
                if (runningInForeground && running != null) {
                    // Already foreground: refresh in place instead of issuing another
                    // startForegroundService() that must be matched by startForeground().
                    pendingIntent = null
                } else if (pendingStart) {
                    // A startForegroundService() is already in flight; coalesce the latest extras.
                    pendingIntent = intent
                } else {
                    pendingStart = true
                    pendingIntent = intent
                    shouldStart = true
                }
            }
            if (!shouldStart) {
                val r = running
                if (runningInForeground && r != null) {
                    r.mainHandler.post { runCatching { r.refresh(intent) } }
                }
                return
            }
            runCatching { context.startForegroundService(intent) }.onFailure {
                runCatching { com.church.recordmod.AppLog.w("LiveNotice", "NOTICE_SHOW startForegroundService failed ${it.javaClass.name}: ${it.message}") }
                synchronized(lock) {
                    pendingStart = false
                    pendingIntent = null
                }
            }
        }

        fun hide(context: Context, token: MediaSession.Token? = null) {
            var running: LivePlaybackNotice? = null
            var canStopNow = false
            synchronized(lock) {
                if (token != null && wanted != null && token != wanted) return
                wanted = null
                actionHandler = null
                pendingIntent = null
                running = instance
                // Never call stopService() while a startForegroundService() is still in flight;
                // let onStartCommand() call startForeground() first and then stop cleanly.
                canStopNow = runningInForeground && !pendingStart
            }
            if (canStopNow) {
                val r = running
                if (r != null) {
                    r.mainHandler.post { r.stopGracefully() }
                } else {
                    runCatching { context.stopService(Intent(context, LivePlaybackNotice::class.java)) }.onFailure {
                        runCatching { com.church.recordmod.AppLog.w("LiveNotice", "NOTICE_HIDE stopService failed ${it.javaClass.name}: ${it.message}") }
                    }
                }
            }
        }
    }

    private fun actionIntent(action: String, requestCode: Int): PendingIntent =
        PendingIntent.getService(
            this,
            requestCode,
            Intent(this, LivePlaybackNotice::class.java).setAction(action),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )

    override fun onBind(intent: Intent?): IBinder? = null

    internal val mainHandler = Handler(Looper.getMainLooper())

    override fun onCreate() {
        super.onCreate()
        instance = this
    }

    override fun onDestroy() {
        synchronized(lock) {
            if (instance === this) {
                instance = null
                runningInForeground = false
                pendingStart = false
                pendingIntent = null
            }
        }
        super.onDestroy()
    }

    private fun ensureChannel() {
        getSystemService(NotificationManager::class.java)?.createNotificationChannel(
            NotificationChannel(CHANNEL, "미디어 재생", NotificationManager.IMPORTANCE_LOW))
    }

    private fun buildFallbackNotification(): Notification {
        ensureChannel()
        return Notification.Builder(this, CHANNEL)
            .setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle("로고스온")
            .build()
    }

    private fun callStartForeground(notification: Notification): Boolean {
        return try {
            if (Build.VERSION.SDK_INT >= 29) {
                startForeground(ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
            } else {
                startForeground(ID, notification)
            }
            true
        } catch (e: Throwable) {
            runCatching { com.church.recordmod.AppLog.w("LiveNotice", "NOTICE_START_FOREGROUND failed ${e.javaClass.name}: ${e.message}") }
            false
        }
    }

    internal fun stopGracefully() {
        synchronized(lock) {
            if (wanted != null || pendingStart) return
            runningInForeground = false
        }
        runCatching { stopForeground(STOP_FOREGROUND_REMOVE) }
        stopSelf()
    }

    /** Satisfies the startForegroundService() contract before the service stops itself. */
    private fun promoteThenStop(startId: Int) {
        // Always call startForeground() unconditionally before stopping so every
        // startForegroundService() delivery satisfies Android 14+/17 FGS timing rules.
        runCatching { callStartForeground(buildFallbackNotification()) }
        runCatching { stopForeground(STOP_FOREGROUND_REMOVE) }
        synchronized(lock) {
            runningInForeground = false
            pendingStart = false
        }
        stopSelf(startId)
    }

    internal fun refresh(intent: Intent) {
        if (!runningInForeground) return
        val token = intent.getParcelableExtra<MediaSession.Token>("token")
        if (token == null || token != wanted) return
        runCatching {
            getSystemService(NotificationManager::class.java)?.notify(ID, buildNotification(intent, token))
        }
    }

    @Suppress("DEPRECATION")
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (Build.VERSION.SDK_INT < 26) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        val action = intent?.action
        if (action in setOf(ACTION_PLAY, ACTION_PAUSE, ACTION_REWIND, ACTION_FORWARD, ACTION_STOP)) {
            if (wanted != null) actionHandler?.invoke(action!!)
            if (action == ACTION_STOP) {
                promoteThenStop(startId)
            } else if (!runningInForeground && wanted == null) {
                promoteThenStop(startId)
            }
            return START_NOT_STICKY
        }
        val effectiveIntent: Intent?
        val currentWanted: MediaSession.Token?
        synchronized(lock) {
            pendingStart = false
            effectiveIntent = pendingIntent ?: intent
            pendingIntent = null
            currentWanted = wanted
        }
        val token = effectiveIntent?.getParcelableExtra<MediaSession.Token>("token")
        if (effectiveIntent == null || token == null || token != currentWanted) {
            // The notice was hidden (e.g. playback ended) before this start was delivered.
            // Still call startForeground() first so Android never raises
            // ForegroundServiceDidNotStartInTimeException.
            promoteThenStop(startId)
            return START_NOT_STICKY
        }
        ensureChannel()
        val ok = callStartForeground(buildNotification(effectiveIntent, token))
        if (ok) {
            synchronized(lock) { runningInForeground = true }
            if (wanted == null) {
                stopGracefully()
            }
        } else {
            runCatching { com.church.recordmod.AppLog.w("LiveNotice", "NOTICE_START_COMMAND startForeground failed; stopping notice") }
            promoteThenStop(startId)
        }
        return START_NOT_STICKY
    }

    @Suppress("DEPRECATION")
    private fun buildNotification(intent: Intent, token: MediaSession.Token): Notification {
            val open = PendingIntent.getActivity(this, ID, Intent(this, MainActivity::class.java)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra("logoson_route", "player"), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            val playing = intent.getBooleanExtra("playing", true)
            val allowSeek = intent.getBooleanExtra("allowSeek", false)
            val subtitle = intent.getStringExtra("subtitle") ?: "라이브 재생 중"
            val builder = Notification.Builder(this, CHANNEL)
                .setContentTitle(intent.getStringExtra("title"))
                .setContentText(subtitle)
                .setSmallIcon(android.R.drawable.ic_media_play)
                .setContentIntent(open)
                .setOnlyAlertOnce(true)
                .setOngoing(true)
            val compactIndices = mutableListOf<Int>()
            var idx = 0
            if (allowSeek) {
                builder.addAction(Notification.Action.Builder(
                    android.R.drawable.ic_media_rew, "10초 뒤로", actionIntent(ACTION_REWIND, 19821)).build())
                compactIndices.add(idx++)
            }
            if (playing) {
                builder.addAction(Notification.Action.Builder(
                    android.R.drawable.ic_media_pause, "일시정지", actionIntent(ACTION_PAUSE, 19822)).build())
            } else {
                builder.addAction(Notification.Action.Builder(
                    android.R.drawable.ic_media_play, "재생", actionIntent(ACTION_PLAY, 19823)).build())
            }
            compactIndices.add(idx++)
            if (allowSeek) {
                builder.addAction(Notification.Action.Builder(
                    android.R.drawable.ic_media_ff, "10초 앞으로", actionIntent(ACTION_FORWARD, 19824)).build())
                compactIndices.add(idx++)
            } else {
                builder.addAction(Notification.Action.Builder(
                    android.R.drawable.ic_menu_close_clear_cancel, "중지", actionIntent(ACTION_STOP, 19825)).build())
            }
            val style = Notification.MediaStyle().setMediaSession(token)
            if (compactIndices.isNotEmpty()) {
                style.setShowActionsInCompactView(*compactIndices.take(3).toIntArray())
            }
            builder.setStyle(style)
            return builder.build()
    }
}
