package com.church.logosbox.logosbox_app

import android.content.ContentProvider
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.net.Uri
import android.os.Build
import android.os.ParcelFileDescriptor
import android.provider.MediaStore
import android.provider.OpenableColumns
import java.io.File
import java.io.FileNotFoundException
import org.json.JSONObject

internal object SavedMedia {
    private val name = Regex("^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}\\.(mp4|m4a|m2ts|aac|mp3|ogg|webm)$")
    data class Download(val file: File, val title: String, val mime: String, val date: Long)

    private fun roots(context: Context) = listOfNotNull(context.getExternalFilesDir(null), context.filesDir)
        .distinct().map { File(it, "offline_downloads") }

    private fun read(dir: File, filename: String): Download? = runCatching {
        if (!name.matches(filename)) return null
        val folder = dir.canonicalFile
        val f = File(folder, filename).canonicalFile
        val m = File(folder, filename + ".json").canonicalFile
        if (f.parentFile != folder || m.parentFile != folder || !f.isFile || !m.isFile ||
            m.length() !in 1..16384L || f.length() == 0L) return null
        val json = JSONObject(m.readText())
        val mime = json.getString("mime")
        val title = json.getString("title").trim()
        if (json.getString("filename") != filename || f.length() != json.getLong("bytes") ||
            title.isBlank() || mime !in setOf("audio/mp4","audio/aac","audio/mpeg","audio/ogg","audio/webm","video/mp4","video/mp2t","video/webm")) return null
        Download(f, title, mime, json.getLong("created") / 1000L)
    }.getOrNull()

    fun find(context: Context, uri: Uri): Download? {
        val parts = uri.pathSegments
        if (uri.scheme != "content" || uri.authority != context.packageName + ".savedmedia" ||
            parts.size != 2 || parts[0] != "download") return null
        return roots(context).firstNotNullOfOrNull { read(it, parts[1]) }
    }

