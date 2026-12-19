package com.church.logosbox.logosbox_app

import android.content.Context
import android.media.*
import android.net.Uri
import java.io.File
import java.net.URL
import java.net.HttpURLConnection
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.UUID
import org.json.JSONObject

internal object MediaTools {
    private fun publish(c: Context, title: String, mime: String, ext: String, write: (File) -> Unit): String {
        val dir = File(c.getExternalFilesDir(null) ?: c.filesDir, "offline_downloads")
        check(dir.isDirectory || dir.mkdirs())
        val file = File(dir, UUID.randomUUID().toString() + "." + ext)
        val meta = File(file.path + ".json")
        val tmp = File(meta.path + ".tmp")
        try {
            write(file)
            check(file.length() > 0)
            val reader = MediaExtractor()
            try {
                reader.setDataSource(file.path)
                val track = (0 until reader.trackCount).first {
                    reader.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith(mime.substringBefore('/') + "/") == true
                }
                reader.selectTrack(track)
                check(reader.sampleTime >= 0)
            } finally { reader.release() }
            tmp.writeText(JSONObject().put("filename", file.name).put("mime", mime)
                .put("title", title.trim().take(200).ifBlank { "저장 파일" })
                .put("bytes", file.length()).put("created", System.currentTimeMillis()).toString())
            check(tmp.renameTo(meta))
            return "ok"
        } catch (e: Exception) { tmp.delete(); file.delete(); throw e }
    }

    fun download(c: Context, address: String, title: String): String {
        if (!com.church.recordmod.AppSettings.downloadWifiAllowed(c)) return "wifiOnly"
        var url = URL(address)
        repeat(5) {
            require(url.protocol == "https" && url.userInfo == null)
            val http = url.openConnection() as HttpURLConnection
            try {
                http.instanceFollowRedirects = false
                http.connectTimeout = 15000
                http.readTimeout = 25000
                http.setRequestProperty("Accept-Encoding", "identity")
                val code = http.responseCode
                if (code in 300..399) {
                    url = URL(url, http.getHeaderField("Location") ?: error("redirect"))
                    return@repeat
                }
                check(code == 200)
                val format = when (http.contentType?.substringBefore(';')?.lowercase()) {
                    "video/mp4" -> "mp4"
                    "audio/mp4", "audio/x-m4a" -> "m4a"
                    "audio/mpeg" -> "mp3"
                    "video/webm" -> "webm"
                    else -> url.path.substringAfterLast('.').lowercase()
                }
                val mime = mapOf("mp4" to "video/mp4", "m4a" to "audio/mp4",
                    "mp3" to "audio/mpeg", "webm" to "video/webm", "aac" to "audio/aac")[format]
                    ?: return "unsupported"
                val len = http.contentLengthLong
                val cap = 2L * 1024 * 1024 * 1024
                if (len > cap) return "size"
                return publish(c,title,mime,format) { file ->
                    val space = file.parentFile!!.usableSpace - 100L * 1024 * 1024
                    check(len <= space)
                    http.inputStream.use { input -> file.outputStream().use { out ->
                        val bytes = ByteArray(65536)
                        var total = 0L
                        while (true) {
                            val n = input.read(bytes)
                            if (n < 0) break
                            if (total / 1048576 != (total + n) / 1048576)
                                check(com.church.recordmod.AppSettings.downloadWifiAllowed(c))
                            total += n
                            check(total <= cap && total <= space)
                            out.write(bytes,0,n)
                        }
                        check(MediaPolicy.complete(total, len, cap))
                    } }
                }
            } finally { http.disconnect() }
        }
        error("redirect")
    }

    fun audio(c: Context, address: String, title: String, startMs: Long?, endMs: Long?): Any {
        require(SavedMedia.list(c).any { it["uri"] == address && it["kind"] == "audio" })
        val ex = MediaExtractor()
        try {
            ex.setDataSource(c, Uri.parse(address), null)
            val track = (0 until ex.trackCount).first {
                ex.getTrackFormat(it).getString(MediaFormat.KEY_MIME) == "audio/mp4a-latm"
            }
            ex.selectTrack(track)
            val fmt = ex.getTrackFormat(track)
            val duration = fmt.getLong(MediaFormat.KEY_DURATION)
            require(duration > 0)
            if (startMs == null || endMs == null) return peaks(ex, fmt, duration)
            require(MediaPolicy.clip(startMs, endMs, duration))
            val start = startMs * 1000
            val end = endMs * 1000
            return publish(c, "편집 · " + title, "audio/mp4", "m4a") { file ->
                val mux = MediaMuxer(file.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
                try {
                    val dst = mux.addTrack(fmt)
                    mux.start()
                    ex.seekTo(start, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                    while (ex.sampleTime in 0L until start && ex.advance()) { }
                    val first = ex.sampleTime
                    require(first in start until end)
                    val buf = ByteBuffer.allocateDirect(256 * 1024)
                    val info = MediaCodec.BufferInfo()
                    while (ex.sampleTime in first until end) {
                        buf.clear()
                        val n = ex.readSampleData(buf,0)
                        check(n > 0)
                        info.set(0,n,ex.sampleTime - first,MediaCodec.BUFFER_FLAG_KEY_FRAME)
                        mux.writeSampleData(dst,buf,info)
                        if (!ex.advance()) break
                    }
                    mux.stop()
                } finally { mux.release() }
            }
        } finally { ex.release() }
    }

    private fun peaks(ex: MediaExtractor, fmt: MediaFormat, duration: Long): List<Int> {
        val bins = IntArray(300)
        val codec = MediaCodec.createDecoderByType("audio/mp4a-latm")
        try {
            fmt.setInteger(MediaFormat.KEY_PCM_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
            codec.configure(fmt,null,null,0)
            codec.start()
            var eos = false
            val info = MediaCodec.BufferInfo()
            var stalls = 0
            while (true) {
                check(++stalls < 1500)
                if (!eos) {
                    val i = codec.dequeueInputBuffer(1000)
                    if (i >= 0) {
                        val n = ex.readSampleData(codec.getInputBuffer(i)!!,0)
                        eos = n < 0
                        codec.queueInputBuffer(i,0,n.coerceAtLeast(0),ex.sampleTime.coerceAtLeast(0L),
                            if (eos) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
                        if (!eos) ex.advance()
                    }
                }
                val index = codec.dequeueOutputBuffer(info,10000)
                if (index < 0) continue
                stalls = 0
                if (info.size > 0) {
                    val pcm = codec.getOutputBuffer(index)!!.order(ByteOrder.LITTLE_ENDIAN)
                    pcm.position(info.offset)
                    pcm.limit(info.offset + info.size)
                    val bin = (info.presentationTimeUs * bins.size / duration).toInt().coerceIn(bins.indices)
                    bins[bin] = maxOf(bins[bin], MediaPolicy.peak(pcm))
                }
                codec.releaseOutputBuffer(index,false)
                if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break
            }
            return bins.toList()
        } finally { codec.release() }
    }
}
