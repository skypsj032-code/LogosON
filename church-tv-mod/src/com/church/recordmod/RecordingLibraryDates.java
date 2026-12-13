package com.church.recordmod;

import android.content.Context;
import android.content.SharedPreferences;

/** Preserve recording-start instants after manual renames (MediaStore dates can differ). */
final class RecordingLibraryDates {
    private static final String PREFS = "logosbox_recording_library_instant_v1";

    private RecordingLibraryDates() {}

    private static SharedPreferences pref(Context c) {
        return c.getApplicationContext().getSharedPreferences(PREFS, Context.MODE_PRIVATE);
    }

    static synchronized void remember(Context c, String uri, long epochMillis) {
        if (uri == null || uri.isEmpty() || epochMillis <= 0) return;
        if (!pref(c).edit().putLong(uri, epochMillis).commit())
            AppLog.w("Logosbox", "Library recording instant was not persisted");
    }

    static synchronized Long lookup(Context c, String uri) {
        if (uri == null || uri.isEmpty()) return null;
        long value = pref(c).getLong(uri, 0L);
        return value > 0 ? value : null;
    }

    /** Original record instant for library cards: auto filename, pinned rename, else MediaStore. */
    static long displayInstant(Context c, String uri, String filename, long mediaStoreMillis) {
        Long fromName = RecordingNamePolicy.recordedInstantFromAutoName(filename);
        if (fromName != null) return fromName;
        Long pinned = lookup(c, uri);
        if (pinned != null) return pinned;
        return mediaStoreMillis > 0 ? mediaStoreMillis : 0L;
    }
}