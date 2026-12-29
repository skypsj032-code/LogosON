package com.church.logosbox.logosbox_app

import android.content.Context
import com.church.recordmod.RecordingService
import com.church.recordmod.PlaybackSessionService
import com.church.recordmod.WearRecordingService
import android.os.*
import com.google.android.gms.tasks.*
import com.google.android.gms.wearable.*
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.concurrent.Executors

class WatchLink : WearableListenerService() {
    companion object {
        var channel: MethodChannel? = null
        private val files = Executors.newSingleThreadExecutor()
        private const val STATUS_PREFS = "watch_link_status"

        fun publish(c: Context, active: Boolean) {
            runCatching {
                val data = PutDataMapRequest.create("/logosbox/capture-state")
                data.dataMap.putBoolean("active",active)
                data.dataMap.putLong("updated",System.currentTimeMillis())
                Wearable.getDataClient(c).putDataItem(data.asPutDataRequest().setUrgent())
            }
        }

        internal fun recordWatchAction(c: Context, action: String, result: String) {
            runCatching {
                c.getSharedPreferences(STATUS_PREFS, Context.MODE_PRIVATE).edit()
                    .putString("lastAction", action)
                    .putString("lastResult", result)
                    .putLong("lastAt", System.currentTimeMillis())
                    .apply()
            }
        }

        /** Read-only query of connected Wear OS nodes and last watch recording status. */
        fun queryStatus(c: Context, callback: (Map<String, Any>) -> Unit) {
            val prefs = runCatching { c.getSharedPreferences(STATUS_PREFS, Context.MODE_PRIVATE) }.getOrNull()
            val lastAction = prefs?.getString("lastAction", "") ?: ""
            val lastResult = prefs?.getString("lastResult", "") ?: ""
            val lastAt = prefs?.getLong("lastAt", 0L) ?: 0L
            val captureState = runCatching { LiveCaptureService.watchState() }.getOrDefault("idle")
            fun base(available: Boolean, connected: Boolean, nodeName: String, nodeCount: Int): Map<String, Any> = mapOf(
                "available" to available,
                "connected" to connected,
                "nodeName" to nodeName,
                "nodeCount" to nodeCount,
                "captureState" to captureState,
                "lastAction" to lastAction,
                "lastResult" to lastResult,
                "lastAt" to lastAt,
            )
            try {
                Wearable.getNodeClient(c).connectedNodes
                    .addOnSuccessListener { nodes ->
                        val list = nodes ?: emptyList()
                        val first = list.firstOrNull()?.displayName.orEmpty()
                        callback(base(true, list.isNotEmpty(), first, list.size))
                    }
                    .addOnFailureListener {
                        callback(base(false, false, "", 0))
                    }
            } catch (_: Throwable) {
                callback(base(false, false, "", 0))
            }
        }
    }

