package com.church.logosbox.logosbox_app;

import android.content.ContentUris;
import android.content.Context;
import android.database.Cursor;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.provider.MediaStore;
import org.json.JSONArray;
import org.json.JSONObject;

/** Only the phone's own, completed audio captures are exposed to the watch. */
final class WearSavedRecordings {
    private static final Uri AUDIO = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI;
    private static final String ID = MediaStore.MediaColumns._ID;
    private static final String DATE = MediaStore.MediaColumns.DATE_ADDED;
    private static final String SIZE = MediaStore.MediaColumns.SIZE;
    private static final String NAME = MediaStore.MediaColumns.DISPLAY_NAME;

    private static final String OWNED = "relative_path = ? AND owner_package_name = ? AND is_pending = 0";
    private WearSavedRecordings() {}

    static JSONObject read(Context context, String deleteKey) throws Exception {
        JSONObject reply = new JSONObject();
        if (Build.VERSION.SDK_INT < 29) {
            reply.put("files", new JSONArray());
            reply.put("notice", "휴대폰 보관함에서 녹음 파일을 확인해 주세요.");
            return reply;
        }
        if (deleteKey != null) {
            // Bind the confirmed item to its MediaStore row and snapshot,
            // and re-check its owner, path and completed status within the deletion.
            if (!deleteKey.matches("[1-9][0-9]{0,18}:[0-9]{1,19}:[0-9]{1,19}"))
                throw new IllegalArgumentException("Invalid recording key");
            String[] parts = deleteKey.split(":");
            long id = Long.parseLong(parts[0]);
            Uri chosen = ContentUris.withAppendedId(AUDIO, id);
            try {
                int removed = context.getContentResolver().delete(chosen,
                    OWNED + " AND " + DATE + " = ? AND " + SIZE + " = ?",
                    new String[]{path(), context.getPackageName(), parts[1], parts[2]});

                reply.put("notice", removed > 0 ? "녹음 파일을 삭제했어요." : "파일이 바뀌었거나 이미 삭제됐어요.");
            } catch (SecurityException unavailable) {
                reply.put("notice", "휴대폰 보관함에서 이 파일을 삭제해 주세요.");
            }
        }

        JSONArray files = new JSONArray();
        try (Cursor cursor = context.getContentResolver().query(AUDIO, new String[]{ID, DATE, SIZE, NAME},
                OWNED, new String[]{path(), context.getPackageName()}, DATE + " DESC, " + ID + " DESC")) {
            // Keep the watch list short. The phone library covers the complete archive.
            while (cursor != null && files.length() < 8 && cursor.moveToNext()) {
                String name = cursor.getString(3);
                if (name == null || name.isEmpty()) continue;
                JSONObject file = new JSONObject();
                file.put("key", cursor.getLong(0) + ":" + cursor.getLong(1) + ":" + cursor.getLong(2));
                file.put("name", name);
                files.put(file);
            }
        }
        return reply.put("files", files);
    }

    private static String path() {
        return Environment.DIRECTORY_MUSIC + "/" + "연세중앙교회 녹음" + "/";
    }
}
