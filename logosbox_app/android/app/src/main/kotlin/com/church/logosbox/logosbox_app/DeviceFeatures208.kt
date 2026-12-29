package com.church.logosbox.logosbox_app

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.speech.RecognitionListener
import android.speech.RecognizerIntent
import android.speech.SpeechRecognizer
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest
import kotlin.math.sqrt

/**
 * 5.26.208: native side of the in-app updater (Direct flavor only), anonymous bug
 * report device info + shake detection, network type / change events, and the
 * built-in Korean short-form speech recognizer (no API key).
 */
class DeviceFeatures208(
    private val activity: Activity,
    private val channel: MethodChannel,
) : SensorEventListener {
    private val main = Handler(Looper.getMainLooper())

    // ---- distribution flavor -------------------------------------------------
    fun distribution(): String =
        if (activity.packageName == PLAY_STORE_PACKAGE) "playstore" else "direct"

    private val isDirect: Boolean get() = distribution() == "direct"

    // ---- SHA-256 -------------------------------------------------------------
    fun sha256File(path: String): String? = try {
        val digest = MessageDigest.getInstance("SHA-256")
        File(path).inputStream().use { input ->
            val buf = ByteArray(64 * 1024)
            while (true) {
                val n = input.read(buf)
                if (n < 0) break
                digest.update(buf, 0, n)
            }
        }
        digest.digest().joinToString("") { "%02x".format(it) }
    } catch (_: Exception) {
        null
    }

    fun cacheDirPath(): String = activity.cacheDir.absolutePath

    // ---- APK install (Direct flavor only) ------------------------------------
    /** Only files inside the app cache may be installed. */
    private fun safeCacheFile(path: String): File? = try {
        val file = File(path).canonicalFile
        val cache = activity.cacheDir.canonicalFile
        if (file.isFile && file.path.startsWith(cache.path + File.separator)) file else null
    } catch (_: Exception) {
        null
    }

    fun canInstallPackages(): Boolean {
        if (!isDirect) return false
        return if (Build.VERSION.SDK_INT >= 26) activity.packageManager.canRequestPackageInstalls() else true
    }

    fun openInstallPermissionSettings(): Boolean {
        if (!isDirect || Build.VERSION.SDK_INT < 26) return false
        return try {
            activity.startActivity(
                Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + activity.packageName))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            )
            true
        } catch (_: Exception) {
            false
        }
    }

    /** Returns "started", "permission", "unavailable" or "blocked" (Play Store flavor). */
    fun installApkFile(path: String): String {
        if (!isDirect) return "blocked"
        val file = safeCacheFile(path) ?: return "unavailable"
        if (!canInstallPackages()) return "permission"
        return try {
            val uri = FileProvider.getUriForFile(activity, activity.packageName + ".fileprovider", file)
            val intent = Intent(Intent.ACTION_VIEW)
                .setDataAndType(uri, "application/vnd.android.package-archive")
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
            activity.startActivity(intent)
            "started"
        } catch (_: Exception) {
            "unavailable"
        }
    }

    // ---- network -------------------------------------------------------------
    private var networkCallback: ConnectivityManager.NetworkCallback? = null
    private var lastNetworkType: String? = null

    private fun connectivity(): ConnectivityManager? =
        activity.getSystemService(Context.CONNECTIVITY_SERVICE) as? ConnectivityManager

    fun networkType(): String {
        val cm = connectivity() ?: return "unknown"
        return try {
            val network = cm.activeNetwork ?: return "none"
            val caps = cm.getNetworkCapabilities(network) ?: return "unknown"
            when {
                !caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET) -> "none"
                caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) ||
                    caps.hasTransport(NetworkCapabilities.TRANSPORT_ETHERNET) -> "wifi"
                caps.hasTransport(NetworkCapabilities.TRANSPORT_CELLULAR) -> "cellular"
                else -> "unknown"
            }
        } catch (_: Exception) {
            "unknown"
        }
    }

    fun startNetworkWatch() {
        if (networkCallback != null) return
        val cm = connectivity() ?: return
        lastNetworkType = networkType()
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) = emit()
            override fun onLost(network: Network) = emit()
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = emit()
        }
        try {
            cm.registerDefaultNetworkCallback(cb)
            networkCallback = cb
        } catch (_: Exception) {
        }
    }

    private fun emit() {
        main.postDelayed({
            val now = networkType()
            val prev = lastNetworkType
            if (now == prev) return@postDelayed
            lastNetworkType = now
            channel.invokeMethod("networkChanged", mapOf("from" to (prev ?: "none"), "to" to now))
        }, 400L)
    }

    fun stopNetworkWatch() {
        val cb = networkCallback ?: return
        networkCallback = null
        runCatching { connectivity()?.unregisterNetworkCallback(cb) }
    }

    // ---- device info (anonymous diagnostics) ---------------------------------
    fun deviceInfo(): Map<String, Any> {
        val info = runCatching { activity.packageManager.getPackageInfo(activity.packageName, 0) }.getOrNull()
        val code = if (info == null) 0L else if (Build.VERSION.SDK_INT >= 28) info.longVersionCode
            else @Suppress("DEPRECATION") info.versionCode.toLong()
        return mapOf(
            "sdkInt" to Build.VERSION.SDK_INT,
            "androidRelease" to (Build.VERSION.RELEASE ?: ""),
            "manufacturer" to (Build.MANUFACTURER ?: ""),
            "model" to (Build.MODEL ?: ""),
            "packageName" to activity.packageName,
            "distribution" to distribution(),
            "versionName" to (info?.versionName ?: ""),
            "versionCode" to code,
        )
    }

    // ---- shake detection -----------------------------------------------------
    private var shakeEnabled = false
    private var resumed = false
    private var lastShakeMs = 0L
    private var shakeCount = 0
    private var firstShakeMs = 0L

    fun setShakeEnabled(enabled: Boolean) {
        shakeEnabled = enabled
        updateSensor()
    }

    fun onResume() {
        resumed = true
        updateSensor()
    }

    fun onPause() {
        resumed = false
        updateSensor()
    }

    private fun updateSensor() {
        val sm = activity.getSystemService(Context.SENSOR_SERVICE) as? SensorManager ?: return
        if (shakeEnabled && resumed) {
            val sensor = sm.getDefaultSensor(Sensor.TYPE_ACCELEROMETER) ?: return
            sm.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI)
        } else {
            sm.unregisterListener(this)
        }
    }

    override fun onSensorChanged(event: SensorEvent) {
        if (event.sensor.type != Sensor.TYPE_ACCELEROMETER) return
        val g = sqrt(
            event.values[0] * event.values[0] +
                event.values[1] * event.values[1] +
                event.values[2] * event.values[2],
        ) / SensorManager.GRAVITY_EARTH
        if (g < 2.7f) return
        val now = System.currentTimeMillis()
        if (now - lastShakeMs < 250L) return
        lastShakeMs = now
        if (now - firstShakeMs > 1500L) {
            firstShakeMs = now
            shakeCount = 0
        }
        shakeCount++
        if (shakeCount >= 3) {
            shakeCount = 0
            firstShakeMs = 0L
            channel.invokeMethod("shakeDetected", null)
        }
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    // ---- local short-form speech recognition ---------------------------------
    private var recognizer: SpeechRecognizer? = null
    private var sttActive = false
    private var micPermissionPending: MethodChannel.Result? = null

    fun hasMicPermission(): Boolean =
        activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED

    fun requestMicPermission(result: MethodChannel.Result) {
        if (hasMicPermission()) {
            result.success(true)
            return
        }
        if (micPermissionPending != null) {
            result.success(false)
            return
        }
        micPermissionPending = result
        try {
            activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), MIC_PERM_REQUEST)
        } catch (_: Exception) {
            micPermissionPending = null
            result.success(false)
        }
    }

    fun onRequestPermissionsResult(requestCode: Int) {
        if (requestCode != MIC_PERM_REQUEST) return
        val reply = micPermissionPending ?: return
        micPermissionPending = null
        reply.success(hasMicPermission())
    }

    private fun sendStt(method: String, args: Any?) {
        main.post { channel.invokeMethod(method, args) }
    }

    /** Returns "started", "permission", or "unavailable". */
    fun startLocalShortStt(): String {
        if (!hasMicPermission()) return "permission"
        if (!SpeechRecognizer.isRecognitionAvailable(activity)) return "unavailable"
        stopRecognizer()
        return try {
            val r = SpeechRecognizer.createSpeechRecognizer(activity)
            recognizer = r
            sttActive = true
            r.setRecognitionListener(object : RecognitionListener {
                override fun onReadyForSpeech(params: Bundle?) {}
                override fun onBeginningOfSpeech() {}
                override fun onRmsChanged(rmsdB: Float) {}
                override fun onBufferReceived(buffer: ByteArray?) {}
                override fun onEndOfSpeech() {}
                override fun onPartialResults(partialResults: Bundle?) {
                    val text = partialResults
                        ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.firstOrNull().orEmpty()
                    if (text.isNotBlank()) sendStt("localSttPartial", text)
                }

                override fun onResults(results: Bundle?) {
                    val text = results
                        ?.getStringArrayList(SpeechRecognizer.RESULTS_RECOGNITION)
                        ?.firstOrNull().orEmpty()
                    sendStt("localSttFinal", text)
                    // Keep listening for the 1–3 minute note until Dart stops it.
                    if (sttActive) main.postDelayed({ if (sttActive) restartListening() }, 250L)
                }

                override fun onError(error: Int) {
                    when (error) {
                        SpeechRecognizer.ERROR_NO_MATCH,
                        SpeechRecognizer.ERROR_SPEECH_TIMEOUT,
                        -> if (sttActive) main.postDelayed({ if (sttActive) restartListening() }, 300L)
                        SpeechRecognizer.ERROR_INSUFFICIENT_PERMISSIONS -> {
                            sttActive = false
                            sendStt("localSttError", "permission")
                        }
                        else -> {
                            sttActive = false
                            sendStt("localSttError", "error_$error")
                        }
                    }
                }

                override fun onEvent(eventType: Int, params: Bundle?) {}
            })
            restartListening()
            "started"
        } catch (_: Exception) {
            sttActive = false
            "unavailable"
        }
    }

    private fun restartListening() {
        val r = recognizer ?: return
        val intent = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
            .putExtra(RecognizerIntent.EXTRA_LANGUAGE, "ko-KR")
            .putExtra(RecognizerIntent.EXTRA_PARTIAL_RESULTS, true)
            .putExtra(RecognizerIntent.EXTRA_MAX_RESULTS, 1)
        runCatching { r.startListening(intent) }
    }

    fun stopLocalShortStt() {
        sttActive = false
        runCatching { recognizer?.stopListening() }
        main.postDelayed({ if (!sttActive) stopRecognizer() }, 1500L)
    }

    private fun stopRecognizer() {
        val r = recognizer ?: return
        recognizer = null
        runCatching { r.cancel() }
        runCatching { r.destroy() }
    }

    fun dispose() {
        sttActive = false
        stopRecognizer()
        stopNetworkWatch()
        shakeEnabled = false
        updateSensor()
        micPermissionPending?.success(false)
        micPermissionPending = null
    }

    companion object {
        const val PLAY_STORE_PACKAGE = "app.logoson.player"
        const val MIC_PERM_REQUEST = 5208
    }
}
