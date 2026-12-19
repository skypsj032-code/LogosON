package com.church.logosbox.logosbox_app

import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.os.Build
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private fun supportsPip(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            CHANNEL_NAME,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "liveAlarm" -> result.success(
                    if (Build.VERSION.SDK_INT < 29) mapOf("status" to "error")
                    else try { LiveAlarm.command(this, call) }
                    catch (_: Exception) { mapOf("status" to "error") }
                )
                "scheduledAudio" -> result.success(ScheduledAudio.command(
                    this, call.argument<String>("op") ?: "",
                    call.argument<Number>("at")?.toLong() ?: 0L,
                    call.argument<String>("title") ?: "", call.argument<String>("url") ?: ""
                ))
                "getCapabilities" -> {
                    result.success(
                        mapOf(
                            "platform" to "android",
                            "sdkInt" to Build.VERSION.SDK_INT,
                            "supportsPip" to supportsPip(),
                            "supportsBackgroundRecording" to false,
                            "supportsWearSync" to false,
                            "engineStage" to "phase1",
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

    private companion object {
        val queries = Executors.newSingleThreadExecutor()
        const val CHANNEL_NAME = "com.church.logosbox/native_engine"
    }
}