    @android.annotation.TargetApi(29)
    fun list(context: Context): List<Map<String, Any>> {
        if (Build.VERSION.SDK_INT < 29) return emptyList()
        val records = mutableListOf<Map<String, Any>>()
        for ((path, kind, origin) in listOf(
            Triple("Movies/연세중앙교회 녹화/", "video", "recording"),
            Triple("Music/연세중앙교회 녹음/", "audio", "recording"),
            Triple("Music/로고스박스 편집/", "audio", "edited"),
        )) {
            val content: (String) -> Uri = if (kind == "video")
                { volume -> MediaStore.Video.Media.getContentUri(volume) }
            else { volume -> MediaStore.Audio.Media.getContentUri(volume) }
            val fields = arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME,
                MediaStore.MediaColumns.DATE_ADDED, MediaStore.MediaColumns.VOLUME_NAME, MediaStore.MediaColumns.SIZE)
            val where = "${MediaStore.MediaColumns.RELATIVE_PATH} = ? AND ${MediaStore.MediaColumns.OWNER_PACKAGE_NAME} = ? AND ${MediaStore.MediaColumns.IS_PENDING} = 0"
            val cursor = context.contentResolver.query(content(MediaStore.VOLUME_EXTERNAL), fields, where, arrayOf(path, context.packageName), null)
                ?: error("No media cursor")
            cursor.use {
                while (it.moveToNext()) {
                    val title = it.getString(1) ?: continue
                    val volume = it.getString(3) ?: continue
                    val uri = ContentUris.withAppendedId(content(volume), it.getLong(0))
                    records.add(mapOf("uri" to uri.toString(), "name" to title, "kind" to kind, "origin" to origin, "bytes" to it.getLong(4), "dateSeconds" to it.getLong(2)))
                }
            }
        }
        for (folder in roots(context)) {
            folder.listFiles()?.forEach { meta ->
                if (!meta.name.endsWith(".json")) return@forEach
                val item = read(folder, meta.name.removeSuffix(".json")) ?: return@forEach
                val uri = Uri.Builder().scheme("content").authority(context.packageName + ".savedmedia")
                    .appendPath("download").appendPath(item.file.name).build()
                records.add(mapOf("uri" to uri.toString(), "name" to item.title, "kind" to item.mime.substringBefore('/'), "origin" to "download", "bytes" to item.file.length(), "dateSeconds" to item.date))
            }
        }
        return records.distinctBy { it["uri"] }.sortedByDescending { it.getValue("dateSeconds") as Long }
    }

    @android.annotation.TargetApi(29)
    fun delete(context: Context, uriString: String): Boolean {
        if (Build.VERSION.SDK_INT < 29) return false
        val uri = Uri.parse(uriString)
        if (uri.scheme != "content") return false
        if (list(context).none { it["uri"] == uriString }) return false
        if (uri.authority == context.packageName + ".savedmedia") {
            val found = find(context, uri) ?: return false
            val meta = File(found.file.path + ".json")
            val thumb = File(found.file.path + ".thumb")
            val deleted = found.file.delete()
            meta.delete()
            thumb.delete()
            return deleted
        }
        return if (uri.authority == "media") {
            context.contentResolver.delete(uri, null, null) > 0
        } else false
    }

    @android.annotation.TargetApi(29)
    fun rename(context: Context, uriString: String, newNameRaw: String): Boolean {
        if (Build.VERSION.SDK_INT < 29) return false
        val cleaned = newNameRaw.trim().replace(Regex("[/\\\\:*?\"<>|]"), "_").trim()
        if (cleaned.isEmpty()) return false
        val uri = Uri.parse(uriString)
        if (uri.scheme != "content") return false
        val existing = list(context).firstOrNull { it["uri"] == uriString } ?: return false
        if (uri.authority == context.packageName + ".savedmedia") {
            val found = find(context, uri) ?: return false
            val meta = File(found.file.path + ".json")
            if (!meta.isFile) return false
            val json = JSONObject(meta.readText())
            json.put("title", cleaned.take(120))
            meta.writeText(json.toString())
            return true
        }
        if (uri.authority == "media") {
            val oldName = existing["name"]?.toString().orEmpty()
            val dot = oldName.lastIndexOf('.')
            val ext = if (dot > 0 && dot < oldName.length - 1) oldName.substring(dot) else ""
            val finalName = if (ext.isNotEmpty() && !cleaned.endsWith(ext, ignoreCase = true)) {
                cleaned.take(120 - ext.length) + ext
            } else {
                cleaned.take(120)
            }
            val values = ContentValues().apply {
                put(MediaStore.MediaColumns.DISPLAY_NAME, finalName)
            }
            return context.contentResolver.update(uri, values, null, null) > 0
        }
        return false
    }
}

class SavedDownloadProvider : ContentProvider() {
    override fun onCreate() = true
    private fun find(uri: Uri) = context?.let { SavedMedia.find(it, uri) }
    override fun getType(uri: Uri) = find(uri)?.mime
    override fun openFile(uri: Uri, mode: String): ParcelFileDescriptor {
        if (mode != "r") throw FileNotFoundException("Read only")
        return ParcelFileDescriptor.open(find(uri)?.file ?: throw FileNotFoundException(), ParcelFileDescriptor.MODE_READ_ONLY)
    }
    override fun query(uri: Uri, projection: Array<out String>?, selection: String?, selectionArgs: Array<out String>?, sortOrder: String?): Cursor? {
        val f = find(uri) ?: return null
        val cols = projection ?: arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE)
        return MatrixCursor(cols).apply {
            addRow(cols.map { when (it) { OpenableColumns.DISPLAY_NAME -> f.title; OpenableColumns.SIZE -> f.file.length(); else -> null } })
        }
    }
    override fun insert(uri: Uri, values: ContentValues?): Uri? = null
    override fun update(uri: Uri, values: ContentValues?, selection: String?, selectionArgs: Array<out String>?) = 0
    override fun delete(uri: Uri, selection: String?, selectionArgs: Array<out String>?) = 0
}
