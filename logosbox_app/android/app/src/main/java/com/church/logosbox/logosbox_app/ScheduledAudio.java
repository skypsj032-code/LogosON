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
    private String token;
    private void report(String result) {
        if (token != null) LiveAlarm.finish(this, token, result);
        token = null;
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
        boolean queued = "queued".equals(intent.getAction());
        if (!queued && !PlaybackWindow.due(p.getLong("at",0), at, System.currentTimeMillis())) {
            if (player == null) stopSelf();
            return START_NOT_STICKY;
        }
        if (player != null) {
            if (queued) LiveAlarm.finish(this,intent.getStringExtra("token"),"busy");
            else p.edit().clear().apply();
            return START_NOT_STICKY;
        }
        token = intent.getStringExtra("token");
        String url = queued ? intent.getStringExtra("url") : p.getString("url","");
        String title = queued ? intent.getStringExtra("title") : p.getString("title","");
        if (!queued) p.edit().clear().apply();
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
            current.setOnCompletionListener(mp -> { if (mp == player) { report("played"); stopSelf(); } });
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
    @Override public void onDestroy() { report("interrupted"); release(); super.onDestroy(); }
}
