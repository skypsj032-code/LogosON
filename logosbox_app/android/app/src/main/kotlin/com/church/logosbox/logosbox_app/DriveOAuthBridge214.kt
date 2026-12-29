package com.church.logosbox.logosbox_app

import android.content.Context
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 5.26.214 / 5.26.215: Native channel for Google Drive appDataFolder OAuth.
 *
 * Returns unconfigured (false / null) until a Google Cloud OAuth client ID is
 * provided via the `logoson_drive_oauth_client_id` string resource and token
 * acquisition is configured. Never fakes authentication.
 */
internal object DriveOAuthBridge214 {
    const val CHANNEL = "logoson/drive_backup_214"

    private fun configuredClientId(context: Context): String {
        val resId = context.resources.getIdentifier(
            "logoson_drive_oauth_client_id",
            "string",
            context.packageName,
        )
        if (resId == 0) return ""
        return runCatching { context.getString(resId).trim() }.getOrDefault("")
    }

    fun handle(context: Context, call: MethodCall, result: MethodChannel.Result) {
        val hasClientId = configuredClientId(context).isNotEmpty()
        when (call.method) {
            "isOAuthConfigured" -> result.success(hasClientId)
            "getAccessToken" -> {
                // Token exchange requires Google Sign-In / Credential Manager setup
                // matching the registered OAuth client ID and signing SHA-1.
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}
