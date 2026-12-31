package com.church.logosbox.logosbox_app

import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.provider.Settings
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 5.26.211: TV 전송(Cast / Smart View) 1탭 진입.
 * Opens the system cast / screen mirroring settings without any extra permission:
 * ACTION_CAST_SETTINGS -> ACTION_WIFI_DISPLAY_SETTINGS -> general Settings.
 * Also shares the current video title and link with ACTION_SEND.
 */
object CastBridge211 {
    const val CHANNEL = "logoson/cast211"

    fun handle(activity: Activity, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "openCastSettings" -> result.success(openCastSettings(activity))
            "shareVideo" -> {
                val title = call.argument<String>("title")?.trim().orEmpty()
                val link = call.argument<String>("link")?.trim().orEmpty()
                result.success(shareVideo(activity, title, link))
            }
            else -> result.notImplemented()
        }
    }

    private fun tryStart(activity: Activity, intent: Intent): Boolean = try {
        activity.startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    } catch (_: Exception) {
        false
    }

    /** Returns which screen opened: "cast", "wifiDisplay", "settings", or "none". */
    fun openCastSettings(activity: Activity): String {
        if (tryStart(activity, Intent(Settings.ACTION_CAST_SETTINGS))) return "cast"
        @Suppress("DEPRECATION")
        if (tryStart(activity, Intent("android.settings.WIFI_DISPLAY_SETTINGS"))) return "wifiDisplay"
        if (tryStart(activity, Intent(Settings.ACTION_SETTINGS))) return "settings"
        return "none"
    }

    fun shareVideo(activity: Activity, title: String, link: String): Boolean {
        val text = com.church.recordmod.AppLog.redactLive(listOf(title, link).filter { it.isNotEmpty() }.joinToString("\n"))
        if (text.isEmpty()) return false
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text)
        if (title.isNotEmpty()) send.putExtra(Intent.EXTRA_SUBJECT, title)
        return try {
            activity.startActivity(Intent.createChooser(send, "TV로 보기 · 영상 공유"))
            true
        } catch (_: Exception) {
            false
        }
    }
}