    override fun onRequest(nodeId: String, path: String, payload: ByteArray): Task<ByteArray> {
        // 5.26.209: playlist commands (playlists · plist:N · pplay:N:M) share this path.
        if (path != "/logosbox/recording" || payload.size > 72)
            return Tasks.forException(IllegalArgumentException("Invalid request"))
        val cmd = payload.toString(Charsets.UTF_8)
        if (cmd == "saved" || cmd.startsWith("delete:")) return Tasks.call(files) {
            WearSavedRecordings.read(this, if (cmd == "saved") null else cmd.substring(7))
                .toString().toByteArray()
        }
        val answer = TaskCompletionSource<ByteArray>()
        val main = Handler(Looper.getMainLooper())
        main.post {
            try {
                val playlistCommand = cmd == "playlists" || cmd.startsWith("plist:") || cmd.startsWith("pplay:")
                val nativePlayer = PlaybackSessionService.hasSession() && !playlistCommand
                if (playlistCommand) {
                    val bridge = channel
                    if (bridge == null) {
                        answer.trySetResult(JSONObject().put("playlists", org.json.JSONArray()).toString().toByteArray())
                        return@post
                    }
                    bridge.invokeMethod("watchPlayer", cmd, object : MethodChannel.Result {
                        override fun success(result: Any?) {
                            val map = result as? Map<*, *>
                            val reply = JSONObject()
                            val lists = map?.get("playlists") as? List<*>
                            if (lists != null) {
                                val arr = org.json.JSONArray()
                                for (item in lists) {
                                    val row = item as? Map<*, *> ?: continue
                                    arr.put(JSONObject().put("name", row["name"] ?: "").put("count", row["count"] ?: 0))
                                }
                                reply.put("playlists", arr)
                            }
                            val songs = map?.get("songs") as? List<*>
                            if (songs != null) {
                                val arr = org.json.JSONArray()
                                for (item in songs) arr.put(item?.toString() ?: "")
                                reply.put("songs", arr)
                            }
                            reply.put("player", map?.get("player") ?: "idle")
                            answer.trySetResult(reply.toString().toByteArray())
                        }
                        override fun error(code: String, message: String?, details: Any?) {
                            answer.trySetResult(JSONObject().put("playlists", org.json.JSONArray()).toString().toByteArray())
                        }
                        override fun notImplemented() {
                            answer.trySetResult(JSONObject().put("playlists", org.json.JSONArray()).toString().toByteArray())
                        }
                    })
                    return@post
                }
                if (RecordingService.activeNow || (nativePlayer && !LiveCaptureService.isBusy() && cmd != "start")) {
                    answer.trySetResult(WearRecordingService.handleCommand(this,cmd))
                    return@post
                }
                val supported = Build.VERSION.SDK_INT >= 29
                var queued = false
                var detail = "휴대폰 연결됨"
                if (cmd == "start" && supported && !LiveCaptureService.busyFor("audio")) {
                    queued = LiveCaptureService.command(this,CaptureSource.CHURCH,"start","audio") == "starting"
                    detail = if (queued) "교회 라이브 녹음 요청" else "휴대폰에서 녹음을 시작해 주세요."
                    recordWatchAction(this, "start", detail)
                    runCatching { com.church.recordmod.AppLog.i("WatchLink", "WATCH_RECORD start queued=${queued}") }
                } else if (cmd.startsWith("save:") && supported) {
                    queued = LiveCaptureService.watchSave(this,cmd.substring(5).toLongOrNull() ?: 0L)
                    detail = if (queued) "저장 중" else "녹음 상태를 다시 확인해 주세요."
                    recordWatchAction(this, "save", detail)
                    runCatching { com.church.recordmod.AppLog.i("WatchLink", "WATCH_RECORD save queued=${queued}") }
                } else if (cmd.startsWith("discard:") && supported) {
                    queued = LiveCaptureService.discard(cmd.substringAfter(':').toLongOrNull() ?: 0L)
                    detail = if (queued) "저장 없이 취소 중" else "현재 녹음 상태를 다시 확인해 주세요."
                    recordWatchAction(this, "discard", detail)
                    runCatching { com.church.recordmod.AppLog.i("WatchLink", "WATCH_RECORD discard queued=${queued}") }
                } else if (cmd == "vol:up" || cmd == "vol:down") {
                    val audio = getSystemService(Context.AUDIO_SERVICE) as? android.media.AudioManager
                    val dir = if (cmd == "vol:up") android.media.AudioManager.ADJUST_RAISE else android.media.AudioManager.ADJUST_LOWER
                    audio?.adjustStreamVolume(android.media.AudioManager.STREAM_MUSIC, dir, 0)
                    detail = if (cmd == "vol:up") "음량 높임" else "음량 낮춤"
                    recordWatchAction(this, cmd, detail)
                }
                fun respond(data: Map<*,*>?) {
                    if (answer.task.isComplete) return
                    if (supported && LiveCaptureService.simultaneous() && !queued) {
                        detail = "녹음·녹화 동시 진행 · 워치에서는 녹음 제어"
                    }
                    val reply = JSONObject().put("state",LiveCaptureService.watchState())
                        .put("simultaneous", supported && LiveCaptureService.simultaneous())
                        .put("detail",detail).put("token",LiveCaptureService.token())
                        .put("queued",queued).put("canDiscard",LiveCaptureService.watchState() == "audio").put("canList",supported)
                        .put("player",data?.get("player") ?: "idle")
                        .put("title",data?.get("title") ?: "")
                        .put("seekable",data?.get("seekable") == true)
                        .put("speed",(data?.get("speed") as? Number)?.toDouble() ?: 1.0)
                    answer.trySetResult(reply.toString().toByteArray())
                }
                val bridge = channel
                if (bridge == null) respond(null) else {
                    main.postDelayed({ respond(null) },1500L)
                    bridge.invokeMethod("watchPlayer",cmd,object : MethodChannel.Result {
                        override fun success(result: Any?) = respond(result as? Map<*,*>)
                        override fun error(code: String, message: String?, details: Any?) = respond(null)
                        override fun notImplemented() = respond(null)
                    })
                }
            } catch (e: Exception) {
                runCatching { com.church.recordmod.AppLog.e("WatchLink", "WATCH_RECORD error ${e.javaClass.name}: ${e.message}", e) }
                answer.trySetException(e)
            }
        }
        return answer.task
    }
}
