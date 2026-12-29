package com.church.logosbox.logosbox_app

import android.content.ContentValues
import android.content.Context
import android.media.*
import android.net.Uri
import android.os.Build
import android.provider.MediaStore
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.nio.charset.StandardCharsets
import java.nio.file.Files
import java.util.UUID
import org.json.JSONObject

internal object MediaTools {
    private fun cleanName(raw: String, fallback: String = "저장 파일"): String {
        val cleaned = raw.replace(Regex("[/\\\\\\r\\n\\u0000]"), " ").trim().take(120)
        return cleaned.ifBlank { fallback }
    }

    private fun publish(c: Context, title: String, mime: String, ext: String, write: (File) -> Unit): String {
        val dir = File(c.getExternalFilesDir(null) ?: c.filesDir, "offline_downloads")
        check(dir.isDirectory || dir.mkdirs())
        val file = File(dir, UUID.randomUUID().toString() + "." + ext)
        val meta = File(file.path + ".json")
        val tmp = File(meta.path + ".tmp")
        try {
            write(file)
            check(file.length() > 0)
            verifyMedia(file, mime)
            tmp.writeText(JSONObject().put("filename", file.name).put("mime", mime)
                .put("title", cleanName(title))
                .put("bytes", file.length()).put("created", System.currentTimeMillis()).toString())
            check(tmp.renameTo(meta))
            return "ok"
        } catch (e: Exception) { tmp.delete(); file.delete(); throw e }
    }

    private fun publishEdited(c: Context, title: String, mime: String, ext: String, write: (File) -> Unit): String {
        val baseTitle = cleanName(title, "편집 녹음").removeSuffix(".$ext")
        if (Build.VERSION.SDK_INT >= 29) {
            val temp = File.createTempFile("logos-edit-", ".$ext", c.cacheDir)
            try {
                write(temp)
                check(temp.length() > 0)
                verifyMedia(temp, mime)
                val resolver = c.contentResolver
                val collection = MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                val values = ContentValues().apply {
                    put(MediaStore.MediaColumns.DISPLAY_NAME, "$baseTitle.$ext")
                    put(MediaStore.MediaColumns.MIME_TYPE, mime)
                    put(MediaStore.MediaColumns.RELATIVE_PATH, "Music/로고스박스 편집/")
                    put(MediaStore.MediaColumns.IS_PENDING, 1)
                }
                val uri = resolver.insert(collection, values)
                if (uri != null) {
                    var committed = false
                    try {
                        val out = resolver.openOutputStream(uri, "w") ?: error("No stream")
                        out.use { stream -> check(Files.copy(temp.toPath(), stream) == temp.length()) }
                        resolver.update(uri, ContentValues().apply {
                            put(MediaStore.MediaColumns.IS_PENDING, 0)
                        }, null, null)
                        committed = true
                        return "ok"
                    } finally {
                        if (!committed) runCatching { resolver.delete(uri, null, null) }
                    }
                }
            } catch (_: Exception) {
                // Fall back to app-private storage if MediaStore insertion fails.
            } finally {
                temp.delete()
            }
        }
        return publish(c, baseTitle, mime, ext, write)
    }

