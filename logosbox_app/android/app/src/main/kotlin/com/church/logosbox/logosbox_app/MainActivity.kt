package com.church.logosbox.logosbox_app

import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.os.Build
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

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
                    result.success(emptyList<Map<String, Any>>())
                }

                else -> result.notImplemented()
            }
        }
    }

    private companion object {
        const val CHANNEL_NAME = "com.church.logosbox/native_engine"
    }
}
