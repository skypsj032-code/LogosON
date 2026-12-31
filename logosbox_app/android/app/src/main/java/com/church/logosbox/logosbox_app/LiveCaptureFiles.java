package com.church.logosbox.logosbox_app;

import android.annotation.TargetApi;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.net.Uri;
import android.provider.MediaStore;

import android.database.Cursor;

import java.io.File;
import java.util.ArrayList;
import java.util.List;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.file.Files;

/** Finalizes complete app-owned live segments without touching existing media rows. */
@TargetApi(29)
public final class LiveCaptureFiles {
    private LiveCaptureFiles() {}

    public enum Kind {
        AUDIO(".m4a", "audio/mp4", "Music/연세중앙교회 녹음/", "audio/"),
        VIDEO(".mp4", "video/mp4", "Movies/연세중앙교회 녹화/", "video/");

        final String extension, mime, relativePath, trackType;
        Kind(String extension, String mime, String relativePath, String trackType) {
            this.extension = extension;
            this.mime = mime;
            this.relativePath = relativePath;
            this.trackType = trackType;
        }
    }

    /**
     * Publish a copy. The caller can retain/delete its own staging files only
     * after this returns a finalized MediaStore URI. Retrying cannot touch an
     * existing recording or the original source.
     */
    public static Uri save(Context context, CaptureJournal journal, Kind kind,
                           String titleWithoutExtension) throws IOException {
        return save(context, journal, kind, titleWithoutExtension, null);
    }

    private static void logStage(String message) {
        try { com.church.recordmod.AppLog.i("LiveCaptureFiles", message); } catch (Throwable ignored) { }
    }

    private static void logError(String message, Throwable error) {
        try { com.church.recordmod.AppLog.e("LiveCaptureFiles", message, error); } catch (Throwable ignored) { }
    }

    /**
     * 5.26.197: same as {@link #save(Context, CaptureJournal, Kind, String)} but reports
     * overall progress: copy 0..30% ("임시 파일 정리 중"), remux 30..85%
     * ("녹음 변환 중"/"영상 변환 중"), verify+publish 85..100% ("보관함에 저장 중").
     */
    public static Uri save(Context context, CaptureJournal journal, Kind kind,
                           String titleWithoutExtension, StreamFinalizer.ProgressListener progress) throws IOException {
        if (android.os.Build.VERSION.SDK_INT < 29) throw new IOException("Android 10 required");
        if (titleWithoutExtension == null || titleWithoutExtension.trim().isEmpty()
                || titleWithoutExtension.length() > 120 || titleWithoutExtension.matches(".*[/\\\\\r\n].*")) {
            throw new IOException("Invalid recording title");
        }
        File cache = context.getCacheDir();
        File stage = Files.createTempDirectory(cache.toPath(), "live-render-").toFile();
        File snapshot = new File(stage, "input.m2ts");
        File converted = new File(stage, "clip" + kind.extension);
        final long startedAt = android.os.SystemClock.elapsedRealtime();
        final String convertStage = kind == Kind.AUDIO ? "녹음 변환 중" : "영상 변환 중";
        try {
            StreamFinalizer.report(progress, "임시 파일 정리 중", 0);
            logStage("SAVE_STAGE copy kind=" + kind);
            final long[] expected = {0L};
            try {
                expected[0] = journal.committedTotalBytes();
            } catch (IOException ignored) { }
            final long[] lastAt = {0L};
            final int[] lastPct = {-1};
            journal.copyCommittedTo(snapshot.toPath(), progress == null ? null : copied -> {
                if (expected[0] <= 0) return;
                int pct = (int) Math.min(30L, copied * 30L / expected[0]);
                long now = android.os.SystemClock.elapsedRealtime();
                if (pct != lastPct[0] && (lastPct[0] < 0 || pct - lastPct[0] >= 2 || now - lastAt[0] >= 500L)) {
                    lastPct[0] = pct;
                    lastAt[0] = now;
                    StreamFinalizer.report(progress, "임시 파일 정리 중", pct);
                }
            });
            StreamFinalizer.report(progress, convertStage, 30);
            logStage("SAVE_STAGE remux kind=" + kind + " snapshotBytes=" + snapshot.length());
            StreamFinalizer.remux(snapshot, converted, kind == Kind.AUDIO, progress == null ? null
                    : (ignoredStage, pct) -> StreamFinalizer.report(progress, convertStage, 30 + pct * 55 / 100));
            StreamFinalizer.report(progress, "보관함에 저장 중", 85);
            logStage("SAVE_STAGE verify kind=" + kind + " convertedBytes=" + converted.length());
            verifyReadable(converted, kind);
            StreamFinalizer.report(progress, "보관함에 저장 중", 92);
            logStage("SAVE_STAGE publish kind=" + kind);
            Uri saved = publish(context.getContentResolver(), converted, kind, titleWithoutExtension);
            StreamFinalizer.report(progress, "보관함에 저장 중", 100);
            logStage("SAVE_PUBLISHED kind=" + kind + " elapsedMs=" + (android.os.SystemClock.elapsedRealtime() - startedAt));
            return saved;
        } catch (IOException | RuntimeException error) {
            logError("SAVE_ERROR kind=" + kind + " elapsedMs=" + (android.os.SystemClock.elapsedRealtime() - startedAt), error);
            throw error;
        } finally {
            converted.delete();
            snapshot.delete();
            stage.delete();
        }
    }

