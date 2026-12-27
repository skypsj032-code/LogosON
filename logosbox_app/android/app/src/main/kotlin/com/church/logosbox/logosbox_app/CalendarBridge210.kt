package com.church.logosbox.logosbox_app

import android.app.Activity
import android.content.Intent
import android.provider.CalendarContract
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 5.26.210: opens the device calendar app with a worship event pre-filled.
 * ACTION_INSERT on CalendarContract.Events needs no calendar permission.
 */
object CalendarBridge210 {
    const val CHANNEL = "logoson/calendar210"

    fun handle(activity: Activity, call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "insertEvent") {
            result.notImplemented()
            return
        }
        try {
            val title = call.argument<String>("title")?.trim().orEmpty().ifEmpty { "예배" }
            val location = call.argument<String>("location")?.trim().orEmpty()
            val description = call.argument<String>("description")?.trim().orEmpty()
            val begin = call.argument<Number>("beginMs")?.toLong() ?: 0L
            val end = call.argument<Number>("endMs")?.toLong() ?: 0L
            val intent = Intent(Intent.ACTION_INSERT).setData(CalendarContract.Events.CONTENT_URI)
            intent.putExtra(CalendarContract.Events.TITLE, title)
            if (location.isNotEmpty()) intent.putExtra(CalendarContract.Events.EVENT_LOCATION, location)
            if (description.isNotEmpty()) intent.putExtra(CalendarContract.Events.DESCRIPTION, description)
            if (begin > 0L) {
                intent.putExtra(CalendarContract.EXTRA_EVENT_BEGIN_TIME, begin)
                intent.putExtra(
                    CalendarContract.EXTRA_EVENT_END_TIME,
                    if (end > begin) end else begin + 60L * 60L * 1000L,
                )
            }
            activity.startActivity(intent)
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }
}
