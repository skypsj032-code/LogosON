package com.church.logosbox.logosbox_app

import android.app.PictureInPictureParams
import com.church.recordmod.PhoneFeatures
import android.content.pm.PackageManager
import android.content.pm.ActivityInfo
import android.os.Build
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private var beforePlayer: Int? = null

    private fun orientPlayer(mode: String?) {
        if (mode == "leave") {
            val prior = beforePlayer
            beforePlayer = null
            restoreBrightness()
            if (prior != null && requestedOrientation != prior) requestedOrientation = prior
            return
        }
        if (mode != "inline" && mode != "full") return
        if (resources.configuration.smallestScreenWidthDp >= 600 || isInMultiWindowMode) return
        if (beforePlayer == null) beforePlayer = requestedOrientation
        val target = if (mode == "full") ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            else ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        if (requestedOrientation != target) requestedOrientation = target
    }

    private var previousBrightness: Float? = null
    private fun restoreBrightness() {
        val original = previousBrightness ?: return
        val params = window.attributes
        params.screenBrightness = original
        window.attributes = params
        previousBrightness = null
    }

    private fun supportsPip(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        WatchLink.channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "logoson/watch")
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL_NAME,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "playerOrientation" -> {
                    try {
                        orientPlayer(call.argument<String>("mode"))
                        result.success(null)
                    } catch (_: IllegalStateException) {
                        result.error("orientation", "화면 방향을 변경할 수 없어요.", null)
                    }
                }
                "videoBrightness" -> {
                    val step = call.argument<Number>("step")?.toFloat()
                    if (step == null) {
                        restoreBrightness()
                        result.success(null)
                    } else {
                        val params = window.attributes
                        if (previousBrightness == null) previousBrightness = params.screenBrightness
                        val base = if (params.screenBrightness < 0f)
                            android.provider.Settings.System.getInt(contentResolver,
                                android.provider.Settings.System.SCREEN_BRIGHTNESS,128) / 255f
                            else params.screenBrightness
                        params.screenBrightness = (base + step).coerceIn(0.03f,1f)
                        window.attributes = params
                        result.success((params.screenBrightness * 100).toInt())
                    }
                }
                "phoneResume" -> {
                    val key = com.church.recordmod.SermonPlaybackResume.key(
                        call.argument<String>("seq"),call.argument<String>("alternate"),
                        call.argument<String>("url"),call.argument<String>("date"))
                    result.success(com.church.recordmod.SermonPlaybackResume.read(this,key))
                }
                "oldPhoneOptions" -> {
                    val prefs = com.church.recordmod.AppSettings.prefs(this)
                    val rows = mutableMapOf<String, Any>()
                    runCatching { prefs.getString("home_cards", null) }.getOrNull()?.let {
                        rows["cards"] = com.church.recordmod.HomeTransfer.cards(it)
                    }
                    runCatching {
                        val arr = org.json.JSONArray(prefs.getString("video_search_history", "[]") ?: "[]")
                        rows["history"] = (0 until arr.length()).mapNotNull { arr.opt(it) as? String }
                            .filter { it.isNotBlank() }.distinct().take(30)
                    }
                    result.success(rows)
                }
                "phonePage" -> {
                    try {
                        PhoneFeatures.open(this, call.arguments as Map<*,*>)
                        result.success(true)
                    } catch (_: Exception) { result.error("open_failed","화면을 열 수 없어요.",null) }
                }
                "queueDownload" -> {
                    val app = applicationContext
                    queries.execute {
                        try { result.success(PhoneFeatures.download(app, call.arguments as Map<*,*>)) }
                        catch (_: Exception) { result.error("queue_failed","저장을 시작하지 못했어요.",null) }
                    }
                }
                "liveAlarm" -> result.success(
                    if (Build.VERSION.SDK_INT < 26) mapOf("status" to "error")
                    else try { LiveAlarm.command(this, call) }
                    catch (_: Exception) { mapOf("status" to "error") }
                )
                "scheduleList" -> result.success(LiveAlarm.list(this))
                "downloadMedia", "audioPeaks", "trimAudio" -> {
                    val app = applicationContext
                    mediaJobs.execute {
                        try {
                            check(Build.VERSION.SDK_INT >= 29)
                            val title = call.argument<String>("title") ?: ""
                            if (call.method == "downloadMedia")
                                result.success(MediaTools.download(app,call.argument<String>("url") ?: "",title))
                            else result.success(MediaTools.audio(app,call.argument<String>("uri") ?: "",title,
                                call.argument<Number>("start")?.toLong(),call.argument<Number>("end")?.toLong()))
                        } catch (_: Exception) { result.error("media_error","Could not process media",null) }
                    }
                }
                "getCapabilities" -> {
                    result.success(
                        mapOf(
                            "platform" to "android",
                            "sdkInt" to Build.VERSION.SDK_INT,
                            "supportsPip" to supportsPip(),
                            "supportsBackgroundRecording" to (Build.VERSION.SDK_INT >= 29),
                            "supportsWearSync" to (Build.VERSION.SDK_INT >= 29),
                            "engineStage" to "phase2",
                        ),
                    )
                }

                "enterPip" -> {
                    val entered = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                        supportsPip() && !isFinishing && !isDestroyed
                    ) {
                        try {
                            val params = PictureInPictureParams.Builder()
                                .setAspectRatio(Rational(16, 9))
                                .build()
                            isInPictureInPictureMode || enterPictureInPictureMode(params)
                        } catch (_: IllegalStateException) {
                            false
                        } catch (_: SecurityException) {
                            false
                        }
                    } else {
                        false
                    }
                    result.success(entered)
                }

                "listRecordings" -> {
                    val app = applicationContext
                    queries.execute {
                        try { result.success(SavedMedia.list(app)) }
                        catch (_: Exception) { result.error("recordings_unavailable", "Could not read saved media", null) }
                    }
                }

                "liveCaptureStatus" -> {
                    val source = CaptureSource.parse(call.argument<String>("source"))
                    if (source == null || Build.VERSION.SDK_INT < 29) result.success(mapOf("state" to "unsupported"))
                    else {
                        val app = applicationContext
                        queries.execute { result.success(LiveCaptureService.status(app, source)) }
                    }
                }

                "liveCaptureCommand" -> {
                    val source = CaptureSource.parse(call.argument<String>("source"))
                    val command = call.argument<String>("command")
                    val reply = if (source == null || command == null || Build.VERSION.SDK_INT < 29 || isFinishing || isDestroyed) "failed"
                    else try { LiveCaptureService.command(this, source, command, call.argument<String>("kind")) }
                    catch (_: Exception) { "failed" }
                    result.success(reply)
                }

                else -> result.notImplemented()
            }
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        orientPlayer("leave")
        WatchLink.channel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private companion object {
        val mediaJobs = Executors.newSingleThreadExecutor()
        val queries = Executors.newSingleThreadExecutor()
        const val CHANNEL_NAME = "com.church.logosbox/native_engine"
    }
}