    private fun verifyMedia(file: File, mime: String) {
        val reader = MediaExtractor()
        try {
            reader.setDataSource(file.path)
            val track = (0 until reader.trackCount).first {
                reader.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith(mime.substringBefore('/') + "/") == true
            }
            reader.selectTrack(track)
            check(reader.sampleTime >= 0)
        } finally { reader.release() }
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
                return publish(c, title, mime, format) { file ->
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
                            out.write(bytes, 0, n)
                        }
                        check(MediaPolicy.complete(total, len, cap))
                    } }
                }
            } finally { http.disconnect() }
        }
        error("redirect")
    }

    fun probeFormat(c: Context, address: String): Map<String, Any> {
        require(SavedMedia.list(c).any { it["uri"] == address && it["kind"] == "audio" })
        val ex = MediaExtractor()
        try {
            ex.setDataSource(c, Uri.parse(address), null)
            val track = (0 until ex.trackCount).first {
                ex.getTrackFormat(it).getString(MediaFormat.KEY_MIME) in setOf("audio/mp4a-latm", "audio/mpeg")
            }
            val fmt = ex.getTrackFormat(track)
            val mime = fmt.getString(MediaFormat.KEY_MIME).orEmpty()
            val durationMs = if (fmt.containsKey(MediaFormat.KEY_DURATION)) fmt.getLong(MediaFormat.KEY_DURATION) / 1000L else 0L
            return mapOf("mime" to mime, "durationMs" to durationMs, "isMp3" to (mime == "audio/mpeg"))
        } finally { ex.release() }
    }

    fun audio(
        c: Context,
        address: String,
        title: String,
        startMs: Long?,
        endMs: Long?,
        tags: Map<*, *>? = null,
    ): Any {
        require(SavedMedia.list(c).any { it["uri"] == address && it["kind"] == "audio" })
        val ex = MediaExtractor()
        try {
            ex.setDataSource(c, Uri.parse(address), null)
            val track = (0 until ex.trackCount).first {
                ex.getTrackFormat(it).getString(MediaFormat.KEY_MIME) in setOf("audio/mp4a-latm", "audio/mpeg")
            }
            ex.selectTrack(track)
            val fmt = ex.getTrackFormat(track)
            val mime = fmt.getString(MediaFormat.KEY_MIME) ?: error("mime")
            val duration = fmt.getLong(MediaFormat.KEY_DURATION)
            require(duration > 0)
            if (startMs == null || endMs == null) return peaks(ex, fmt, mime, duration)
            require(MediaPolicy.clip(startMs, endMs, duration))
            val start = startMs * 1000
            val end = endMs * 1000
            val outTitle = cleanName(title, "편집 · 녹음")
            if (mime == "audio/mpeg") {
                return publishEdited(c, outTitle, "audio/mpeg", "mp3") { file ->
                    writeMp3Clip(ex, start, end, file, tags)
                }
            }
            return publishEdited(c, outTitle, "audio/mp4", "m4a") { file ->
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
                        val n = ex.readSampleData(buf, 0)
                        check(n > 0)
                        info.set(0, n, ex.sampleTime - first, MediaCodec.BUFFER_FLAG_KEY_FRAME)
                        mux.writeSampleData(dst, buf, info)
                        if (!ex.advance()) break
                    }
                    mux.stop()
                } finally { mux.release() }
            }
        } finally { ex.release() }
    }

    private fun writeMp3Clip(ex: MediaExtractor, startUs: Long, endUs: Long, target: File, tags: Map<*, *>?) {
        ex.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        while (ex.sampleTime in 0L until startUs && ex.advance()) { }
        val first = ex.sampleTime
        require(first in startUs until endUs)
        val buf = ByteBuffer.allocateDirect(65536)
        val chunk = ByteArray(65536)
        target.outputStream().use { out ->
            val id3 = buildId3v23(tags)
            if (id3.isNotEmpty()) out.write(id3)
            while (ex.sampleTime in first until endUs) {
                buf.clear()
                val n = ex.readSampleData(buf, 0)
                check(n > 0)
                buf.position(0)
                buf.limit(n)
                var remaining = n
                while (remaining > 0) {
                    val take = minOf(remaining, chunk.size)
                    buf.get(chunk, 0, take)
                    out.write(chunk, 0, take)
                    remaining -= take
                }
                if (!ex.advance()) break
            }
        }
    }

    // Minimal ID3v2.3 UTF-16 writer matching church-tv-mod Mp3Tags.java.
    private fun buildId3v23(tags: Map<*, *>?): ByteArray {
        if (tags == null || tags.isEmpty()) return ByteArray(0)
        val frames = ByteArrayOutputStream()
        fun addText(id: String, raw: Any?) {
            val value = (raw as? String)?.replace('\u0000', ' ')?.trim().orEmpty()
            if (value.isEmpty() || value.length > 2048) return
            val body = ByteArrayOutputStream().apply {
                write(1) // UTF-16 with BOM
                write(value.toByteArray(StandardCharsets.UTF_16))
            }.toByteArray()
            frames.write(id.toByteArray(StandardCharsets.ISO_8859_1))
            val len = body.size
            frames.write((len ushr 24) and 0xFF)
            frames.write((len ushr 16) and 0xFF)
            frames.write((len ushr 8) and 0xFF)
            frames.write(len and 0xFF)
            frames.write(0)
            frames.write(0)
            frames.write(body)
        }
        addText("TIT2", tags["title"])
        addText("TPE1", tags["artist"])
        addText("TALB", tags["album"])
        addText("TYER", tags["year"])
        addText("TCON", tags["genre"])
        addText("TRCK", tags["track"])
        val body = frames.toByteArray()
        if (body.isEmpty() || body.size >= 0x10000000) return ByteArray(0)
        val size = body.size
        val header = byteArrayOf(
            'I'.code.toByte(), 'D'.code.toByte(), '3'.code.toByte(), 3, 0, 0,
            ((size ushr 21) and 0x7F).toByte(),
            ((size ushr 14) and 0x7F).toByte(),
            ((size ushr 7) and 0x7F).toByte(),
            (size and 0x7F).toByte(),
        )
        return header + body
    }

    private fun peaks(ex: MediaExtractor, fmt: MediaFormat, mime: String, duration: Long): List<Int> {
        val bins = IntArray(300)
        val codec = MediaCodec.createDecoderByType(mime)
        try {
            if (mime == "audio/mp4a-latm") {
                fmt.setInteger(MediaFormat.KEY_PCM_ENCODING, AudioFormat.ENCODING_PCM_16BIT)
            }
            codec.configure(fmt, null, null, 0)
            codec.start()
            var eos = false
            val info = MediaCodec.BufferInfo()
            var stalls = 0
            while (true) {
                check(++stalls < 2500)
                if (!eos) {
                    val i = codec.dequeueInputBuffer(1000)
                    if (i >= 0) {
                        val n = ex.readSampleData(codec.getInputBuffer(i)!!, 0)
                        eos = n < 0
                        codec.queueInputBuffer(i, 0, n.coerceAtLeast(0), ex.sampleTime.coerceAtLeast(0L),
                            if (eos) MediaCodec.BUFFER_FLAG_END_OF_STREAM else 0)
                        if (!eos) ex.advance()
                    }
                }
                val index = codec.dequeueOutputBuffer(info, 10000)
                if (index < 0) continue
                stalls = 0
                if (info.size > 0) {
                    val pcm = codec.getOutputBuffer(index)!!.order(ByteOrder.LITTLE_ENDIAN)
                    pcm.position(info.offset)
                    pcm.limit(info.offset + info.size)
                    val bin = (info.presentationTimeUs * bins.size / duration).toInt().coerceIn(bins.indices)
                    bins[bin] = maxOf(bins[bin], MediaPolicy.peak(pcm))
                }
                codec.releaseOutputBuffer(index, false)
                if ((info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM) != 0) break
            }
            return bins.toList()
        } finally { codec.release() }
    }

    // 5.26.189: Prepare audio chunks for AI STT (extracts audio from video & splits large files).
    // 5.26.215: Also supports remote HTTPS/HTTP sermon VOD URLs (temp file deleted right after split).
    fun prepareSttChunks(c: Context, address: String, maxChunkBytes: Long): Map<String, Any> {
        val row = SavedMedia.list(c).firstOrNull { it["uri"] == address }
        val isRemote = row == null && (address.startsWith("https://") || address.startsWith("http://"))
        if (row == null && !isRemote) {
            error("저장된 파일을 찾을 수 없습니다.")
        }
        val kind = row?.get("kind")?.toString() ?: "video"
        val name = row?.get("name")?.toString().orEmpty()
        val declaredBytes = (row?.get("bytes") as? Number)?.toLong() ?: 0L
        val safeMax = maxChunkBytes.coerceIn(512L * 1024L, 50L * 1024L * 1024L)

        val root = File(c.cacheDir, "stt_chunks")
        check(root.isDirectory || root.mkdirs())
        val sessionDir = File(root, UUID.randomUUID().toString())
        check(sessionDir.mkdirs())

        try {
            val targetBytes = (safeMax * 9L / 10L).coerceAtLeast(256L * 1024L)
            if (isRemote) {
                var url = URL(address)
                val downloaded = run {
                    var resultFile: File? = null
                    repeat(5) {
                        require((url.protocol == "https" || url.protocol == "http") && url.userInfo == null)
                        val conn = url.openConnection() as HttpURLConnection
                        try {
                            conn.instanceFollowRedirects = false
                            conn.connectTimeout = 15000
                            conn.readTimeout = 30000
                            conn.setRequestProperty("Accept-Encoding", "identity")
                            val code = conn.responseCode
                            if (code in 300..399) {
                                val loc = conn.getHeaderField("Location") ?: error("리다이렉트 주소가 없습니다.")
                                url = URL(url, loc)
                                return@repeat
                            }
                            check(code == 200) { "음성을 받지 못했습니다 (HTTP $code)." }
                            val ctype = conn.contentType?.substringBefore(';')?.lowercase().orEmpty()
                            val ext = when (ctype) {
                                "audio/mpeg" -> "mp3"
                                "audio/mp4", "audio/x-m4a" -> "m4a"
                                "video/webm" -> "webm"
                                else -> url.path.substringAfterLast('.', "mp4").lowercase().ifBlank { "mp4" }
                            }
                            val cap = 2L * 1024L * 1024L * 1024L
                            val len = conn.contentLengthLong
                            check(len <= cap) { "파일이 너무 큽니다." }
                            val space = sessionDir.usableSpace - 100L * 1024L * 1024L
                            check(space > 0L && (len < 0L || len <= space)) { "저장 공간이 부족합니다." }
                            val outFile = File(sessionDir, "vod_source.$ext")
                            conn.inputStream.use { input ->
                                outFile.outputStream().use { out ->
                                    val buf = ByteArray(65536)
                                    var total = 0L
                                    while (true) {
                                        val n = input.read(buf)
                                        if (n < 0) break
                                        total += n
                                        check(total <= cap && total <= space) { "저장 공간이 부족합니다." }
                                        out.write(buf, 0, n)
                                    }
                                }
                            }
                            check(outFile.length() > 0L) { "받은 파일이 비어 있습니다." }
                            resultFile = outFile
                        } finally {
                            conn.disconnect()
                        }
                        if (resultFile != null) return@run resultFile!!
                    }
                    resultFile ?: error("음성 주소를 확인하지 못했습니다.")
                }
                val ex = MediaExtractor()
                try {
                    ex.setDataSource(downloaded.path)
                    val track = (0 until ex.trackCount).firstOrNull { idx ->
                        ex.getTrackFormat(idx).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
                    } ?: error("오디오 트랙을 찾을 수 없습니다.")
                    ex.selectTrack(track)
                    val fmt = ex.getTrackFormat(track)
                    val trackMime = fmt.getString(MediaFormat.KEY_MIME) ?: error("오디오 형식을 확인할 수 없습니다.")
                    val totalDurationMs = if (fmt.containsKey(MediaFormat.KEY_DURATION)) {
                        fmt.getLong(MediaFormat.KEY_DURATION) / 1000L
                    } else {
                        0L
                    }
                    val chunks = if (trackMime == "audio/mpeg") {
                        splitMp3ForStt(ex, sessionDir, targetBytes)
                    } else {
                        splitMp4AudioForStt(ex, fmt, sessionDir, targetBytes)
                    }
                    check(chunks.isNotEmpty()) { "음성 데이터를 추출하지 못했습니다." }
                    return mapOf(
                        "sessionDir" to sessionDir.absolutePath,
                        "totalDurationMs" to totalDurationMs,
                        "chunks" to chunks,
                    )
                } finally {
                    ex.release()
                    downloaded.delete()
                }
            }

            val uri = Uri.parse(address)
            val extLower = name.substringAfterLast('.', "").lowercase()
            val directMime = when (extLower) {
                "m4a" -> "audio/mp4"
                "mp3" -> "audio/mpeg"
                "wav" -> "audio/wav"
                "ogg" -> "audio/ogg"
                "webm" -> "audio/webm"
                "aac" -> "audio/aac"
                "flac" -> "audio/flac"
                else -> null
            }

            // Fast path: audio file already within chunk limit and in a standard STT format.
            if (kind == "audio" && directMime != null && declaredBytes in 1L..safeMax) {
                val outFile = File(sessionDir, "chunk_000.$extLower")
                c.contentResolver.openInputStream(uri)?.use { input ->
                    outFile.outputStream().use { out -> input.copyTo(out) }
                } ?: error("오디오 파일을 열 수 없습니다.")
                if (outFile.length() in 1L..safeMax) {
                    val durMs = runCatching {
                        (probeFormat(c, address)["durationMs"] as? Number)?.toLong() ?: 0L
                    }.getOrDefault(0L)
                    return mapOf(
                        "sessionDir" to sessionDir.absolutePath,
                        "totalDurationMs" to durMs,
                        "chunks" to listOf(
                            mapOf(
                                "path" to outFile.absolutePath,
                                "mime" to directMime,
                                "bytes" to outFile.length(),
                                "startMs" to 0L,
                                "endMs" to durMs,
                            ),
                        ),
                    )
                }
                outFile.delete()
            }

            // Extract audio track and split by byte budget.
            val ex = MediaExtractor()
            try {
                ex.setDataSource(c, uri, null)
                val track = (0 until ex.trackCount).firstOrNull { idx ->
                    ex.getTrackFormat(idx).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true
                } ?: error("오디오 트랙을 찾을 수 없습니다.")
                ex.selectTrack(track)
                val fmt = ex.getTrackFormat(track)
                val trackMime = fmt.getString(MediaFormat.KEY_MIME) ?: error("오디오 형식을 확인할 수 없습니다.")
                val totalDurationMs = if (fmt.containsKey(MediaFormat.KEY_DURATION)) {
                    fmt.getLong(MediaFormat.KEY_DURATION) / 1000L
                } else {
                    0L
                }
                val chunks = if (trackMime == "audio/mpeg") {
                    splitMp3ForStt(ex, sessionDir, targetBytes)
                } else {
                    splitMp4AudioForStt(ex, fmt, sessionDir, targetBytes)
                }
                check(chunks.isNotEmpty()) { "음성 데이터를 추출하지 못했습니다." }
                return mapOf(
                    "sessionDir" to sessionDir.absolutePath,
                    "totalDurationMs" to totalDurationMs,
                    "chunks" to chunks,
                )
            } finally {
                ex.release()
            }
        } catch (e: Exception) {
            sessionDir.deleteRecursively()
            throw e
        }
    }

    private fun splitMp3ForStt(
        ex: MediaExtractor,
        sessionDir: File,
        targetBytes: Long,
    ): List<Map<String, Any>> {
        val result = mutableListOf<Map<String, Any>>()
        val buf = ByteBuffer.allocateDirect(65536)
        val raw = ByteArray(65536)
        var chunkIndex = 0
        var outFile = File(sessionDir, "chunk_%03d.mp3".format(chunkIndex))
        var out = outFile.outputStream()
        var written = 0L
        var chunkStartUs = -1L
        var chunkEndUs = 0L
        try {
            while (true) {
                buf.clear()
                val n = ex.readSampleData(buf, 0)
                if (n < 0) break
                val sampleUs = ex.sampleTime.coerceAtLeast(0L)
                if (written > 0L && written + n > targetBytes) {
                    out.close()
                    if (outFile.length() > 0L) {
                        result.add(
                            mapOf(
                                "path" to outFile.absolutePath,
                                "mime" to "audio/mpeg",
                                "bytes" to outFile.length(),
                                "startMs" to (chunkStartUs.coerceAtLeast(0L) / 1000L),
                                "endMs" to (chunkEndUs / 1000L),
                            ),
                        )
                    }
                    chunkIndex++
                    outFile = File(sessionDir, "chunk_%03d.mp3".format(chunkIndex))
                    out = outFile.outputStream()
                    written = 0L
                    chunkStartUs = -1L
                }
                if (chunkStartUs < 0L) chunkStartUs = sampleUs
                chunkEndUs = sampleUs
                buf.position(0)
                buf.limit(n)
                var remaining = n
                while (remaining > 0) {
                    val take = minOf(remaining, raw.size)
                    buf.get(raw, 0, take)
                    out.write(raw, 0, take)
                    remaining -= take
                }
                written += n
                if (!ex.advance()) break
            }
            out.close()
            if (outFile.length() > 0L) {
                result.add(
                    mapOf(
                        "path" to outFile.absolutePath,
                        "mime" to "audio/mpeg",
                        "bytes" to outFile.length(),
                        "startMs" to (chunkStartUs.coerceAtLeast(0L) / 1000L),
                        "endMs" to (chunkEndUs / 1000L),
                    ),
                )
            }
        } catch (e: Exception) {
            runCatching { out.close() }
            throw e
        }
        return result
    }

    private fun splitMp4AudioForStt(
        ex: MediaExtractor,
        fmt: MediaFormat,
        sessionDir: File,
        targetBytes: Long,
    ): List<Map<String, Any>> {
        val result = mutableListOf<Map<String, Any>>()
        val buf = ByteBuffer.allocateDirect(256 * 1024)
        val info = MediaCodec.BufferInfo()
        var chunkIndex = 0
        var outFile: File? = null
        var mux: MediaMuxer? = null
        var dstTrack = -1
        var written = 0L
        var chunkBaseUs = -1L
        var lastPtsUs = 0L
        var chunkEndUs = 0L

        fun closeCurrentMuxer() {
            val currentMux = mux ?: return
            val currentFile = outFile
            mux = null
            outFile = null
            dstTrack = -1
            try {
                if (written > 0L) {
                    currentMux.stop()
                }
            } finally {
                currentMux.release()
            }
            if (currentFile != null && currentFile.length() > 0L) {
                result.add(
                    mapOf(
                        "path" to currentFile.absolutePath,
                        "mime" to "audio/mp4",
                        "bytes" to currentFile.length(),
                        "startMs" to (chunkBaseUs.coerceAtLeast(0L) / 1000L),
                        "endMs" to (chunkEndUs / 1000L),
                    ),
                )
            }
            written = 0L
            chunkBaseUs = -1L
            lastPtsUs = 0L
        }

        try {
            while (true) {
                buf.clear()
                val n = ex.readSampleData(buf, 0)
                if (n < 0) break
                val sampleUs = ex.sampleTime.coerceAtLeast(0L)
                if (mux != null && written > 0L && written + n > targetBytes) {
                    closeCurrentMuxer()
                    chunkIndex++
                }
                if (mux == null) {
                    val nextFile = File(sessionDir, "chunk_%03d.m4a".format(chunkIndex))
                    val nextMux = MediaMuxer(nextFile.path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
                    val trackIdx = nextMux.addTrack(fmt)
                    nextMux.start()
                    outFile = nextFile
                    mux = nextMux
                    dstTrack = trackIdx
                    chunkBaseUs = sampleUs
                    lastPtsUs = 0L
                }
                val relUs = maxOf(lastPtsUs, sampleUs - chunkBaseUs)
                lastPtsUs = relUs
                chunkEndUs = sampleUs
                val flags = if ((ex.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0) {
                    MediaCodec.BUFFER_FLAG_KEY_FRAME
                } else {
                    0
                }
                info.set(0, n, relUs, flags)
                mux!!.writeSampleData(dstTrack, buf, info)
                written += n
                if (!ex.advance()) break
            }
            closeCurrentMuxer()
        } catch (e: Exception) {
            runCatching { mux?.release() }
            throw e
        }
        return result
    }

    fun cleanupSttSession(c: Context, sessionDirPath: String): Boolean {
        if (sessionDirPath.isBlank()) return false
        return runCatching {
            val root = File(c.cacheDir, "stt_chunks").canonicalFile
            val target = File(sessionDirPath).canonicalFile
            val rootPrefix = root.path + File.separator
            if (target.path.startsWith(rootPrefix) && target.exists()) {
                target.deleteRecursively()
            } else {
                false
            }
        }.getOrDefault(false)
    }
}
