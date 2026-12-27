package com.church.logosbox.logosbox_app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Exposes system MediaSession, lockscreen, Bluetooth, and notification controls
 * for Flutter-owned playback (VOD, replay, saved media, and live fallback).
 * LiveEngine keeps sole ownership when its native ExoPlayer session is active.
 */
internal class MediaControlSession(
    private val context: android.content.Context,
    engine: FlutterEngine,
    private val isLiveEngineActive: () -> Boolean,
) {
    private val channel = MethodChannel(engine.dartExecutor.binaryMessenger, "logoson/media-session")
    private val main = Handler(Looper.getMainLooper())
    private var session: MediaSession? = null
    private var currentTitle = ""
    private var currentOwner = ""
    private var isLive = false
    private var isPlaying = false
    private var durationMs = 0L
    private var positionMs = 0L
    private var speed = 1f
    private var foreground = false
    private var noticeSignature: String? = null
    private var noisyRegistered = false
    private val noisyReceiver = object : BroadcastReceiver() {
        override fun onReceive(ctx: Context?, intent: Intent?) {
            if (intent?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY && isPlaying) {
                dispatch("becomingNoisy", null)
            }
        }
    }

    private val widgetToggle213: () -> Boolean = { toggleFromWidget213() }

    init {
        WidgetPlayback213.register(widgetToggle213)
        runCatching {
            val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
            if (Build.VERSION.SDK_INT >= 33) {
                context.registerReceiver(noisyReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
            } else {
                @Suppress("DEPRECATION")
                context.registerReceiver(noisyReceiver, filter)
            }
            noisyRegistered = true
        }
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    val owner = call.argument<String>("owner").orEmpty()
                    if (owner != "saved" && isLiveEngineActive()) {
                        clear()
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    val title = call.argument<String>("title").orEmpty()
                    val playing = call.argument<Boolean>("playing") == true
                    val live = call.argument<Boolean>("isLive") == true
                    val pos = (call.argument<Number>("positionMs")?.toLong() ?: 0L).coerceAtLeast(0L)
                    val dur = (call.argument<Number>("durationMs")?.toLong() ?: 0L).coerceAtLeast(0L)
                    val rate = (call.argument<Number>("speed")?.toFloat() ?: 1f).coerceIn(0.25f, 4f)
                    update(owner, title, playing, live, pos, dur, rate)
                    result.success(null)
                }
                "clear" -> {
                    val owner = call.argument<String>("owner")
                    if (owner == null || owner == currentOwner) clear()
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun ensureSession(): MediaSession {
        session?.let { return it }
        val s = MediaSession(context, "LogosOnPlayback")
        s.setCallback(object : MediaSession.Callback() {
            override fun onPlay() = dispatch("play", null)
            override fun onPause() = dispatch("pause", null)
            override fun onStop() = dispatch("stop", null)
            override fun onRewind() = dispatch("rewind", null)
            override fun onFastForward() = dispatch("forward", null)
            override fun onSeekTo(pos: Long) = dispatch("seek", pos.coerceAtLeast(0L))
        }, main)
        s.isActive = true
        session = s
        return s
    }

    private fun dispatch(command: String, position: Long?) {
        val owner = currentOwner
        if (owner.isEmpty()) return
        val args = mutableMapOf<String, Any>("owner" to owner, "command" to command)
        if (position != null) args["positionMs"] = position
        main.post {
            if (currentOwner == owner) channel.invokeMethod("command", args)
        }
    }

    private fun update(
        owner: String,
        title: String,
        playing: Boolean,
        live: Boolean,
        pos: Long,
        dur: Long,
        rate: Float,
    ) {
        val clampedPos = if (!live && dur > 0L) pos.coerceIn(0L, dur) else pos.coerceAtLeast(0L)
        val ownerChanged = currentOwner != owner
        val metaChanged = ownerChanged || currentTitle != title || isLive != live || durationMs != dur
        currentOwner = owner
        currentTitle = title
        isLive = live
        isPlaying = playing
        positionMs = clampedPos
        durationMs = dur
        speed = rate

        runCatching {
            val s = ensureSession()
            if (metaChanged) {
                val meta = MediaMetadata.Builder().putString(MediaMetadata.METADATA_KEY_TITLE, title)
                if (!live && dur > 0L) meta.putLong(MediaMetadata.METADATA_KEY_DURATION, dur)
                s.setMetadata(meta.build())
            }
            val canSeek = !live && dur > 0L
            var actions = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
                PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_STOP
            if (canSeek) {
                actions = actions or PlaybackState.ACTION_SEEK_TO or
                    PlaybackState.ACTION_REWIND or PlaybackState.ACTION_FAST_FORWARD
            }
            val statePos = if (live) PlaybackState.PLAYBACK_POSITION_UNKNOWN else clampedPos
            s.setPlaybackState(
                PlaybackState.Builder()
                    .setActions(actions)
                    .setState(
                        if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                        statePos,
                        if (playing) rate else 0f,
                    )
                    .build(),
            )
            // 5.26.211: mirror playback state to the Android Auto session when connected.
            AutoBridge211.publish(title, playing, live, clampedPos, dur, rate)
            // 5.26.213: keep the 빠른 이어듣기 home widget in sync with playback.
            QuickPlayState213.publish(context, title, playing, live, clampedPos, dur)
            if (Build.VERSION.SDK_INT >= 26) {
                // Only (re)post the foreground notice when it is not showing yet or its
                // content changed. Re-issuing startForegroundService on every position tick
                // raced with hide() at playback end and crashed the app (FGS timeout).
                val signature = listOf(title, live, canSeek).joinToString("|")
                if (playing) {
                    if (!foreground || noticeSignature != signature) {
                    foreground = true
                    noticeSignature = signature
                    LivePlaybackNotice.show(
                        context = context,
                        token = s.sessionToken,
                        title = title,
                        subtitle = if (live) "라이브 재생 중" else "재생 중",
                        playing = true,
                        allowSeek = canSeek,
                        onAction = { action ->
                            when (action) {
                                LivePlaybackNotice.ACTION_PLAY -> dispatch("play", null)
                                LivePlaybackNotice.ACTION_PAUSE -> dispatch("pause", null)
                                LivePlaybackNotice.ACTION_REWIND -> dispatch("rewind", null)
                                LivePlaybackNotice.ACTION_FORWARD -> dispatch("forward", null)
                                LivePlaybackNotice.ACTION_STOP -> dispatch("stop", null)
                            }
                        },
                    )
                    }
                } else if (foreground) {
                    foreground = false
                    noticeSignature = null
                    LivePlaybackNotice.hide(context, s.sessionToken)
                }
            }
        }
    }

    fun clear() {
        val old = session
        session = null
        currentOwner = ""
        currentTitle = ""
        isPlaying = false
        noticeSignature = null
        if (foreground) {
            foreground = false
            runCatching { LivePlaybackNotice.hide(context, old?.sessionToken) }
        }
        AutoBridge211.publishStopped()
        // 5.26.213: playback ended -> widget falls back to the latest resume record.
        QuickPlayState213.clear(context)
        runCatching {
            old?.isActive = false
            old?.release()
        }
    }

    /** 5.26.213: widget play/pause button. True when a session handled it. */
    private fun toggleFromWidget213(): Boolean {
        if (currentOwner.isEmpty() || session == null) return false
        dispatch(if (isPlaying) "pause" else "play", null)
        return true
    }

    fun dispose() {
        WidgetPlayback213.unregister(widgetToggle213)
         if (noisyRegistered) {
            noisyRegistered = false
            runCatching { context.unregisterReceiver(noisyReceiver) }
        }
        channel.setMethodCallHandler(null)
        clear()
    }
}