    /**
     * 5.26.225: verifies and publishes an already-muxed external file (e.g. server capture)
     * into the standard MediaStore recording/video folder without touching device capture state.
     */
    public static Uri publishExternalFile(Context context, File file, Kind kind,
                                          String titleWithoutExtension) throws IOException {
        if (android.os.Build.VERSION.SDK_INT < 29) throw new IOException("Android 10 required");
        if (context == null || file == null || !file.isFile() || kind == null) {
            throw new IOException("Missing media file");
        }
        if (titleWithoutExtension == null || titleWithoutExtension.trim().isEmpty()
                || titleWithoutExtension.length() > 120 || titleWithoutExtension.matches(".*[/\\\\\r\n].*")) {
            throw new IOException("Invalid recording title");
        }
        final long startedAt = android.os.SystemClock.elapsedRealtime();
        try {
            verifyReadable(file, kind);
            Uri saved = publish(context.getContentResolver(), file, kind, titleWithoutExtension.trim());
            logStage("EXTERNAL_PUBLISHED kind=" + kind + " elapsedMs=" + (android.os.SystemClock.elapsedRealtime() - startedAt));
            return saved;
        } catch (IOException | RuntimeException error) {
            logError("EXTERNAL_ERROR kind=" + kind + " elapsedMs=" + (android.os.SystemClock.elapsedRealtime() - startedAt), error);
            throw error;
        }
    }

    private static void verifyReadable(File file, Kind kind) throws IOException {
        if (file.length() < 128) throw new IOException("No finalized file");
        MediaExtractor extractor = new MediaExtractor();
        try {
            extractor.setDataSource(file.getAbsolutePath());
            for (int i = 0; i < extractor.getTrackCount(); i++) {
                MediaFormat track = extractor.getTrackFormat(i);
                String mime = track.getString(MediaFormat.KEY_MIME);
                if (mime == null || !mime.startsWith(kind.trackType)) continue;
                extractor.selectTrack(i);
                if (extractor.getSampleTime() >= 0 && extractor.getSampleSize() > 0
                        && (extractor.getSampleFlags() & MediaExtractor.SAMPLE_FLAG_ENCRYPTED) == 0) {
                    return;
                }
                extractor.unselectTrack(i);
            }
            throw new IOException("No readable recording samples");
        } catch (RuntimeException e) {
            throw new IOException("Cannot read the recorded media", e);
        } finally {
            extractor.release();
        }
    }

    /** 5.26.223: list existing DISPLAY_NAME values in the capture folder for event numbering. */
    public static List<String> listDisplayNames(Context context, Kind kind) {
        List<String> names = new ArrayList<>();
        if (android.os.Build.VERSION.SDK_INT < 29 || context == null || kind == null) return names;
        Uri collection = kind == Kind.AUDIO
                ? MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                : MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY);
        String[] projection = new String[]{ MediaStore.MediaColumns.DISPLAY_NAME };
        String selection = MediaStore.MediaColumns.RELATIVE_PATH + " LIKE ?";
        String[] args = new String[]{ kind.relativePath + "%" };
        try (Cursor c = context.getContentResolver().query(collection, projection, selection, args, null)) {
            if (c == null) return names;
            int idx = c.getColumnIndex(MediaStore.MediaColumns.DISPLAY_NAME);
            if (idx < 0) return names;
            while (c.moveToNext()) {
                String n = c.getString(idx);
                if (n != null && !n.trim().isEmpty()) names.add(n);
            }
        } catch (RuntimeException ignored) { }
        return names;
    }

    private static Uri publish(ContentResolver resolver, File file, Kind kind, String title) throws IOException {
        Uri collection = kind == Kind.AUDIO
                ? MediaStore.Audio.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
                : MediaStore.Video.Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY);
        ContentValues values = new ContentValues();
        values.put(MediaStore.MediaColumns.DISPLAY_NAME, title + kind.extension);
        values.put(MediaStore.MediaColumns.MIME_TYPE, kind.mime);
        values.put(MediaStore.MediaColumns.RELATIVE_PATH, kind.relativePath);
        values.put(MediaStore.MediaColumns.IS_PENDING, 1);
        Uri uri = resolver.insert(collection, values);
        if (uri == null) throw new IOException("Cannot create saved recording");
        boolean committed = false;
        try {
            try (OutputStream out = resolver.openOutputStream(uri, "w")) {
                if (out == null) throw new IOException("Cannot write saved recording");
                if (Files.copy(file.toPath(), out) != file.length()) {
                    throw new IOException("Incomplete recording write");
                }
            }
            try (var fd = resolver.openFileDescriptor(uri, "r")) {
                if (fd == null || fd.getStatSize() != file.length()) {
                    throw new IOException("Saved recording size did not match");
                }
            }
            ContentValues ready = new ContentValues();
            ready.put(MediaStore.MediaColumns.IS_PENDING, 0);
            if (resolver.update(uri, ready, null, null) != 1) throw new IOException("Cannot finalize recording");
            committed = true;
            return uri;
        } finally {
            if (!committed) {
                // This is only the fresh pending row inserted above.
                try { resolver.delete(uri, null, null); } catch (RuntimeException ignored) { }
            }
        }
    }
}
