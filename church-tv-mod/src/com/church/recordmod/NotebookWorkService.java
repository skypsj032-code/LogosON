package com.church.recordmod;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;

/** Keeps the local file work alive while the display is off or another app is visible. */
public final class NotebookWorkService extends Service {
    private static final String CHANNEL = "logosbox_notebook_file";
    private static final int PROGRESS_ID = 9250, RESULT_ID = 9251;
    // All job state is published on the main thread. The worker only reads immutable inputs.
    private static Job latest;

    static final class Job {
        final Uri source, destination;
        final String mime, name;
        NotebookMedia.Prepared ready;
        String message;
        boolean done, cancelled;
        Thread thread;

        Job(Uri source, String mime, String name, NotebookMedia.Prepared ready, Uri destination) {
            this.source = source;
            this.mime = mime;
            this.name = name;
            this.ready = ready;
            this.destination = destination;
            message = destination == null ? "보낼 음성을 준비하고 있어요. 화면을 꺼도 계속돼요."
                : "음성 파일을 저장하고 있어요. 화면을 꺼도 계속돼요.";
        }
    }

    static Job latest() { return latest; }

    static Job request(Context context, Uri source, String mime, String name,
                       NotebookMedia.Prepared ready, Uri destination) {
        if (latest != null && !latest.done) return null;
        Job previous = latest;
        Job job = new Job(source, mime, name, ready, destination);
        latest = job;
        Intent intent = new Intent(context, NotebookWorkService.class);
        if (destination != null) intent.setData(destination).addFlags(Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
        else intent.setData(source).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION);
        if (!ForegroundServiceStarts.launch(context, intent)) {
            latest = previous;
            return null;
        }
        clearNotice(context);
        return job;
    }

    static void cancel(Job job) {
        if (job != null && !job.done) {
            job.cancelled = true;
            job.message = "작업을 취소하는 중이에요.";
            if (job.thread != null) job.thread.interrupt();
        }
    }

    static void clearNotice(Context context) {
        ((NotificationManager) context.getSystemService(NOTIFICATION_SERVICE)).cancel(RESULT_ID);
    }

    @Override public void onCreate() {
        super.onCreate();
        if (Build.VERSION.SDK_INT >= 26)
            manager().createNotificationChannel(new NotificationChannel(CHANNEL, "NotebookLM 파일 준비",
                NotificationManager.IMPORTANCE_LOW));
    }

    @Override public int onStartCommand(Intent intent, int flags, int startId) {
        Job job = latest;
        if (job != null && job.thread != null) return START_NOT_STICKY;
        ForegroundServiceNotifications.promote(this, PROGRESS_ID, notification(job, true),
            ForegroundServiceNotifications.TYPE_DATA_SYNC);
        if (job == null || job.done) {
            stopSelf();
            return START_NOT_STICKY;
        }
        job.thread = new Thread(() -> runJob(job), "LogosboxNotebook");
        job.thread.start();
        if (job.cancelled) job.thread.interrupt();
        return START_NOT_STICKY;
    }

    private void runJob(Job job) {
        NotebookMedia.Prepared prepared = job.ready;
        String message;
        PowerManager power = (PowerManager) getSystemService(POWER_SERVICE);
        PowerManager.WakeLock wake = power == null ? null : power.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "Logosbox:NotebookFile");
        try {
            if (wake != null) wake.acquire(30 * 60 * 1000L);
            if (job.destination != null) {
                NotebookMedia.saveCopy(this, prepared.uri, job.destination);
                message = "음성 파일을 저장했어요. NotebookLM에서 ‘소스 추가’를 눌러 선택해 주세요.";
            } else {
                String mime = job.mime;
                if (mime.isEmpty()) mime = getContentResolver().getType(job.source);
                String name = job.name.isEmpty() ? NotebookMedia.name(this, job.source) : job.name;
                int kind = NotebookPolicy.kind(mime, name);
                if (kind == NotebookPolicy.VIDEO)
                    prepared = NotebookMedia.videoAudio(this, job.source, name);
                else if (kind == NotebookPolicy.AUDIO)
                    prepared = new NotebookMedia.Prepared(job.source, name, NotebookMedia.audioMime(mime, name),
                        NotebookMedia.size(this, job.source));
                message = prepared == null ? "재생할 수 있는 음성이나 영상 파일을 선택해 주세요."
                    : "준비한 음성을 NotebookLM으로 보낼 수 있어요.";
            }
        } catch (Exception error) {
            message = job.destination != null ? "저장을 완료하지 못했어요. 선택한 위치의 파일을 확인해 주세요."
                : "음성을 준비하지 못했어요. 다른 영상이나 녹음을 선택해 주세요.";
        } finally {
            if (wake != null && wake.isHeld()) wake.release();
        }
        NotebookMedia.Prepared result = prepared;
        String status = message;
        new Handler(Looper.getMainLooper()).post(() -> finishJob(job, result, status));
    }

    private void finishJob(Job job, NotebookMedia.Prepared result, String message) {
        if (job.cancelled) {
            if (job.destination == null && result != null && result.temporary != null) result.temporary.delete();
            job.message = job.destination == null ? "음성 준비를 취소했어요."
                : "저장을 취소했어요. 선택한 위치에 일부 파일이 남았는지 확인해 주세요.";
        } else {
            job.ready = result;
            job.message = message;
        }
        job.done = true;
        job.thread = null;
        stopForeground(true);
        if (!job.cancelled) manager().notify(RESULT_ID, notification(job, false));
        stopSelf();
    }

    private NotificationManager manager() {
        return (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
    }

    private Notification notification(Job job, boolean running) {
        Intent open = new Intent(this, NotebookShareActivity.class)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        if (job != null && job.done) {
            open.putExtra("notebook_work_message", job.message);
            if (job.ready != null) {
                open.putExtra("notebook_ready_uri", job.ready.uri.toString());
                open.putExtra("notebook_ready_name", job.ready.name);
                open.putExtra("notebook_ready_mime", job.ready.mime);
                open.putExtra("notebook_ready_bytes", job.ready.bytes);
            }
        }
        open = FlutterNotificationRoute.open(this, "notebook", open);
        int flags = PendingIntent.FLAG_UPDATE_CURRENT;
        if (Build.VERSION.SDK_INT >= 23) flags |= PendingIntent.FLAG_IMMUTABLE;
        PendingIntent action = PendingIntent.getActivity(this, running ? PROGRESS_ID : RESULT_ID, open, flags);
        Notification.Builder notice = Build.VERSION.SDK_INT >= 26 ? new Notification.Builder(this, CHANNEL)
            : new Notification.Builder(this).setPriority(Notification.PRIORITY_LOW);
        return notice.setSmallIcon(android.R.drawable.stat_sys_upload)
            .setContentTitle("NotebookLM 파일 준비")
            .setContentText(job == null ? "음성 파일을 확인하고 있어요." : job.message)
            .setContentIntent(action).setOnlyAlertOnce(true).setOngoing(running).setAutoCancel(!running)
            .setVisibility(Notification.VISIBILITY_PRIVATE).build();
    }

    @Override public void onTimeout(int startId, int fgsType) {
        AppLog.w("LogosboxNotebook", "FGS_TIMEOUT type=" + fgsType);
        Job job = latest;
        if (job != null && !job.done) {
            job.cancelled = true;
            Thread thread = job.thread;
            if (thread != null) thread.interrupt();
        }
        if (Build.VERSION.SDK_INT >= 24) stopForeground(STOP_FOREGROUND_REMOVE);
        else stopForeground(true);
        stopSelf(startId);
    }

    @Override public IBinder onBind(Intent intent) { return null; }
}
