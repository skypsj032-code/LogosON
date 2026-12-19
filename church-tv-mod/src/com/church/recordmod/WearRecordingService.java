package com.church.recordmod;

import android.content.Intent;
import android.os.Handler;
import android.os.Looper;
import com.church.logosbox.wear.RecordingLink;
import com.google.android.gms.tasks.Task;
import com.google.android.gms.tasks.TaskCompletionSource;
import com.google.android.gms.tasks.Tasks;
import com.google.android.gms.wearable.WearableListenerService;
import java.nio.charset.StandardCharsets;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import org.json.JSONObject;

public final class WearRecordingService extends WearableListenerService {
    private final Handler main = new Handler(Looper.getMainLooper());
    private final ExecutorService files = Executors.newSingleThreadExecutor();

    @Override public Task<byte[]> onRequest(String nodeId, String path, byte[] payload) {
        if (!RecordingLink.PATH.equals(path) || payload == null || payload.length > 72) {
            return Tasks.forException(new IllegalArgumentException("Invalid recording request"));
        }
        String command = new String(payload, StandardCharsets.UTF_8);
        if (RecordingLink.SAVED.equals(command) || command.startsWith(RecordingLink.DELETE)) {
            return Tasks.call(files, () -> WearSavedRecordings.read(this, RecordingLink.SAVED.equals(command)
                ? null : command.substring(RecordingLink.DELETE.length())).toString().getBytes(StandardCharsets.UTF_8));
        }
        TaskCompletionSource<byte[]> reply = new TaskCompletionSource<>();
        main.post(() -> {
            try {
                reply.setResult(handleCommand(this, command));
            } catch (Exception error) {
                reply.setException(error);
            }
        });
        return reply.getTask();
    }

    @Override public void onDestroy() {
        files.shutdown();
        super.onDestroy();
    }

    public static byte[] handleCommand(android.content.Context context, String command) throws Exception {
        boolean queued = false;
        String detail = "";
        PlaybackSessionService player = PlaybackSessionService.hasSession() ? PlaybackSessionService.get() : null;
        if (RecordingLink.START.equals(command)) {
            if (!RecordingService.activeNow) {
                queued = ChurchQuickWidget.handleQuickAction(context, new Intent(ChurchQuickWidget.ACTION_AUDIO));
                detail = queued ? "휴대폰에 녹음 시작을 요청했어요." : "휴대폰에서 녹음을 시작하지 못했어요.";
            }
        } else if (command.startsWith(RecordingLink.SAVE) || command.startsWith(RecordingLink.DISCARD)) {
            boolean discard = command.startsWith(RecordingLink.DISCARD);
            long token = Long.parseLong(command.substring((discard ? RecordingLink.DISCARD : RecordingLink.SAVE).length()));
            queued = RecordingService.recordingAudioNow && RecordingService.requestFinish(token, discard);
            if (queued) detail = discard ? "휴대폰에서 녹음을 취소하고 있어요." : "휴대폰에서 녹음을 저장하고 있어요.";
            else if (RecordingService.recordingAudioNow && !RecordingService.finishingNow)
                detail = "녹음 상태가 바뀌었어요. 버튼을 다시 눌러 주세요.";
        } else if (RecordingLink.PAUSE.equals(command)) {
            if (player != null) player.userPause();
        } else if (RecordingLink.RESUME.equals(command)) {
            if (player != null && player.isPausedByUser()) player.userResume();
        } else if (RecordingLink.BACK.equals(command) || RecordingLink.FORWARD.equals(command)) {
            if (canSeek(player)) {
                int offset = RecordingLink.BACK.equals(command) ? -15000 : 15000;
                player.seek(Math.max(0, Math.min(player.getDuration(), player.getPosition() + offset)));
            }
        } else if (!RecordingLink.STATUS.equals(command)) {
            throw new IllegalArgumentException("Unknown recording command");
        }

        boolean active = RecordingService.activeNow;
        String state = RecordingService.finishingNow ? RecordingLink.FINISHING : !active
            ? RecordingLink.IDLE : RecordingService.recordingAudioNow
            ? RecordingLink.AUDIO : RecordingLink.VIDEO;
        if (detail.isEmpty()) {
            detail = RecordingService.widgetStatus();
            if (detail.isEmpty()) detail = active ? "휴대폰 녹음 확인 중…" : "휴대폰 연결됨";
        }
        JSONObject reply = new JSONObject();
        reply.put("state", state);
        reply.put("detail", detail);
        reply.put("token", active ? RecordingService.captureToken() : 0);
        reply.put("queued", queued);
        reply.put("canDiscard", true);
        reply.put("canList", android.os.Build.VERSION.SDK_INT >= 29);
        reply.put("player", player == null ? RecordingLink.IDLE : player.isPlaying() ? "playing"
            : player.isPausedByUser() ? "paused" : "loading");
        reply.put("title", player == null ? "" : player.sessionTitle());
        reply.put("seekable", canSeek(player));
        return reply.toString().getBytes(StandardCharsets.UTF_8);
    }

    private static boolean canSeek(PlaybackSessionService player) {
        return player != null && player.isPrepared() && !player.isLive() && player.getDuration() > 0;
    }
}
