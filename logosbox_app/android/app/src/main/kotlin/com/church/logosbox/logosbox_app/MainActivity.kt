package com.church.logosbox.logosbox_app

import android.app.PictureInPictureParams
import android.app.PendingIntent
import android.app.RemoteAction
import android.content.BroadcastReceiver
import android.content.Context
import android.content.IntentFilter
import android.graphics.drawable.Icon
import com.church.recordmod.PhoneFeatures
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ActivityInfo
import android.os.Build
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private var liveEngine: LiveEngine? = null
    private var mediaControl: MediaControlSession? = null
    private var autoChannel211: MethodChannel? = null
    private var pipBridge: MethodChannel? = null
    private var deepLinkChannel: MethodChannel? = null
    private var pendingRoute: Map<String, String>? = null
    private var videoPlaying = false
    private var pipVisible = false
    // 5.26.203: PiP RemoteActions restored from the Java player (재생·일시정지 · 듣기 모드 · 재생 종료).
    private var pipMediaPlaying = true
    private var pipActionReceiver: BroadcastReceiver? = null
    private var pipKeepAudioOnExit = false
    private var pendingPipExit: Runnable? = null
    private var pendingPipExitKind: Runnable? = null

    // 5.26.183: pending JSON backup save / open requests (system document picker).
    private var pendingBackupSave: MethodChannel.Result? = null
    private var pendingBackupSaveContent: String? = null
    private var pendingBackupPick: MethodChannel.Result? = null
    // 5.26.189: pending text/markdown export request (SAF ACTION_CREATE_DOCUMENT).
    private var pendingTextSave: MethodChannel.Result? = null
    private var pendingTextSaveContent: String? = null
    private var pendingNotificationPermission: MethodChannel.Result? = null
    // 5.26.200: pending 보관함 legacy media permission / SAF import requests.
    private var pendingLegacyMediaPermission: MethodChannel.Result? = null
    private var pendingSavedMediaImport: MethodChannel.Result? = null
    private var pendingSavedMediaImportFolder = false
    // 5.26.208: updater (Direct only) · network events · shake report · local short STT.
    private var features208: DeviceFeatures208? = null

    private fun extractRoute(intent: Intent?): Map<String, String>? {
        if (intent == null) return null
        // 5.26.210: logoson://playlist?d=... opens the shared-playlist preview.
        val data = intent.data
        if (data != null && data.scheme == "logoson" && data.host == "playlist") {
            intent.data = null
            return mapOf("tab" to "more", "screen" to "playlistImport", "link" to data.toString())
        }
        var tab = intent.getStringExtra("open_tab")?.trim().orEmpty()
        var screen = intent.getStringExtra("open_screen")?.trim().orEmpty()
        // Clean notification route (live / library / player / schedule) wins over legacy extras.
        when (intent.getStringExtra("logoson_route")?.trim()?.lowercase()) {
            "home" -> { tab = "home"; screen = "" }
            "live" -> { tab = "live"; screen = "" }
            "library" -> { tab = "library"; screen = "" }
            "more" -> { tab = "more"; screen = "" }
            "player" -> { tab = ""; screen = "player" }
            // 5.26.213: quick-play widget -> continue listening / player screen.
            "widget_resume" -> { tab = ""; screen = "widgetResume" }
            "widget_toggle" -> { tab = ""; screen = "widgetToggle" }
            "schedule", "schedules" -> { tab = "library"; screen = "schedules" }
            "notebook" -> { tab = "more"; screen = "notebook" }
        }
        intent.removeExtra("logoson_route")
        if (tab.isEmpty() && screen.isEmpty()) return null
        val map = mutableMapOf<String, String>()
        if (tab.isNotEmpty()) map["tab"] = tab
        if (screen.isNotEmpty()) map["screen"] = screen
        // 5.26.205: single new 교우소식 / 교회주보 post -> open its article.
        val seq = intent.getStringExtra("open_seq")?.trim().orEmpty()
        if (seq.isNotEmpty() && (screen == "news" || screen == "bulletins")) {
            map["seq"] = seq
            map["title"] = intent.getStringExtra("open_title")?.trim().orEmpty()
        }
        intent.removeExtra("open_seq")
        intent.removeExtra("open_title")
        intent.removeExtra("open_tab")
        intent.removeExtra("open_screen")
        return map
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == NOTIF_PERM_REQUEST) {
            val reply = pendingNotificationPermission ?: return
            pendingNotificationPermission = null
            val granted = grantResults.isNotEmpty() && grantResults[0] == android.content.pm.PackageManager.PERMISSION_GRANTED
            reply.success(granted)
        }
        if (requestCode == LEGACY_MEDIA_PERM_REQUEST) {
            val reply = pendingLegacyMediaPermission ?: return
            pendingLegacyMediaPermission = null
            reply.success(SavedMedia.hasLegacyMediaPermission(this))
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == BACKUP_SAVE_REQUEST) {
            val reply = pendingBackupSave ?: return
            val content = pendingBackupSaveContent
            pendingBackupSave = null
            pendingBackupSaveContent = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null || content == null) {
                reply.success("cancelled")
                return
            }
            reply.success(try {
                contentResolver.openOutputStream(uri, "wt")?.use { out ->
                    out.write(content.toByteArray(Charsets.UTF_8))
                } ?: throw java.io.IOException("no stream")
                "saved"
            } catch (_: Exception) { "unavailable" })
            return
        }
        if (requestCode == TEXT_SAVE_REQUEST) {
            val reply = pendingTextSave ?: return
            val content = pendingTextSaveContent
            pendingTextSave = null
            pendingTextSaveContent = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null || content == null) {
                reply.success("cancelled")
                return
            }
            reply.success(try {
                contentResolver.openOutputStream(uri, "wt")?.use { out ->
                    out.write(content.toByteArray(Charsets.UTF_8))
                } ?: throw java.io.IOException("no stream")
                "saved"
            } catch (_: Exception) { "unavailable" })
            return
        }
        if (requestCode == SAVED_MEDIA_IMPORT_REQUEST) {
            val reply = pendingSavedMediaImport ?: return
            pendingSavedMediaImport = null
            if (resultCode != RESULT_OK || data == null) {
                reply.success(mapOf("status" to "cancelled", "added" to 0))
                return
            }
            val uris = mutableListOf<android.net.Uri>()
            val folder = pendingSavedMediaImportFolder
            pendingSavedMediaImportFolder = false
            data.data?.let { uris.add(it) }
            data.clipData?.let { clip ->
                for (i in 0 until clip.itemCount) clip.getItemAt(i).uri?.let { if (it !in uris) uris.add(it) }
            }
            val app = applicationContext
            queries.execute {
                val added = runCatching {
                    if (folder && uris.isNotEmpty()) SavedMedia.addImported(app, SavedMedia.treeMedia(app, uris[0]))
                    else SavedMedia.addImported(app, uris)
                }.getOrDefault(0)
                runOnUiThread { reply.success(mapOf("status" to "imported", "added" to added)) }
            }
            return
        }
        if (requestCode == BACKUP_PICK_REQUEST) {
            val reply = pendingBackupPick ?: return
            pendingBackupPick = null
            val uri = data?.data
            if (resultCode != RESULT_OK || uri == null) {
                reply.success(mapOf("status" to "cancelled"))
                return
            }
            reply.success(try {
                val bytes = contentResolver.openInputStream(uri)?.use { input ->
                    val out = java.io.ByteArrayOutputStream()
                    val buf = ByteArray(8192)
                    while (true) {
                        val n = input.read(buf)
                        if (n < 0) break
                        out.write(buf, 0, n)
                        if (out.size() > BACKUP_MAX_BYTES) break
                    }
                    out.toByteArray()
                } ?: throw java.io.IOException("no stream")
                if (bytes.size > BACKUP_MAX_BYTES) mapOf("status" to "error")
                else mapOf("status" to "picked", "content" to String(bytes, Charsets.UTF_8))
            } catch (_: Exception) { mapOf("status" to "error") })
            return
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val route = extractRoute(intent) ?: return
        val ch = deepLinkChannel
        if (ch != null) {
            ch.invokeMethod("route", route)
        } else {
            pendingRoute = route
        }
    }

    @android.annotation.TargetApi(26)
    private fun pipAction(action: String, request: Int): PendingIntent {
        val intent = Intent(action).setPackage(packageName)
        val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        return PendingIntent.getBroadcast(this, request, intent, flags)
    }

    @android.annotation.TargetApi(26)
    private fun pipParams(): PictureInPictureParams {
        val builder = PictureInPictureParams.Builder().setAspectRatio(Rational(16, 9))
        if (Build.VERSION.SDK_INT >= 31) builder.setAutoEnterEnabled(videoPlaying && autoPipAllowed())
        // 5.26.203: same three actions, labels and icons as MobilePlayerActivity.pipParams().
        val playPause = if (pipMediaPlaying) {
            RemoteAction(
                Icon.createWithResource(this, android.R.drawable.ic_media_pause),
                "일시정지", "일시정지",
                pipAction(PIP_ACTION_TOGGLE, 9811),
            )
        } else {
            RemoteAction(
                Icon.createWithResource(this, android.R.drawable.ic_media_play),
                "재생", "재생",
                pipAction(PIP_ACTION_TOGGLE, 9811),
            )
        }
        val listen = RemoteAction(
            Icon.createWithResource(this, android.R.drawable.ic_lock_silent_mode_off),
            "듣기 모드", "작은 화면을 닫고 듣기 모드로 전환",
            pipAction(PIP_ACTION_LISTEN, 9814),
        )
        val stop = RemoteAction(
            Icon.createWithResource(this, android.R.drawable.ic_menu_close_clear_cancel),
            "재생 종료", "재생 종료",
            pipAction(PIP_ACTION_STOP, 9812),
        )
        builder.setActions(listOf(playPause, listen, stop))
        return builder.build()
    }

    private fun refreshPipParamsSafely() {
        if (Build.VERSION.SDK_INT >= 26 && supportsPip()) {
            runCatching { setPictureInPictureParams(pipParams()) }
        }
    }

    private fun registerPipActionReceiver() {
        if (Build.VERSION.SDK_INT < 26 || pipActionReceiver != null) return
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                val inPip = pipVisible || isInPictureInPictureMode
                if (!inPip) return
                when (intent.action) {
                    PIP_ACTION_TOGGLE -> pipBridge?.invokeMethod("action", "toggle")
                    PIP_ACTION_LISTEN -> {
                        // Leaving PiP into the background must not pause (듣기 모드 keeps audio).
                        pipKeepAudioOnExit = true
                        pipBridge?.invokeMethod("action", "listen")
                        moveTaskToBack(true)
                    }
                    PIP_ACTION_STOP -> {
                        pipKeepAudioOnExit = false
                        pipBridge?.invokeMethod("action", "stop")
                        moveTaskToBack(true)
                    }
                }
            }
        }
        val filter = IntentFilter().apply {
            addAction(PIP_ACTION_TOGGLE)
            addAction(PIP_ACTION_LISTEN)
            addAction(PIP_ACTION_STOP)
        }
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(receiver, filter)
        }
        pipActionReceiver = receiver
    }

    private fun unregisterPipActionReceiver() {
        val receiver = pipActionReceiver ?: return
        pipActionReceiver = null
        runCatching { unregisterReceiver(receiver) }
    }

    private fun enterVideoPip(): Boolean {
        if (Build.VERSION.SDK_INT < 26 || !supportsPip() || isFinishing || isDestroyed) return false
        return try {
            isInPictureInPictureMode || enterPictureInPictureMode(pipParams())
        } catch (_: RuntimeException) { false }
    }

    override fun onUserLeaveHint() {
        super.onUserLeaveHint()
        if (Build.VERSION.SDK_INT in 26..30 && videoPlaying && autoPipAllowed()) enterVideoPip()
    }

    override fun onPictureInPictureModeChanged(inPip: Boolean, config: android.content.res.Configuration) {
        super.onPictureInPictureModeChanged(inPip, config)
        val wasPip = pipVisible
        if (inPip) pipKeepAudioOnExit = false
        pipVisible = inPip
        pipBridge?.invokeMethod("visible", inPip)
        // 5.26.193: leaving PiP either expands back into the app (activity stays
        // STARTED/RESUMED) or is closed with X / dismissed (activity is CREATED
        // because onStop already ran). Tell Flutter which one happened.
        if (!inPip && wasPip && pipKeepAudioOnExit) {
            // 5.26.203: `듣기 모드` action closed PiP; keep playing, no dismissed/returned.
            pendingPipExitKind?.let { window.decorView.removeCallbacks(it) }
            pendingPipExitKind = null
        } else if (!inPip && wasPip) {
            pendingPipExitKind?.let { window.decorView.removeCallbacks(it) }
            if (!lifecycle.currentState.isAtLeast(androidx.lifecycle.Lifecycle.State.STARTED)) {
                pendingPipExitKind = null
                pipBridge?.invokeMethod("dismissed", null)
            } else {
                // Some Android versions deliver onStop just after this callback
                // when PiP is closed with X, so confirm shortly afterwards.
                val check = Runnable {
                    pendingPipExitKind = null
                    if (lifecycle.currentState.isAtLeast(androidx.lifecycle.Lifecycle.State.STARTED)) {
                        pipBridge?.invokeMethod("returned", null)
                    } else {
                        pipBridge?.invokeMethod("dismissed", null)
                    }
                }
                pendingPipExitKind = check
                window.decorView.postDelayed(check, 350L)
            }
        }
    }

    override fun onPause() {
        features208?.onPause()
        super.onPause()
    }

    override fun onStop() {
        val interactive = getSystemService(android.os.PowerManager::class.java)?.isInteractive != false
        if (pipVisible && interactive && !isChangingConfigurations && !pipKeepAudioOnExit) {
            // A screen lock can stop the PiP activity before isInteractive flips.
            val check = Runnable {
                val power = getSystemService(android.os.PowerManager::class.java)
                val keyguard = getSystemService(android.app.KeyguardManager::class.java)
                if (pipVisible && power?.isInteractive == true && keyguard?.isKeyguardLocked == false) {
                    pipBridge?.invokeMethod("stopped", null)
                }
            }
            pendingPipExit?.let { window.decorView.removeCallbacks(it) }
            pendingPipExit = check
            window.decorView.postDelayed(check, 500L)
        }
        super.onStop()
    }

    override fun onResume() {
        super.onResume()
        features208?.onResume()
        pendingPipExit?.let { window.decorView.removeCallbacks(it) }
        pendingPipExit = null
        liveEngine?.restoreVideo()
        if (Build.VERSION.SDK_INT >= 26 && pipVisible != isInPictureInPictureMode) {
            pipVisible = isInPictureInPictureMode
            pipBridge?.invokeMethod("visible", pipVisible)
        }
        if (Build.VERSION.SDK_INT >= 31 && supportsPip()) {
            runCatching { setPictureInPictureParams(pipParams()) }
        }
    }

    private var volumeBase = 0
    private var beforePlayer: Int? = null
    private var fullscreenWindowApplied = false
    private var prevStatusBarColor: Int? = null
    private var prevCutoutMode: Int? = null

    private fun applyFullscreenWindow(full: Boolean) {
        if (full) {
            if (!fullscreenWindowApplied) {
                @Suppress("DEPRECATION")
                prevStatusBarColor = window.statusBarColor
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    prevCutoutMode = window.attributes.layoutInDisplayCutoutMode
                }
                fullscreenWindowApplied = true
            }
            androidx.core.view.WindowCompat.setDecorFitsSystemWindows(window, false)
            @Suppress("DEPRECATION")
            window.statusBarColor = android.graphics.Color.TRANSPARENT
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val lp = window.attributes
                lp.layoutInDisplayCutoutMode =
                    android.view.WindowManager.LayoutParams.LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES
                window.attributes = lp
            }
        } else if (fullscreenWindowApplied) {
            fullscreenWindowApplied = false
            androidx.core.view.WindowCompat.setDecorFitsSystemWindows(window, true)
            prevStatusBarColor?.let {
                @Suppress("DEPRECATION")
                window.statusBarColor = it
            }
            prevStatusBarColor = null
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                prevCutoutMode?.let {
                    val lp = window.attributes
                    lp.layoutInDisplayCutoutMode = it
                    window.attributes = lp
                }
            }
            prevCutoutMode = null
        }
    }

    private fun orientPlayer(mode: String?) {
        if (mode == "leave") {
            applyFullscreenWindow(false)
            val prior = beforePlayer
            beforePlayer = null
            restoreBrightness()
            if (prior != null && requestedOrientation != prior) requestedOrientation = prior
            runCatching { com.church.recordmod.AppSettings.applyOrientation(this) }
            return
        }
        if (mode != "inline" && mode != "full") return
        applyFullscreenWindow(mode == "full")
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

    private fun autoPipAllowed() = com.church.recordmod.AppSettings.enabled(this, com.church.recordmod.AppSettings.PIP_HOME)

    private fun supportsPip(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    // 5.26.198: back leaves YouTube embed fullscreen before leaving the player screen.
    @Suppress("DEPRECATION")
    override fun onBackPressed() {
        if (YouTubeEmbedView.hideActiveFullscreen()) return
        super.onBackPressed()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        flutterEngine.platformViewsController.registry.registerViewFactory(
            YouTubeEmbedViewFactory.VIEW_TYPE,
            YouTubeEmbedViewFactory(this),
        )
        if (Build.VERSION.SDK_INT >= 29) liveEngine = LiveEngine(applicationContext, flutterEngine) {
            mediaControl?.clear()
        }
        mediaControl = MediaControlSession(applicationContext, flutterEngine) {
            liveEngine?.isActive == true
        }
        pipBridge = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "logoson/pip").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "videoPlaying" -> {
                        videoPlaying = call.arguments == true
                        if (Build.VERSION.SDK_INT >= 31 && supportsPip()) {
                            runCatching { setPictureInPictureParams(pipParams()) }
                        }
                        result.success(pipVisible)
                    }
                    // 5.26.203: actual play/pause state for the PiP 재생/일시정지 action icon.
                    "setPipPlaybackState" -> {
                        val playing = call.arguments == true
                        if (playing != pipMediaPlaying) {
                            pipMediaPlaying = playing
                            refreshPipParamsSafely()
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        if (Build.VERSION.SDK_INT >= 29) {
            val updates = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "logoson/saved-media")
            val emitChanged = { runOnUiThread { updates.invokeMethod("changed", null) } }
            LiveCaptureService.mediaSaved = emitChanged
            PhoneFeatures.setDownloadQueueListener(Runnable { emitChanged() })
        }
        WatchLink.channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "logoson/watch")
        // 5.26.202: 교우소식 · 교회 주보 update alerts (shared state with the background job).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "logoson/church-updates").setMethodCallHandler { call, result ->
            when (call.method) {
                "getState" -> result.success(ChurchUpdateCheck.stateMap(this))
                "setState" -> {
                    (call.arguments as? Map<*, *>)?.let { ChurchUpdateCheck.saveState(this, it) }
                    result.success(null)
                }
                "syncSchedule" -> {
                    ChurchUpdateCheck.syncSchedule(this)
                    result.success(null)
                }
                "notify" -> {
                    val kind = if (call.argument<String>("kind") == "bulletin") ChurchUpdateCheck.Kind.BULLETIN else ChurchUpdateCheck.Kind.NEWS
                    ChurchUpdateCheck.post(
                        this, kind, call.argument<String>("body").orEmpty(),
                        call.argument<String>("seq").orEmpty(), call.argument<String>("title").orEmpty(),
                    )
                    result.success(null)
                }
                "notificationsEnabled" -> result.success(ChurchUpdateCheck.notificationsEnabled(this))
                "openNotificationSettings" -> {
                    runCatching {
                        val i = if (Build.VERSION.SDK_INT >= 26) {
                            Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                .putExtra(android.provider.Settings.EXTRA_APP_PACKAGE, packageName)
                        } else {
                            Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                                .setData(android.net.Uri.parse("package:$packageName"))
                        }
                        startActivity(i)
                    }
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
        ChurchUpdateCheck.syncSchedule(this)
        pendingRoute = extractRoute(intent) ?: pendingRoute
        deepLinkChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "logoson/deep-link").also { ch ->
            ch.setMethodCallHandler { call, result ->
                if (call.method == "consumePendingRoute") {
                    val route = pendingRoute
                    pendingRoute = null
                    result.success(route)
                } else {
                    result.notImplemented()
                }
            }
        }
        // 5.26.208: events (networkChanged · shakeDetected) use their own channel.
        features208 = DeviceFeatures208(
            this,
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "logoson/features208"),
        )
        // 5.26.209: volume stabilization, vocal boost, storage check.
        // 5.26.210: 1-tap worship schedule -> device calendar (ACTION_INSERT, no permission).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CalendarBridge210.CHANNEL)
            .setMethodCallHandler { call, result -> CalendarBridge210.handle(this, call, result) }
        // 5.26.211: Android Auto browse/play bridge and TV cast settings.
        autoChannel211 = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AutoBridge211.CHANNEL)
            .also { AutoBridge211.attach(it) }
        // 5.26.213: 예배 10분 전 알림 settings.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, WorshipReminderScheduler213.CHANNEL)
            .setMethodCallHandler { call, result -> WorshipReminderScheduler213.handle(applicationContext, call, result) }
        // 5.26.214: Google Drive appDataFolder OAuth channel (honest unconfigured until client ID added).
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DriveOAuthBridge214.CHANNEL)
            .setMethodCallHandler { call, result -> DriveOAuthBridge214.handle(applicationContext, call, result) }
        // 5.26.215: Wi-Fi auto-download JobScheduler config channel.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AutoDownloadCheck215.CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "syncConfig") {
                    AutoDownloadCheck215.saveConfig(
                        applicationContext,
                        call.argument<Boolean>("enabled") == true,
                        (call.argument<Number>("maxKeep")?.toInt()) ?: 5,
                        call.argument<Boolean>("audioOnly") == true,
                        call.argument<Boolean>("autoClean") != false,
                    )
                    result.success(true)
                } else {
                    result.notImplemented()
                }
            }
        AutoDownloadCheck215.syncSchedule(this)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CastBridge211.CHANNEL)
            .setMethodCallHandler { call, result -> CastBridge211.handle(this, call, result) }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, AudioEffects209.CHANNEL)
            .setMethodCallHandler { call, result -> AudioEffects209.handle(applicationContext, call, result) }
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
                "mediaVolume" -> {
                    try {
                        val audio = getSystemService(android.media.AudioManager::class.java)
                            ?: error("No audio service")
                        val stream = android.media.AudioManager.STREAM_MUSIC
                        val max = audio.getStreamMaxVolume(stream).coerceAtLeast(1)
                        val current = audio.getStreamVolume(stream)
                        if (call.argument<Boolean>("start") == true) {
                            volumeBase = current
                        } else {
                            val fraction = call.argument<Number>("fraction")?.toDouble() ?: 0.0
                            val target = Math.round(volumeBase + fraction * max).toInt().coerceIn(0,max)
                            if (target != current && !audio.isVolumeFixed) audio.setStreamVolume(stream, target, 0)
                        }
                        result.success(audio.getStreamVolume(stream) * 100 / max)
                    } catch (_: RuntimeException) {
                        result.error("volume", "미디어 음량을 변경할 수 없어요.", null)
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
                "playbackSettings" -> {
                    val prefs = com.church.recordmod.AppSettings.prefs(this)
                    result.success(mapOf(
                        "backgroundAudio" to com.church.recordmod.AppSettings.enabled(this, com.church.recordmod.AppSettings.BACKGROUND_AUDIO),
                        "pipButton" to com.church.recordmod.AppSettings.enabled(this, com.church.recordmod.AppSettings.PIP_BUTTON),
                        "liveWait" to com.church.recordmod.AppSettings.enabled(this, com.church.recordmod.AppSettings.LIVE_WAIT),
                        "liveIntervalSec" to (com.church.recordmod.AppSettings.pollMs(this) / 1000),
                        "liveAutoRecord" to com.church.recordmod.AppSettings.autoRecord(this),
                        "orientation" to com.church.recordmod.AppSettings.orientation(this),
                        "pipHome" to com.church.recordmod.AppSettings.enabled(this, com.church.recordmod.AppSettings.PIP_HOME),
                        "wifiOnly" to com.church.recordmod.AppSettings.enabled(this, com.church.recordmod.AppSettings.WIFI_ONLY),
                        "downloadWifiOnly" to com.church.recordmod.AppSettings.enabled(this, com.church.recordmod.AppSettings.DOWNLOAD_WIFI_ONLY),
                        "videoRecord" to com.church.recordmod.AppSettings.enabled(this, com.church.recordmod.AppSettings.VIDEO_RECORD),
                        "audioRecord" to com.church.recordmod.AppSettings.enabled(this, com.church.recordmod.AppSettings.AUDIO_RECORD),
                        "scheduleEnabled" to com.church.recordmod.AppSettings.enabled(this, com.church.recordmod.AppSettings.SCHEDULE_ENABLED),
                        "notificationDetail" to com.church.recordmod.AppSettings.enabled(this, com.church.recordmod.AppSettings.NOTIFICATION_DETAIL),
                        "usageStatsSend" to com.church.recordmod.AppSettings.enabled(this, com.church.recordmod.AppSettings.USAGE_STATS_SEND),
                        "showControls" to com.church.recordmod.AppSettings.enabled(this, com.church.recordmod.AppSettings.SHOW_CONTROLS),
                        "videoFormat" to "mp4",
                        "backgroundRecord" to com.church.recordmod.AppSettings.enabled(this, com.church.recordmod.AppSettings.BACKGROUND_RECORD),
                        "hasAnyPref" to prefs.all.isNotEmpty(),
                    ))
                }
                "setPlaybackSetting" -> {
                    val key = call.argument<String>("key")
                    val prefs = com.church.recordmod.AppSettings.prefs(this)
                    val editor = prefs.edit()
                    when (key) {
                        "live_wait", "background_audio", "pip_button", "pip_home",
                        "wifi_only", "download_wifi_only", "video_record", "audio_record",
                        "schedule_enabled", "notification_detail", "usage_stats_send",
                        "show_controls", "background_record" ->
                            editor.putBoolean(key, call.argument<Boolean>("value") == true).apply()
                        "video_format" -> {
                            val raw = call.argument<String>("value")
                            if (raw !in setOf("mp4", "ts")) {
                                result.error("setting", "지원하지 않는 녹화 형식입니다.", null); return@setMethodCallHandler
                            }
                            editor.putString(key, raw).apply()
                        }
                        "live_interval" -> {
                            val raw = call.argument<String>("value")
                            if (raw !in setOf("10", "20", "30", "60", "120")) {
                                result.error("setting", "지원하지 않는 확인 간격입니다.", null); return@setMethodCallHandler
                            }
                            editor.putString(key, raw).apply()
                        }
                        "live_auto_record" -> {
                            val raw = call.argument<String>("value")
                            if (raw !in setOf("off", "audio", "video")) {
                                result.error("setting", "지원하지 않는 자동 저장 설정입니다.", null); return@setMethodCallHandler
                            }
                            editor.putString(key, raw).apply()
                        }
                        "orientation" -> {
                            val raw = call.argument<String>("value")
                            if (raw !in setOf("auto", "portrait", "landscape")) {
                                result.error("setting", "지원하지 않는 화면 방향입니다.", null); return@setMethodCallHandler
                            }
                            editor.putString(key, raw).apply()
                        }
                        else -> { result.error("setting", "지원하지 않는 설정입니다.", null); return@setMethodCallHandler }
                    }
                    result.success(true)
                }
                // 5.26.208 ------------------------------------------------------
                "getDistribution" -> result.success(features208?.distribution() ?: "direct")
                "getAppBuildInfo" -> result.success(features208?.deviceInfo())
                "getCacheDirPath" -> result.success(features208?.cacheDirPath())
                "sha256File" -> result.success(features208?.sha256File(call.argument<String>("path").orEmpty()))
                "canInstallPackages" -> result.success(features208?.canInstallPackages() ?: false)
                "openInstallPermissionSettings" -> result.success(features208?.openInstallPermissionSettings() ?: false)
                "installApkFile" -> result.success(
                    features208?.installApkFile(call.argument<String>("path").orEmpty()) ?: "unavailable",
                )
                "getNetworkType" -> result.success(features208?.networkType() ?: "unknown")
                "startNetworkWatch" -> {
                    features208?.startNetworkWatch()
                    result.success(true)
                }
                "setShakeReportEnabled" -> {
                    features208?.setShakeEnabled(call.argument<Boolean>("enabled") == true)
                    result.success(true)
                }
                // ----------------------------------------------------------------
                "getAppVersion" -> {
                    val info = runCatching { packageManager.getPackageInfo(packageName, 0) }.getOrNull()
                    result.success(info?.versionName ?: "")
                }
                "logInfo" -> {
                    val msg = com.church.recordmod.AppLog.redactLive(call.argument<String>("message").orEmpty())
                    if (msg.isNotBlank()) com.church.recordmod.AppLog.i("Flutter", msg.take(500))
                    result.success(true)
                }
                "logError" -> {
                    val msg = com.church.recordmod.AppLog.redactLive(call.argument<String>("message").orEmpty())
                    if (msg.isNotBlank()) com.church.recordmod.AppLog.e("Flutter", msg.take(2000))
                    result.success(true)
                }
                "shareAppLog" -> {
                    com.church.recordmod.AppLog.export(this) { file, _ ->
                        if (isFinishing || isDestroyed || file == null) {
                            result.success(false)
                            return@export
                        }
                        try {
                            val uri = com.church.recordmod.AppLogProvider.uri(this)
                            val send = android.content.Intent(android.content.Intent.ACTION_SEND)
                                .setType("text/plain")
                                .putExtra(android.content.Intent.EXTRA_STREAM, uri)
                                .putExtra(android.content.Intent.EXTRA_SUBJECT, "로고스박스 오류 로그")
                                .addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            send.clipData = android.content.ClipData.newRawUri("logosbox-error-log", uri)
                            val chooser = android.content.Intent.createChooser(send, "오류 로그 보내기")
                                .addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            startActivity(chooser)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                }
                "clearAppLog" -> {
                    com.church.recordmod.AppLog.clear(this) { result.success(true) }
                }
                "openSetupGuide" -> {
                    runCatching {
                        startActivity(android.content.Intent(this, com.church.recordmod.SetupGuideActivity::class.java))
                        result.success(true)
                    }.onFailure { result.success(false) }
                }
                "getLauncherIcon" -> {
                    result.success(com.church.recordmod.LauncherIconManager.selected(this))
                }
                "setLauncherIcon" -> {
                    val style = call.argument<String>("style").orEmpty()
                    result.success(com.church.recordmod.LauncherIconManager.choose(this, style))
                }
                "resetAppSettings" -> {
                    runCatching {
                        com.church.recordmod.AppSettings.prefs(this).edit().clear().apply()
                        getSharedPreferences("logos_fullscreen_player", 0).edit().clear().apply()
                        com.church.recordmod.ScheduledRecordingManager.rescheduleAll(this)
                        com.church.recordmod.ChurchQuickWidget.updateAll(this)
                        com.church.recordmod.LauncherIconManager.ensure(this)
                        com.church.recordmod.AppSettings.applyOrientation(this)
                        result.success(true)
                    }.onFailure { result.success(false) }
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
                    val args = call.arguments as Map<*,*>
                    fun launchPage() {
                        try {
                            check(!isFinishing && !isDestroyed)
                            PhoneFeatures.open(this, args)
                            result.success(true)
                        } catch (_: Exception) { result.error("open_failed","화면을 열 수 없어요.",null) }
                    }
                    if (call.argument<String>("page") in setOf("renameSaved","shareSaved","notebookSaved","openSaved")) {
                        val uri = call.argument<String>("uri")
                        queries.execute {
                            val owned = runCatching { SavedMedia.list(applicationContext).any { it["uri"] == uri } }.getOrDefault(false)
                            runOnUiThread {
                                if (owned) launchPage() else result.error("missing","보관함에 없는 파일이에요.",null)
                            }
                        }
                    } else launchPage()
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
                "backupSchedules" -> result.success(
                    try { LiveAlarm.exportForBackup(this) } catch (_: Exception) { emptyList<Map<String, Any>>() }
                )
                "restoreSchedules" -> {
                    val rows = (call.argument<List<*>>("schedules") ?: emptyList<Any>())
                        .filterIsInstance<Map<*, *>>()
                        .map { m -> m.entries.associate { it.key.toString() to it.value } }
                    result.success(try { LiveAlarm.restoreFromBackup(this, rows) } catch (_: Exception) { false })
                }
                "saveBackupFile" -> {
                    val name = call.argument<String>("name") ?: "logoson-backup.json"
                    val content = call.argument<String>("content")
                    if (content == null || pendingBackupSave != null || pendingBackupPick != null) {
                        result.success("unavailable")
                    } else {
                        try {
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                                .addCategory(Intent.CATEGORY_OPENABLE)
                                .setType("application/json")
                                .putExtra(Intent.EXTRA_TITLE, name)
                            pendingBackupSave = result
                            pendingBackupSaveContent = content
                            startActivityForResult(intent, BACKUP_SAVE_REQUEST)
                        } catch (_: Exception) {
                            pendingBackupSave = null
                            pendingBackupSaveContent = null
                            result.success("unavailable")
                        }
                    }
                }
                "pickBackupFile" -> {
                    if (pendingBackupSave != null || pendingBackupPick != null) {
                        result.success(mapOf("status" to "cancelled"))
                    } else {
                        try {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
                                .addCategory(Intent.CATEGORY_OPENABLE)
                                .setType("*/*")
                                .putExtra(Intent.EXTRA_MIME_TYPES,
                                    arrayOf("application/json", "text/plain", "application/octet-stream"))
                            pendingBackupPick = result
                            startActivityForResult(intent, BACKUP_PICK_REQUEST)
                        } catch (_: Exception) {
                            pendingBackupPick = null
                            result.success(mapOf("status" to "unavailable"))
                        }
                    }
                }
                "scheduleList" -> {
                    val current = LiveAlarm.list(this)
                    val previous = runCatching { PhoneFeatures.legacySchedules(this) }.getOrNull().orEmpty()
                    result.success((current + previous).sortedBy { it["at"] as? Long ?: Long.MAX_VALUE })
                }
                "deleteLegacySchedule" -> {
                    val id = call.argument<Number>("id")?.toInt()
                    if (id == null) {
                        result.success(false)
                    } else {
                        result.success(runCatching { PhoneFeatures.deleteLegacySchedule(this, id) }.getOrDefault(false))
                    }
                }
                "renameRecording" -> {
                    val app = applicationContext
                    val uri = call.argument<String>("uri").orEmpty()
                    val name = call.argument<String>("name").orEmpty()
                    queries.execute {
                        try {
                            val ok = Build.VERSION.SDK_INT >= 29 && SavedMedia.rename(app, uri, name)
                            if (ok) runOnUiThread {
                                flutterEngine.dartExecutor.binaryMessenger.let {
                                    MethodChannel(it, "logoson/saved-media").invokeMethod("changed", null)
                                }
                            }
                            result.success(ok)
                        } catch (_: Exception) { result.success(false) }
                    }
                }
                "deleteRecording" -> {
                    val app = applicationContext
                    val uri = call.argument<String>("uri").orEmpty()
                    queries.execute {
                        try {
                            val ok = Build.VERSION.SDK_INT >= 29 && SavedMedia.delete(app, uri)
                            if (ok) runOnUiThread {
                                flutterEngine.dartExecutor.binaryMessenger.let {
                                    MethodChannel(it, "logoson/saved-media").invokeMethod("changed", null)
                                }
                            }
                            result.success(ok)
                        } catch (_: Exception) { result.success(false) }
                    }
                }
                "probeAudioFormat" -> {
                    val app = applicationContext
                    val uri = call.argument<String>("uri").orEmpty()
                    queries.execute {
                        try {
                            check(Build.VERSION.SDK_INT >= 29)
                            result.success(MediaTools.probeFormat(app, uri))
                        } catch (_: Exception) { result.success(emptyMap<String, Any>()) }
                    }
                }
                "downloadMedia", "audioPeaks", "trimAudio" -> {
                    val app = applicationContext
                    mediaJobs.execute {
                        try {
                            check(Build.VERSION.SDK_INT >= 29)
                            val title = call.argument<String>("title") ?: ""
                            val res = if (call.method == "downloadMedia")
                                MediaTools.download(app, call.argument<String>("url") ?: "", title)
                            else MediaTools.audio(app, call.argument<String>("uri") ?: "", title,
                                call.argument<Number>("start")?.toLong(), call.argument<Number>("end")?.toLong(),
                                call.argument<Map<*, *>>("tags"))
                            if (call.method != "audioPeaks" && res == "ok") {
                                runOnUiThread {
                                    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "logoson/saved-media")
                                        .invokeMethod("changed", null)
                                }
                            }
                            result.success(res)
                        } catch (_: Exception) { result.error("media_error", "Could not process media", null) }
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

                "enterPip" -> result.success(enterVideoPip())

                "hasLegacyMediaPermission" -> {
                    result.success(Build.VERSION.SDK_INT < 29 || SavedMedia.hasLegacyMediaPermission(this))
                }
                "requestLegacyMediaPermission" -> {
                    val needed = SavedMedia.legacyPermissions().filter {
                        checkSelfPermission(it) != PackageManager.PERMISSION_GRANTED
                    }
                    if (needed.isEmpty() || isFinishing || isDestroyed) {
                        result.success(SavedMedia.hasLegacyMediaPermission(this))
                    } else if (pendingLegacyMediaPermission != null) {
                        result.success(false)
                    } else {
                        pendingLegacyMediaPermission = result
                        try {
                            requestPermissions(needed.toTypedArray(), LEGACY_MEDIA_PERM_REQUEST)
                        } catch (_: Exception) {
                            pendingLegacyMediaPermission = null
                            result.success(false)
                        }
                    }
                }
                "importSavedMedia" -> {
                    val folder = call.argument<Boolean>("folder") == true
                    if (pendingSavedMediaImport != null || isFinishing || isDestroyed) {
                        result.success(mapOf("status" to "unavailable", "added" to 0))
                    } else if (folder) {
                        try {
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                            pendingSavedMediaImport = result
                            pendingSavedMediaImportFolder = true
                            startActivityForResult(intent, SAVED_MEDIA_IMPORT_REQUEST)
                        } catch (_: Exception) {
                            pendingSavedMediaImport = null
                            result.success(mapOf("status" to "unavailable", "added" to 0))
                        }
                    } else {
                        try {
                            pendingSavedMediaImportFolder = false
                            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT)
                                .addCategory(Intent.CATEGORY_OPENABLE)
                                .setType("*/*")
                                .putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("audio/*", "video/*"))
                                .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
                            pendingSavedMediaImport = result
                            startActivityForResult(intent, SAVED_MEDIA_IMPORT_REQUEST)
                        } catch (_: Exception) {
                            pendingSavedMediaImport = null
                            result.success(mapOf("status" to "unavailable", "added" to 0))
                        }
                    }
                }
                "listRecordings" -> {
                    val app = applicationContext
                    queries.execute {
                        try { result.success(SavedMedia.list(app)) }
                        catch (_: Exception) { result.error("recordings_unavailable", "Could not read saved media", null) }
                    }
                }

                "listDownloadQueue" -> {
                    val app = applicationContext
                    queries.execute {
                        try { result.success(PhoneFeatures.downloadQueue(app)) }
                        catch (_: Exception) { result.success(emptyList<Map<String, Any>>()) }
                    }
                }

                "retryDownload" -> {
                    val id = call.argument<String>("id").orEmpty()
                    val app = applicationContext
                    queries.execute {
                        try { result.success(PhoneFeatures.retryDownload(app, id)) }
                        catch (_: Exception) { result.success("다시 시도하지 못했어요.") }
                    }
                }

                "cancelDownload" -> {
                    val id = call.argument<String>("id").orEmpty()
                    val app = applicationContext
                    queries.execute {
                        try {
                            PhoneFeatures.cancelDownload(app, id)
                            result.success(true)
                        } catch (_: Exception) { result.success(false) }
                    }
                }

                "resumeDownloads" -> {
                    val app = applicationContext
                    queries.execute {
                        try { result.success(PhoneFeatures.resumeDownloads(app)) }
                        catch (_: Exception) { result.success("다운로드를 시작하지 못했어요.") }
                    }
                }

                "liveAudioPlaylist" -> {
                    val url = call.argument<String>("url")
                    if (url == null) result.success(null)
                    else audioProbes.execute { result.success(LiveAudioPlaylist.resolve(url)) }
                }

                "captureHistory" -> result.success(getSharedPreferences("capture_history", 0).getString("rows", "[]"))
                "liveCaptureStatuses" -> {
                    val source = CaptureSource.parse(call.argument<String>("source"))
                    if (source == null || Build.VERSION.SDK_INT < 29) result.success(emptyMap<String, Any>())
                    else {
                        val app = applicationContext
                        queries.execute {
                            try {
                                result.success(listOf("audio", "video").associateWith {
                                    LiveCaptureService.status(app, source, it)
                                })
                            } catch (_: Exception) {
                                result.error("capture_status", "상태를 확인할 수 없어요.", null)
                            }
                        }
                    }
                }

                "liveCaptureStatus" -> {
                    val source = CaptureSource.parse(call.argument<String>("source"))
                    if (source == null || Build.VERSION.SDK_INT < 29) result.success(mapOf("state" to "unsupported"))
                    else {
                        val app = applicationContext
                        val kind = call.argument<String>("kind")
                        queries.execute { result.success(LiveCaptureService.status(app, source, kind)) }
                    }
                }

                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT < 33) {
                        result.success(true)
                    } else if (checkSelfPermission("android.permission.POST_NOTIFICATIONS") ==
                        android.content.pm.PackageManager.PERMISSION_GRANTED) {
                        result.success(true)
                    } else if (pendingNotificationPermission != null || isFinishing || isDestroyed) {
                        result.success(false)
                    } else {
                        pendingNotificationPermission = result
                        try {
                            requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), NOTIF_PERM_REQUEST)
                        } catch (_: Exception) {
                            pendingNotificationPermission = null
                            result.success(false)
                        }
                    }
                }

                // 5.26.202: STT progress notification.
                "showSttProgress" -> {
                    SttProgressNotice.show(
                        applicationContext,
                        call.argument<String>("title").orEmpty(),
                        call.argument<String>("stage").orEmpty(),
                        call.argument<Int>("progressPercent") ?: 0,
                        call.argument<Boolean>("indeterminate") ?: true,
                    )
                    result.success(null)
                }
                "completeSttProgress" -> {
                    SttProgressNotice.complete(
                        applicationContext,
                        call.argument<Boolean>("success") ?: true,
                        call.argument<String>("message").orEmpty(),
                    )
                    result.success(null)
                }
                "cancelSttProgress" -> {
                    SttProgressNotice.cancel(applicationContext)
                    result.success(null)
                }

                // 5.26.202: battery optimization exclusion from the app guide.
                "batteryOptimizationIgnored" -> {
                    val pm = getSystemService(android.os.PowerManager::class.java)
                    result.success(Build.VERSION.SDK_INT < 23 || pm?.isIgnoringBatteryOptimizations(packageName) == true)
                }
                "openBatteryOptimizationSettings" -> {
                    val opened = runCatching {
                        val pm = getSystemService(android.os.PowerManager::class.java)
                        if (Build.VERSION.SDK_INT >= 23 && pm?.isIgnoringBatteryOptimizations(packageName) != true) {
                            @Suppress("BatteryLife")
                            val request = Intent(android.provider.Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
                                .setData(android.net.Uri.parse("package:$packageName"))
                            try {
                                startActivity(request)
                            } catch (_: Exception) {
                                startActivity(Intent(android.provider.Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                            }
                        } else {
                            startActivity(Intent(android.provider.Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
                        }
                        true
                    }.getOrDefault(false)
                    result.success(opened)
                }

                "watchStatus" -> {
                    WatchLink.queryStatus(this) { info ->
                        runOnUiThread { result.success(info) }
                    }
                }

                "liveCaptureCommand" -> {
                    val source = CaptureSource.parse(call.argument<String>("source"))
                    val command = call.argument<String>("command")
                    if (command == "start" && Build.VERSION.SDK_INT >= 33 &&
                        checkSelfPermission("android.permission.POST_NOTIFICATIONS") !=
                            android.content.pm.PackageManager.PERMISSION_GRANTED &&
                        pendingNotificationPermission == null && !isFinishing && !isDestroyed) {
                        runCatching {
                            requestPermissions(arrayOf("android.permission.POST_NOTIFICATIONS"), NOTIF_PERM_REQUEST)
                        }
                    }
                    val reply = if (source == null || command == null || Build.VERSION.SDK_INT < 29 || isFinishing || isDestroyed) "failed"
                    else try { LiveCaptureService.command(this, source, command, call.argument<String>("kind"),
                        (call.argument<Int>("minutes") ?: 0).coerceAtLeast(0),
                        relayUrl = call.argument<String>("relayUrl")) }
                    catch (_: Exception) { "failed" }
                    result.success(reply)
                }


                // ---- 5.26.189: AI STT secure storage, chunking & note-app sharing ----
                "liveRelayGetPassword" -> result.success(SttSecretStore.getLiveRelayPassword(this))
                "liveRelaySavePassword" -> result.success(
                    SttSecretStore.saveLiveRelayPassword(this, call.argument<String>("password").orEmpty()))
                "liveRelayDeletePassword" -> {
                    val deleted = SttSecretStore.deleteLiveRelayPassword(this)
                    if (deleted) LiveCaptureService.clearRelayUrls()
                    result.success(deleted)
                }
                "hideLiveHost" -> {
                    call.argument<String>("host")?.let { com.church.recordmod.AppLog.hideLiveHost(it) }
                    call.argument<String>("text")?.let { com.church.recordmod.AppLog.hideSecret(it) }
                    result.success(true)
                }
                "saveServerCapture" -> {
                    val key = call.argument<String>("key")?.trim().orEmpty()
                    val kind = call.argument<String>("kind")?.trim()?.lowercase().orEmpty()
                    val rawTitle = call.argument<String>("title")?.trim().orEmpty()
                    val keyRegex = Regex("^rec/\\d{8}-\\d{4}(-\\d{1,2})?\\.(m4a|mp4)$")
                    if (Build.VERSION.SDK_INT < 29 || !keyRegex.matches(key) ||
                        (kind != "audio" && kind != "video") || rawTitle.isEmpty()) {
                        result.success(mapOf("status" to "error"))
                    } else {
                        val app = applicationContext
                        val safeTitle = rawTitle
                            .replace(Regex("[/\\\\:*?\"<>|\\r\\n\\t\\u0000-\\u001f]"), " ")
                            .replace(Regex("\\s+"), " ")
                            .trim()
                            .take(120)
                        if (safeTitle.isEmpty()) {
                            result.success(mapOf("status" to "error"))
                        } else {
                            serverDownloads.execute {
                                val outcome: Map<String, Any> = try {
                                    val password = SttSecretStore.getLiveRelayPassword(app)
                                    if (password.isNullOrEmpty()) {
                                        mapOf("status" to "forbidden")
                                    } else {
                                        val endpoint = java.net.URL("https://$SERVER_CAPTURE_HOST/v1/rec/get")
                                        check(endpoint.protocol == "https" &&
                                            endpoint.host.equals(SERVER_CAPTURE_HOST, ignoreCase = true))
                                        val kindEnum = if (kind == "video") {
                                            LiveCaptureFiles.Kind.VIDEO
                                        } else {
                                            LiveCaptureFiles.Kind.AUDIO
                                        }
                                        val conn = (endpoint.openConnection() as javax.net.ssl.HttpsURLConnection).apply {
                                            instanceFollowRedirects = false
                                            requestMethod = "POST"
                                            connectTimeout = 15_000
                                            readTimeout = 120_000
                                            doOutput = true
                                            setRequestProperty("Content-Type", "application/json; charset=utf-8")
                                            setRequestProperty("Cache-Control", "no-store")
                                        }
                                        try {
                                            val payload = org.json.JSONObject()
                                                .put("p", password)
                                                .put("key", key)
                                                .toString()
                                                .toByteArray(Charsets.UTF_8)
                                            conn.outputStream.use { it.write(payload) }
                                            val code = conn.responseCode
                                            when (code) {
                                                403 -> mapOf("status" to "forbidden")
                                                429 -> mapOf("status" to "rateLimited")
                                                200 -> {
                                                    val temp = java.io.File.createTempFile("srv-cap-", kindEnum.extension, app.cacheDir)
                                                    try {
                                                        val expectedLength = conn.contentLengthLong
                                                        var written = 0L
                                                        conn.inputStream.use { input ->
                                                            temp.outputStream().use { out ->
                                                                val buf = ByteArray(64 * 1024)
                                                                while (true) {
                                                                    val n = input.read(buf)
                                                                    if (n < 0) break
                                                                    out.write(buf, 0, n)
                                                                    written += n
                                                                    if (written > SERVER_CAPTURE_MAX_BYTES) {
                                                                        throw java.io.IOException("Capture too large")
                                                                    }
                                                                }
                                                            }
                                                        }
                                                        if (expectedLength > 0L && written != expectedLength) {
                                                            throw java.io.IOException("Incomplete download")
                                                        }
                                                        val savedUri = LiveCaptureFiles.publishExternalFile(
                                                            app, temp, kindEnum, safeTitle,
                                                        )
                                                        runCatching {
                                                            com.church.recordmod.AppLog.i(
                                                                "ServerCapture",
                                                                "SAVE_OK kind=$kind bytes=$written",
                                                            )
                                                        }
                                                        runOnUiThread {
                                                            MethodChannel(
                                                                flutterEngine.dartExecutor.binaryMessenger,
                                                                "logoson/saved-media",
                                                            ).invokeMethod("changed", null)
                                                        }
                                                        mapOf("status" to "ok", "uri" to savedUri.toString())
                                                    } finally {
                                                        runCatching { temp.delete() }
                                                    }
                                                }
                                                else -> mapOf("status" to "error")
                                            }
                                        } finally {
                                            conn.disconnect()
                                        }
                                    }
                                } catch (e: Exception) {
                                    runCatching {
                                        com.church.recordmod.AppLog.e(
                                            "ServerCapture",
                                            "SAVE_ERR kind=$kind type=${e.javaClass.simpleName}",
                                            null,
                                        )
                                    }
                                    mapOf("status" to "error")
                                }
                                runOnUiThread { result.success(outcome) }
                            }
                        }
                    }
                }
                "sttSaveKey" -> {
                    val providerId = call.argument<String>("providerId").orEmpty()
                    val apiKey = call.argument<String>("apiKey").orEmpty()
                    result.success(SttSecretStore.saveKey(this, providerId, apiKey))
                }
                "sttDeleteKey" -> {
                    val providerId = call.argument<String>("providerId").orEmpty()
                    result.success(SttSecretStore.deleteKey(this, providerId))
                }
                "sttStatus" -> {
                    val ids = (call.argument<List<*>>("providerIds") ?: emptyList<Any>())
                        .filterIsInstance<String>()
                    result.success(SttSecretStore.statusMap(this, ids))
                }
                "sttGetKey" -> {
                    val providerId = call.argument<String>("providerId").orEmpty()
                    result.success(SttSecretStore.getKey(this, providerId))
                }
                "sttPrepareChunks" -> {
                    val uri = call.argument<String>("uri").orEmpty()
                    val maxBytes = (call.argument<Number>("maxChunkBytes")?.toLong()) ?: (18L * 1024L * 1024L)
                    if (uri.isEmpty()) {
                        result.error("stt", "녹음 파일 경로가 비어 있습니다.", null)
                    } else {
                        val app = applicationContext
                        mediaJobs.execute {
                            val outcome = runCatching { MediaTools.prepareSttChunks(app, uri, maxBytes) }
                            runOnUiThread {
                                outcome.fold(
                                    onSuccess = { result.success(it) },
                                    onFailure = { result.error("stt", it.message ?: "오디오 파일을 준비하지 못했습니다.", null) },
                                )
                            }
                        }
                    }
                }
                "sttCleanupChunks" -> {
                    val sessionDir = call.argument<String>("sessionDir").orEmpty()
                    val app = applicationContext
                    mediaJobs.execute {
                        val ok = MediaTools.cleanupSttSession(app, sessionDir)
                        runOnUiThread { result.success(ok) }
                    }
                }
                "saveTextFile" -> {
                    val name = call.argument<String>("name") ?: "transcript.txt"
                    val mimeType = call.argument<String>("mimeType") ?: "text/plain"
                    val content = call.argument<String>("content")
                    if (content == null || pendingTextSave != null || pendingBackupSave != null || pendingBackupPick != null) {
                        result.success("unavailable")
                    } else {
                        try {
                            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT)
                                .addCategory(Intent.CATEGORY_OPENABLE)
                                .setType(mimeType)
                                .putExtra(Intent.EXTRA_TITLE, name)
                            pendingTextSave = result
                            pendingTextSaveContent = content
                            startActivityForResult(intent, TEXT_SAVE_REQUEST)
                        } catch (_: Exception) {
                            pendingTextSave = null
                            pendingTextSaveContent = null
                            result.success("unavailable")
                        }
                    }
                }
                "shareText" -> {
                    val subject = com.church.recordmod.AppLog.redactLive(call.argument<String>("subject").orEmpty())
                    val text = com.church.recordmod.AppLog.redactLive(call.argument<String>("text").orEmpty())
                    if (text.isBlank()) {
                        result.success(false)
                    } else {
                        result.success(try {
                            val send = Intent(Intent.ACTION_SEND)
                                .setType("text/plain")
                                .putExtra(Intent.EXTRA_TEXT, text)
                            if (subject.isNotBlank()) send.putExtra(Intent.EXTRA_SUBJECT, subject)
                            startActivity(Intent.createChooser(send, "노트 앱으로 공유"))
                            true
                        } catch (_: Exception) { false })
                    }
                }
                "shareTextFile" -> {
                    val rawName = com.church.recordmod.AppLog.redactLive(call.argument<String>("fileName") ?: "transcript.md")
                    val mimeType = call.argument<String>("mimeType") ?: "text/markdown"
                    val content = com.church.recordmod.AppLog.redactLive(call.argument<String>("content").orEmpty())
                    val subject = com.church.recordmod.AppLog.redactLive(call.argument<String>("subject").orEmpty())
                    if (content.isBlank()) {
                        result.success(false)
                    } else {
                        result.success(try {
                            val safeName = rawName
                                .map { ch ->
                                    if (ch == '/' || ch == '\\' || ch == ':' || ch == '*' || ch == '?' ||
                                        ch == '"' || ch == '<' || ch == '>' || ch == '|' ||
                                        ch == '\r' || ch == '\n' || ch == '\u0000') '_' else ch
                                }
                                .joinToString("")
                                .trim()
                                .ifBlank { "transcript.md" }
                            val shareDir = java.io.File(cacheDir, "stt_share")
                            if (!shareDir.isDirectory) shareDir.mkdirs()
                            val outFile = java.io.File(shareDir, safeName)
                            outFile.writeText(content, Charsets.UTF_8)
                            val uri = androidx.core.content.FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                outFile,
                            )
                            val send = Intent(Intent.ACTION_SEND)
                                .setType(mimeType)
                                .putExtra(Intent.EXTRA_STREAM, uri)
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            send.clipData = android.content.ClipData.newRawUri(safeName, uri)
                            if (subject.isNotBlank()) send.putExtra(Intent.EXTRA_SUBJECT, subject)
                            val chooser = Intent.createChooser(send, "파일로 공유")
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            startActivity(chooser)
                            true
                        } catch (_: Exception) { false })
                    }
                }

                // 5.26.207: share a PNG (grace card) via FileProvider + ACTION_SEND.
                "shareBinaryFile" -> {
                    val rawName = call.argument<String>("fileName") ?: "grace_card.png"
                    val mimeType = call.argument<String>("mimeType") ?: "image/png"
                    val base64 = call.argument<String>("base64").orEmpty()
                    val subject = call.argument<String>("subject").orEmpty()
                    if (base64.isBlank()) {
                        result.success(false)
                    } else {
                        result.success(try {
                            val safeName = rawName
                                .map { ch -> if (ch.isLetterOrDigit() || ch == '.' || ch == '_' || ch == '-') ch else '_' }
                                .joinToString("")
                                .trim()
                                .ifBlank { "grace_card.png" }
                            val bytes = android.util.Base64.decode(base64, android.util.Base64.DEFAULT)
                            val shareDir = java.io.File(cacheDir, "stt_share")
                            if (!shareDir.isDirectory) shareDir.mkdirs()
                            val outFile = java.io.File(shareDir, safeName)
                            outFile.writeBytes(bytes)
                            val uri = androidx.core.content.FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                outFile,
                            )
                            val send = Intent(Intent.ACTION_SEND)
                                .setType(mimeType)
                                .putExtra(Intent.EXTRA_STREAM, uri)
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            send.clipData = android.content.ClipData.newRawUri(safeName, uri)
                            if (subject.isNotBlank()) send.putExtra(Intent.EXTRA_SUBJECT, subject)
                            val chooser = Intent.createChooser(send, "이미지로 공유")
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                            startActivity(chooser)
                            true
                        } catch (_: Exception) { false })
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onCreate(savedInstanceState: android.os.Bundle?) {
        super.onCreate(savedInstanceState)
        registerPipActionReceiver()
    }

    override fun onDestroy() {
        unregisterPipActionReceiver()
        super.onDestroy()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        pendingPipExit?.let { window.decorView.removeCallbacks(it) }
        pendingPipExit = null
        liveEngine?.dispose()
        liveEngine = null
        mediaControl?.dispose()
        mediaControl = null
        AudioEffects209.releaseAll()
        orientPlayer("leave")
        pipBridge?.setMethodCallHandler(null)
        pipBridge = null
        deepLinkChannel?.setMethodCallHandler(null)
        deepLinkChannel = null
        videoPlaying = false
        SttProgressNotice.cancel(applicationContext)
        if (Build.VERSION.SDK_INT >= 29) {
            LiveCaptureService.mediaSaved = null
            PhoneFeatures.setDownloadQueueListener(null)
        }
        WatchLink.channel = null
        autoChannel211?.let { AutoBridge211.detach(it) }
        autoChannel211 = null
        features208?.dispose()
        features208 = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private companion object {
        val audioProbes = Executors.newSingleThreadExecutor()
        val mediaJobs = Executors.newSingleThreadExecutor()
        val queries = Executors.newSingleThreadExecutor()
        val serverDownloads = Executors.newSingleThreadExecutor()
        const val SERVER_CAPTURE_HOST = "logoson-live.search-trends.workers.dev"
        const val SERVER_CAPTURE_MAX_BYTES = 4L * 1024L * 1024L * 1024L
        const val CHANNEL_NAME = "com.church.logosbox/native_engine"
        const val BACKUP_SAVE_REQUEST = 5183
        const val BACKUP_PICK_REQUEST = 5184
        const val NOTIF_PERM_REQUEST = 5187
        const val TEXT_SAVE_REQUEST = 5189
        const val BACKUP_MAX_BYTES = 4 * 1024 * 1024
        const val LEGACY_MEDIA_PERM_REQUEST = 5200
        const val SAVED_MEDIA_IMPORT_REQUEST = 5201
        const val PIP_ACTION_TOGGLE = "com.church.logosbox.logosbox_app.PIP_TOGGLE"
        const val PIP_ACTION_LISTEN = "com.church.logosbox.logosbox_app.PIP_LISTEN"
        const val PIP_ACTION_STOP = "com.church.logosbox.logosbox_app.PIP_STOP"
    }
}
