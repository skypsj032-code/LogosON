package com.church.logosbox.logosbox_app;

import android.annotation.TargetApi;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Context;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.net.Uri;
import android.provider.MediaStore;

import java.io.File;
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
        if (android.os.Build.VERSION.SDK_INT < 29) throw new IOException("Android 10 required");
        if (titleWithoutExtension == null || titleWithoutExtension.trim().isEmpty()
                || titleWithoutExtension.length() > 120 || titleWithoutExtension.matches(".*[/\\\\\r\n].*")) {
            throw new IOException("Invalid recording title");
        }
        File cache = context.getCacheDir();
        File stage = Files.createTempDirectory(cache.toPath(), "live-render-").toFile();
        File snapshot = new File(stage, "input.m2ts");
        File converted = new File(stage, "clip" + kind.extension);
        try {
            journal.copyCommittedTo(snapshot.toPath());
            StreamFinalizer.remux(snapshot, converted, kind == Kind.AUDIO);
            verifyReadable(converted, kind);
            return publish(context.getContentResolver(), converted, kind, titleWithoutExtension);
        } finally {
            converted.delete();
            snapshot.delete();
            stage.delete();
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
