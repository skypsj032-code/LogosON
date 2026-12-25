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

    private val folders = listOf(
        Triple("Movies/연세중앙교회 녹화/", "video", "recording"),
        Triple("Music/연세중앙교회 녹음/", "audio", "recording"),
        Triple("Music/로고스박스 편집/", "audio", "edited"),
    )

    private const val IMPORT_PREFS = "imported_saved_media"
    private const val IMPORT_KEY = "uris"

    private fun granted(context: Context, permission: String) =
        context.checkSelfPermission(permission) == android.content.pm.PackageManager.PERMISSION_GRANTED

    /** Permissions that let 보관함 read media saved before a reinstall or by another package. */
    fun legacyPermissions(): Array<String> = when {
        Build.VERSION.SDK_INT >= 33 -> arrayOf("android.permission.READ_MEDIA_VIDEO", "android.permission.READ_MEDIA_AUDIO")
        Build.VERSION.SDK_INT >= 29 -> arrayOf("android.permission.READ_EXTERNAL_STORAGE")
        else -> emptyArray()
    }

    fun hasLegacyMediaPermission(context: Context): Boolean =
        legacyPermissions().all { granted(context, it) }

    private fun canReadLegacy(context: Context, kind: String): Boolean = when {
        Build.VERSION.SDK_INT >= 33 -> granted(context,
            if (kind == "video") "android.permission.READ_MEDIA_VIDEO" else "android.permission.READ_MEDIA_AUDIO")
        Build.VERSION.SDK_INT >= 29 -> granted(context, "android.permission.READ_EXTERNAL_STORAGE")
        else -> false
    }

    private fun importedUris(context: Context): List<String> =
        context.getSharedPreferences(IMPORT_PREFS, Context.MODE_PRIVATE)
            .getStringSet(IMPORT_KEY, emptySet())?.toList()?.sorted().orEmpty()

    private fun saveImported(context: Context, uris: Collection<String>) {
        context.getSharedPreferences(IMPORT_PREFS, Context.MODE_PRIVATE).edit()
            .putStringSet(IMPORT_KEY, uris.toSet()).apply()
    }

    /** 5.26.200: remember SAF documents picked with `불러오기` (read access kept via persistable permission). */
    fun addImported(context: Context, uris: List<Uri>): Int {
        val current = importedUris(context).toMutableList()
        var added = 0
        for (uri in uris) {
            if (uri.scheme != "content") continue
            runCatching {
                context.contentResolver.takePersistableUriPermission(uri, android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            if (importedInfo(context, uri) == null) continue
            if (uri.toString() !in current) {
                current.add(uri.toString())
                added++
            }
        }
        saveImported(context, current)
        return added
    }

    private fun importedInfo(context: Context, uri: Uri): Map<String, Any>? = runCatching {
        val resolver = context.contentResolver
        // Confirm the document is still readable with the persisted grant.
        resolver.openFileDescriptor(uri, "r")?.use { } ?: return null
        var name: String? = null
        var size = 0L
        var modified = 0L
        runCatching {
            resolver.query(uri, null, null, null, null)?.use { c ->
                if (c.moveToFirst()) {
                    val n = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    val z = c.getColumnIndex(OpenableColumns.SIZE)
                    val m = c.getColumnIndex(android.provider.DocumentsContract.Document.COLUMN_LAST_MODIFIED)
                    if (n >= 0 && !c.isNull(n)) name = c.getString(n)
                    if (z >= 0 && !c.isNull(z)) size = c.getLong(z)
                    if (m >= 0 && !c.isNull(m)) modified = c.getLong(m)
                }
            }
        }
        val title = name?.takeIf { it.isNotBlank() } ?: uri.lastPathSegment?.substringAfterLast('/') ?: "불러온 파일"
        val mime = runCatching { resolver.getType(uri) }.getOrNull().orEmpty()
        val ext = title.substringAfterLast('.', "").lowercase()
        val kind = when {
            mime.startsWith("video/") -> "video"
            mime.startsWith("audio/") -> "audio"
            ext in setOf("mp4", "m4v", "3gp", "mkv", "webm", "mov", "m2ts", "ts") -> "video"
            ext in setOf("m4a", "mp3", "aac", "ogg", "wav", "flac", "opus") -> "audio"
            else -> return null
        }
        mapOf("uri" to uri.toString(), "name" to title, "kind" to kind, "origin" to "imported",
            "external" to true, "bytes" to size, "dateSeconds" to modified / 1000L)
    }.getOrNull()

    @android.annotation.TargetApi(29)
    private fun queryFolder(
        context: Context,
        path: String,
        kind: String,
        origin: String,
        ownOnly: Boolean,
        out: MutableList<Map<String, Any>>,
    ) {
        val content: (String) -> Uri = if (kind == "video")
            { volume -> MediaStore.Video.Media.getContentUri(volume) }
        else { volume -> MediaStore.Audio.Media.getContentUri(volume) }
        val fields = arrayOf(MediaStore.MediaColumns._ID, MediaStore.MediaColumns.DISPLAY_NAME,
            MediaStore.MediaColumns.DATE_ADDED, MediaStore.MediaColumns.VOLUME_NAME, MediaStore.MediaColumns.SIZE,
            MediaStore.MediaColumns.OWNER_PACKAGE_NAME)
        val where = if (ownOnly)
            "${MediaStore.MediaColumns.RELATIVE_PATH} = ? AND ${MediaStore.MediaColumns.OWNER_PACKAGE_NAME} = ? AND ${MediaStore.MediaColumns.IS_PENDING} = 0"
        else "${MediaStore.MediaColumns.RELATIVE_PATH} = ? AND ${MediaStore.MediaColumns.IS_PENDING} = 0"
        val args = if (ownOnly) arrayOf(path, context.packageName) else arrayOf(path)
        val cursor = context.contentResolver.query(content(MediaStore.VOLUME_EXTERNAL), fields, where, args, null)
            ?: if (ownOnly) error("No media cursor") else return
        cursor.use {
            while (it.moveToNext()) {
                val title = it.getString(1) ?: continue
                val volume = it.getString(3) ?: continue
                val uri = ContentUris.withAppendedId(content(volume), it.getLong(0))
                val owner = if (it.isNull(5)) null else it.getString(5)
                val legacy = !ownOnly && owner != context.packageName
                val row = mutableMapOf<String, Any>("uri" to uri.toString(), "name" to title, "kind" to kind,
                    "origin" to origin, "bytes" to it.getLong(4), "dateSeconds" to it.getLong(2))
                if (legacy) {
                    row["legacy"] = true
                    row["external"] = true
                }
                out.add(row)
            }
        }
    }

    @android.annotation.TargetApi(29)
    fun list(context: Context): List<Map<String, Any>> {
        if (Build.VERSION.SDK_INT < 29) return emptyList()
        val records = mutableListOf<Map<String, Any>>()
        // Files this install owns: no permission needed.
        for ((path, kind, origin) in folders) queryFolder(context, path, kind, origin, true, records)
        // 5.26.200: older files in the same folders (before reinstall / other package), only with media read permission.
        for ((path, kind, origin) in folders) {
            if (!canReadLegacy(context, kind)) continue
            runCatching { queryFolder(context, path, kind, origin, false, records) }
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
        // 5.26.200: files the user imported with `불러오기`.
        val known = records.map { it["uri"] }.toSet()
        for (stored in importedUris(context)) {
            if (stored in known) continue
            importedInfo(context, Uri.parse(stored))?.let { records.add(it) }
        }
        return records.distinctBy { it["uri"] }.sortedByDescending { it.getValue("dateSeconds") as Long }
    }

    /** Audio/video documents directly inside a folder picked with ACTION_OPEN_DOCUMENT_TREE. */
    fun treeMedia(context: Context, tree: Uri): List<Uri> {
        runCatching {
            context.contentResolver.takePersistableUriPermission(tree, android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val children = android.provider.DocumentsContract.buildChildDocumentsUriUsingTree(
            tree, android.provider.DocumentsContract.getTreeDocumentId(tree))
        val out = mutableListOf<Uri>()
        context.contentResolver.query(children, arrayOf(
            android.provider.DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            android.provider.DocumentsContract.Document.COLUMN_MIME_TYPE,
            OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            while (c.moveToNext()) {
                val id = c.getString(0) ?: continue
                val mime = c.getString(1).orEmpty()
                val name = c.getString(2).orEmpty().lowercase()
                val media = mime.startsWith("audio/") || mime.startsWith("video/") ||
                    name.substringAfterLast('.', "") in setOf("mp4", "m4a", "mp3", "aac", "ogg", "wav", "webm", "mkv", "3gp", "m4v")
                if (media) out.add(android.provider.DocumentsContract.buildDocumentUriUsingTree(tree, id))
            }
        }
        return out
    }

    private fun isImported(context: Context, uriString: String) = uriString in importedUris(context)

    /** Removes an imported entry from 보관함 only; the user's original file is never touched. */
    private fun forgetImported(context: Context, uriString: String): Boolean {
        val current = importedUris(context)
        if (uriString !in current) return false
        saveImported(context, current - uriString)
        runCatching {
            context.contentResolver.releasePersistableUriPermission(Uri.parse(uriString), android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        return true
    }

    @android.annotation.TargetApi(29)
    fun delete(context: Context, uriString: String): Boolean {
        if (Build.VERSION.SDK_INT < 29) return false
        val uri = Uri.parse(uriString)
        if (uri.scheme != "content") return false
        if (isImported(context, uriString)) return forgetImported(context, uriString)
        val entry = list(context).firstOrNull { it["uri"] == uriString } ?: return false
        // 5.26.200: never silently delete a file owned by an earlier install or another app.
        if (entry["legacy"] == true || entry["external"] == true) return false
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
        if (existing["origin"] == "imported" || existing["legacy"] == true || existing["external"] == true) return false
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
