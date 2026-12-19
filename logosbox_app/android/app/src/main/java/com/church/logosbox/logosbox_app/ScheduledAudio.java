package com.church.logosbox.logosbox_app;

import android.app.*;
import android.content.*;
import android.media.*;
import android.net.Uri;
import android.os.*;
import android.provider.Settings;
import java.util.*;

public final class ScheduledAudio extends Service {
    private static final String KEY = "scheduled_audio";
    private static final int FLAGS = PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT;
    private static SharedPreferences prefs(Context c) {
        return c.getSharedPreferences(KEY, MODE_PRIVATE);
    }
    private static PendingIntent alarm(Context c, long at) {
        return PendingIntent.getForegroundService(c, 42,
            new Intent(c, ScheduledAudio.class).setAction("play:" + at).putExtra("at", at), FLAGS);
    }
    private static boolean allowed(AlarmManager am) {
        return Build.VERSION.SDK_INT < 31 || am.canScheduleExactAlarms();
    }
    public static Map<String,Object> command(Activity c, String op, long at, String title, String url) {
        Map<String,Object> result = new HashMap<>();
        String status = "ok";
        try {
            if (Build.VERSION.SDK_INT < 26) throw new UnsupportedOperationException();
            AlarmManager am = c.getSystemService(AlarmManager.class);
            SharedPreferences p = prefs(c);
            long now = System.currentTimeMillis(), old = p.getLong("at", 0);
            int boot = Settings.Global.getInt(c.getContentResolver(), "boot_count", -1);
            if ("cancel".equals(op)) {
                if (old > 0) am.cancel(alarm(c, old));
                p.edit().clear().apply();
            } else if ("set".equals(op)) {
                Uri uri = Uri.parse(url);
                if (!PlaybackWindow.future(at, now) || uri.getHost() == null ||
                    !("https".equals(uri.getScheme()) || "http".equals(uri.getScheme()))) {
                    status = "invalid";
                } else if (!allowed(am)) {
                    c.startActivity(new Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM,
                        Uri.parse("package:" + c.getPackageName())));
                    status = "permission";
                } else if (!c.getSystemService(NotificationManager.class).areNotificationsEnabled()) {
                    if (Build.VERSION.SDK_INT >= 33 && c.checkSelfPermission("android.permission.POST_NOTIFICATIONS") != 0)
                        c.requestPermissions(new String[]{"android.permission.POST_NOTIFICATIONS"}, 803);
                    else c.startActivity(new Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                        .putExtra(Settings.EXTRA_APP_PACKAGE, c.getPackageName()));
                    status = "notify";
                } else {
                    am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, at, alarm(c, at));
                    p.edit().putLong("at", at).putString("title", title).putString("url", url)
                        .putInt("boot", boot).apply();
                    if (old > 0 && old != at) am.cancel(alarm(c, old));
                }
            } else if ("get".equals(op) && old > now && allowed(am) && p.getInt("boot",-2) == boot) {
                result.put("at", old);
                result.put("title", p.getString("title",""));
            }
        } catch (RuntimeException e) { status = "error"; }
        result.put("status", status);
        return result;
    }

    private MediaPlayer player;
    private AudioFocusRequest focus;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private final Runnable timeout = this::stopSelf;

    @Override public IBinder onBind(Intent intent) { return null; }
    @Override public int onStartCommand(Intent intent, int flags, int id) {
        if (intent == null || "stop".equals(intent.getAction())) {
            stopSelf();
            return START_NOT_STICKY;
        }
        SharedPreferences p = prefs(this);
        long at = intent.getLongExtra("at",0);
        if (!PlaybackWindow.due(p.getLong("at",0), at, System.currentTimeMillis())) {
            if (player == null) stopSelf();
            return START_NOT_STICKY;
        }
        release();
        String url = p.getString("url","");
        String title = p.getString("title","");
        p.edit().clear().apply();
        try {
            NotificationManager nm = getSystemService(NotificationManager.class);
            nm.createNotificationChannel(new NotificationChannel(KEY, "예약 재생", NotificationManager.IMPORTANCE_LOW));
            PendingIntent stop = PendingIntent.getService(this, 43,
                new Intent(this, ScheduledAudio.class).setAction("stop"), FLAGS);
            startForeground(8342, new Notification.Builder(this, KEY)
                .setSmallIcon(android.R.drawable.ic_media_play).setContentTitle(title)
                .setContentText("로고스온 · 예약 재생").setOngoing(true)
                .addAction(new Notification.Action.Builder(android.R.drawable.ic_media_pause, "재생 중지", stop).build()).build());
            AudioAttributes attrs = new AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build();
            player = new MediaPlayer();
            MediaPlayer current = player;
            current.setWakeMode(this, PowerManager.PARTIAL_WAKE_LOCK);
            current.setAudioAttributes(attrs);
            current.setOnErrorListener((mp, what, extra) -> { if (mp == player) stopSelf(); return true; });
            current.setOnCompletionListener(mp -> { if (mp == player) stopSelf(); });
            current.setOnPreparedListener(mp -> {
                if (mp != player) return;
                handler.removeCallbacks(timeout);
                try {
                    focus = new AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                        .setAudioAttributes(attrs).setOnAudioFocusChangeListener(change -> {
                            if (change < 0 && mp == player) stopSelf();
                        }).build();
                    if (getSystemService(AudioManager.class).requestAudioFocus(focus)
                            == AudioManager.AUDIOFOCUS_REQUEST_GRANTED) mp.start();
                    else stopSelf();
                } catch (RuntimeException e) { stopSelf(); }
            });
            current.setDataSource(url);
            handler.postDelayed(timeout, 45000);
            current.prepareAsync();
        } catch (Exception e) { stopSelf(); }
        return START_NOT_STICKY;
    }
    private void release() {
        handler.removeCallbacks(timeout);
        if (player != null) { player.release(); player = null; }
        if (focus != null) { getSystemService(AudioManager.class).abandonAudioFocusRequest(focus); focus = null; }
    }
    @Override public void onDestroy() { release(); super.onDestroy(); }
}
