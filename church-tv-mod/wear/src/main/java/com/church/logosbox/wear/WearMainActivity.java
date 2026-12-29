package com.church.logosbox.wear;

import android.Manifest;
import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.res.ColorStateList;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.RippleDrawable;
import android.os.Bundle;
import android.os.VibrationEffect;
import android.os.Vibrator;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.InputDevice;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;
import android.widget.Button;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import com.google.android.gms.wearable.CapabilityClient;
import com.google.android.gms.wearable.Node;
import com.google.android.gms.wearable.Wearable;
import java.nio.charset.StandardCharsets;
import org.json.JSONObject;
import org.json.JSONArray;

public final class WearMainActivity extends Activity {
    static final String PANEL_EXTRA = "logosbox_wear_panel";
    static final String PANEL_RECORDING = "recording";
    static final String PANEL_PLAYBACK = "playback";
    private static final String PANEL_SAVED = "saved";
    private static final String PANEL_PLAYLISTS = "playlists";
    // 5.26.26: playlist commands on the existing /logosbox/recording path.
    private static final String PLAYLISTS = "playlists";
    private static final int NOTIFICATION_PERMISSION = 12;
    private static final int SURFACE = 0xff1f1a20;
    private static final int TEXT = 0xfffcf4f8;
    private static final int SECONDARY = 0xffdbc8d2;
    private static final int ACCENT = 0xfff5bfd6;
    private static final int ON_ACCENT = 0xff391226;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private final Runnable poll = () -> exchange(statusCommand());
    private ScrollView scroll;
    private TextView heading, status;
    private Button button, discard, otherPanel, saved, playlists;
    private int playlistIndex = -1;
    private int rotarySelection = 0;
    private final java.util.ArrayList<Button> rotaryItems = new java.util.ArrayList<>();
    private LinearLayout seek, controlsRow, recordings;
    private Button speedBtn;
    private String panel = PANEL_RECORDING;
    private String phone;
    private String nextAction = RecordingLink.STATUS;
    private int round;
    private boolean visible;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.setBackgroundColor(SURFACE);
        LinearLayout column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        column.setGravity(Gravity.CENTER);
        column.setPadding(dp(26), dp(28), dp(26), dp(30));
        scroll.addView(column, new ScrollView.LayoutParams(-1, -2));
        setContentView(scroll);

        heading = label("", 19, TEXT);
        heading.setTypeface(Typeface.DEFAULT, Typeface.BOLD);
        column.addView(heading, new LinearLayout.LayoutParams(-1, -2));

        status = label("휴대폰 연결 확인 중…", 13, SECONDARY);
        status.setMaxLines(3);
        status.setEllipsize(TextUtils.TruncateAt.END);
        LinearLayout.LayoutParams statusSize = new LinearLayout.LayoutParams(-1, -2);
        statusSize.topMargin = dp(7);
        column.addView(status, statusSize);

        button = action("", true);
        button.setOnClickListener(view -> exchange(nextAction));
        // 5.26.26: while recording, a long press stops and saves (prevents accidental taps).
        button.setOnLongClickListener(view -> {
            if (PANEL_RECORDING.equals(panel) && nextAction != null && nextAction.startsWith(RecordingLink.SAVE)) {
                vibrate(300);
                exchange(nextAction);
                return true;
            }
            return false;
        });
        add(column, button, 12);
        discard = action("저장 안 하고 취소", false);
        add(column, discard, 5);

        seek = new LinearLayout(this);
        Button back = action("15초 뒤로", false);
        Button forward = action("15초 앞으로", false);
        back.setOnClickListener(view -> exchange(RecordingLink.BACK));
        forward.setOnClickListener(view -> exchange(RecordingLink.FORWARD));
        LinearLayout.LayoutParams backSize = new LinearLayout.LayoutParams(0, -2, 1);
        backSize.setMarginEnd(dp(4));
        seek.addView(back, backSize);
        seek.addView(forward, new LinearLayout.LayoutParams(0, -2, 1));
        add(column, seek, 6);

        // 5.26.215: compact playback speed & volume controls on Wear OS.
        controlsRow = new LinearLayout(this);
        speedBtn = action("1.0x", false);
        Button volDown = action("음량-", false);
        Button volUp = action("음량+", false);
        speedBtn.setOnClickListener(view -> exchange(RecordingLink.SPEED));
        volDown.setOnClickListener(view -> exchange(RecordingLink.VOL_DOWN));
        volUp.setOnClickListener(view -> exchange(RecordingLink.VOL_UP));
        LinearLayout.LayoutParams speedSize = new LinearLayout.LayoutParams(0, -2, 1.15f);
        speedSize.setMarginEnd(dp(3));
        LinearLayout.LayoutParams volDownSize = new LinearLayout.LayoutParams(0, -2, 1f);
        volDownSize.setMarginEnd(dp(3));
        controlsRow.addView(speedBtn, speedSize);
        controlsRow.addView(volDown, volDownSize);
        controlsRow.addView(volUp, new LinearLayout.LayoutParams(0, -2, 1f));
        add(column, controlsRow, 5);

        recordings = new LinearLayout(this);
        recordings.setOrientation(LinearLayout.VERTICAL);
        add(column, recordings, 0);
        saved = action("저장한 녹음", false);
        saved.setOnClickListener(view -> select(PANEL_SAVED));
        add(column, saved, 6);
        playlists = action("재생목록", false);
        playlists.setOnClickListener(view -> select(PANEL_PLAYLISTS));
        add(column, playlists, 6);
        otherPanel = action("", false);
        otherPanel.setOnClickListener(view -> select(PANEL_RECORDING.equals(panel)
            ? PANEL_PLAYBACK : PANEL_RECORDING));
        add(column, otherPanel, 6);
        select(state == null ? launchPanel(getIntent()) : state.getString(PANEL_EXTRA, PANEL_RECORDING));
        requestCaptureNotificationPermission();
    }

    @Override protected void onResume() {
        super.onResume();
        visible = true;
        exchange(statusCommand());
        CaptureStateService.refresh(this);
    }

    @Override protected void onPause() {
        visible = false;
        round++;
        ui.removeCallbacksAndMessages(null);
        super.onPause();
    }

    @Override protected void onNewIntent(Intent intent) {
        super.onNewIntent(intent);
        setIntent(intent);
        select(launchPanel(intent));
    }

    @Override protected void onSaveInstanceState(Bundle state) {
        state.putString(PANEL_EXTRA, panel);
        super.onSaveInstanceState(state);
    }

    @Override public void onBackPressed() {
        if (PANEL_PLAYLISTS.equals(panel) && playlistIndex >= 0) {
            playlistIndex = -1;
            rotarySelection = 0;
            exchange(PLAYLISTS);
        } else if (PANEL_RECORDING.equals(panel)) super.onBackPressed();
        else if (PANEL_PLAYLISTS.equals(panel)) select(PANEL_RECORDING);
        else select(PANEL_RECORDING);
    }

    private void requestCaptureNotificationPermission() {
        if (Build.VERSION.SDK_INT < 33 || checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
            == PackageManager.PERMISSION_GRANTED) return;
        android.content.SharedPreferences preferences = getSharedPreferences("capture_notice", MODE_PRIVATE);
        if (preferences.getBoolean("asked", false)) return;
        preferences.edit().putBoolean("asked", true).apply();
        requestPermissions(new String[]{Manifest.permission.POST_NOTIFICATIONS}, NOTIFICATION_PERMISSION);
    }

    @Override public void onRequestPermissionsResult(int request, String[] permissions, int[] grants) {
        super.onRequestPermissionsResult(request, permissions, grants);
        if (request == NOTIFICATION_PERMISSION && grants.length > 0 && grants[0] == PackageManager.PERMISSION_GRANTED)
            CaptureStateService.refresh(this);
    }

    @Override public boolean dispatchGenericMotionEvent(MotionEvent event) {
        if (PANEL_PLAYLISTS.equals(panel) && event.isFromSource(InputDevice.SOURCE_ROTARY_ENCODER)
            && event.getActionMasked() == MotionEvent.ACTION_SCROLL && !rotaryItems.isEmpty()) {
            float axis = event.getAxisValue(MotionEvent.AXIS_SCROLL);
            if (axis != 0) {
                rotarySelection = Math.max(0, Math.min(rotaryItems.size() - 1, rotarySelection + (axis > 0 ? 1 : -1)));
                highlightRotary();
                return true;
            }
        }
        if (PANEL_PLAYBACK.equals(panel) && event.isFromSource(InputDevice.SOURCE_ROTARY_ENCODER)
            && event.getActionMasked() == MotionEvent.ACTION_SCROLL) {
            float axis = event.getAxisValue(MotionEvent.AXIS_SCROLL);
            if (axis != 0) {
                exchange(axis > 0 ? RecordingLink.VOL_UP : RecordingLink.VOL_DOWN);
                return true;
            }
        }
        if (PANEL_SAVED.equals(panel) && event.isFromSource(InputDevice.SOURCE_ROTARY_ENCODER)
            && event.getActionMasked() == MotionEvent.ACTION_SCROLL) {
            float scaled = event.getAxisValue(MotionEvent.AXIS_SCROLL)
                * ViewConfiguration.get(this).getScaledVerticalScrollFactor();
            int delta = Math.round(-scaled);
            if (delta != 0 && scroll.canScrollVertically(delta)) {
                scroll.scrollBy(0, delta);
                return true;
            }
        }
        return super.dispatchGenericMotionEvent(event);
    }

    private static String launchPanel(Intent intent) {
        return PANEL_PLAYBACK.equals(intent.getStringExtra(PANEL_EXTRA)) ? PANEL_PLAYBACK : PANEL_RECORDING;
    }

    private String statusCommand() {
        if (PANEL_PLAYLISTS.equals(panel)) return playlistIndex < 0 ? PLAYLISTS : "plist:" + playlistIndex;
        return PANEL_SAVED.equals(panel) ? RecordingLink.SAVED : RecordingLink.STATUS;
    }

    private void select(String next) {
        panel = next;
        button.setOnClickListener(view -> exchange(nextAction));
        boolean playback = PANEL_PLAYBACK.equals(panel);
        boolean library = PANEL_SAVED.equals(panel);
        boolean lists = PANEL_PLAYLISTS.equals(panel);
        heading.setText(playback ? "휴대폰 재생" : library ? "저장한 녹음" : lists ? "재생목록" : "휴대폰 녹음");
        otherPanel.setText(playback || library || lists ? "녹음 제어" : "재생 제어");
        playlistIndex = -1;
        rotarySelection = 0;
        rotaryItems.clear();
        recordings.removeAllViews();
        scroll.scrollTo(0, 0);
        clearOptions();
        show("휴대폰 연결 확인 중…", "연결 중", null);
        exchange(statusCommand());
    }

    private void clearOptions() {
        discard.setVisibility(View.GONE);
        seek.setVisibility(View.GONE);
        if (controlsRow != null) controlsRow.setVisibility(View.GONE);
        saved.setVisibility(View.GONE);
        if (playlists != null) playlists.setVisibility(PANEL_RECORDING.equals(panel) ? View.VISIBLE : View.GONE);
    }

    private Button action(String text, boolean primary) {
        Button action = new Button(this);
        action.setText(text);
        action.setAllCaps(false);
        action.setTextSize(14);
        action.setTextColor(primary ? ON_ACCENT : TEXT);
        action.setMinWidth(0);
        action.setMinimumWidth(0);
        action.setPadding(dp(7), 0, dp(7), 0);
        action.setMinimumHeight(dp(48));
        GradientDrawable shape = new GradientDrawable();
        shape.setColor(primary ? ACCENT : 0xff3f303b);
        shape.setCornerRadius(dp(25));
        action.setBackground(new RippleDrawable(ColorStateList.valueOf(0x33ffffff), shape, null));
        action.setStateListAnimator(null);
        return action;
    }

    private void add(LinearLayout parent, View child, int margin) {
        LinearLayout.LayoutParams size = new LinearLayout.LayoutParams(-1, -2);
        size.topMargin = dp(margin);
        parent.addView(child, size);
    }

    private TextView label(String value, int size, int color) {
        TextView text = new TextView(this);
        text.setText(value);
        text.setTextSize(size);
        text.setTextColor(color);
        text.setGravity(Gravity.CENTER);
        return text;
    }

    private int dp(int size) {
        return Math.round(size * getResources().getDisplayMetrics().density);
    }

    private void show(String info, String title, String action) {
        status.setText(info);
        button.setText(title);
        button.setVisibility(title.isEmpty() ? View.GONE : View.VISIBLE);
        nextAction = action;
        button.setEnabled(action != null);
        button.setAlpha(action == null ? .55f : 1);
    }

    private void exchange(String action) {
        if (!visible || action == null) return;
        final int ticket = ++round;
        ui.removeCallbacksAndMessages(null);
        if (!statusCommand().equals(action)) {
            clearOptions();
            recordings.removeAllViews();
            show("휴대폰 응답 확인 중…", "요청 중", null);
        }
        ui.postDelayed(() -> offline(ticket), 8000);
        if (phone != null) {
            send(ticket, action);
            return;
        }
        Wearable.getCapabilityClient(this).getCapability(RecordingLink.PHONE, CapabilityClient.FILTER_REACHABLE)
            .addOnSuccessListener(info -> {
                if (!current(ticket)) return;
                Node chosen = null;
                for (Node node : info.getNodes()) {
                    chosen = node;
                    if (node.isNearby()) break;
                }
                if (chosen == null) {
                    offline(ticket);
                } else {
                    phone = chosen.getId();
                    send(ticket, action);
                }
            })
            .addOnFailureListener(error -> offline(ticket));
    }

    private void send(int ticket, String action) {
        Wearable.getMessageClient(this)
            .sendRequest(phone, RecordingLink.PATH, action.getBytes(StandardCharsets.UTF_8))
            .addOnSuccessListener(raw -> {
                if (!current(ticket)) return;
                ui.removeCallbacksAndMessages(null);
                try {
                    render(new JSONObject(new String(raw, StandardCharsets.UTF_8)));
                    if (!PANEL_SAVED.equals(panel)) ui.postDelayed(poll, 2000);
                } catch (Exception error) {
                    offline(ticket);
                }
            })
            .addOnFailureListener(error -> offline(ticket));
    }

    private void render(JSONObject state) {
        clearOptions();
        if (PANEL_PLAYLISTS.equals(panel)) {
            renderPlaylists(state);
            return;
        }
        if (PANEL_PLAYBACK.equals(panel)) {
            renderPlayback(state);
            return;
        }
        if (PANEL_SAVED.equals(panel)) {
            renderSaved(state);
            return;
        }
        String kind = state.optString("state");
        String detail = state.optString("detail", "휴대폰 연결됨");
        long token = state.optLong("token");
        saved.setVisibility(state.optBoolean("canList") ? View.VISIBLE : View.GONE);
        if (state.optBoolean("queued")) {
            show(detail, "요청 확인 중", null);
        } else if (RecordingLink.AUDIO.equals(kind) && token != 0) {
            show(detail + "\n길게 눌러 종료", "중지·저장", RecordingLink.SAVE + token);
            if (state.optBoolean("canDiscard")) {
                discard.setVisibility(View.VISIBLE);
                discard.setOnClickListener(view -> confirm("녹음을 취소할까요?", "지금까지 녹음한 내용이 지워져요.",
                    "녹음 취소", RecordingLink.DISCARD + token));
            }
        } else if (RecordingLink.IDLE.equals(kind)) {
            show(detail, "녹음 시작", RecordingLink.START);
        } else if (RecordingLink.VIDEO.equals(kind) || RecordingLink.FINISHING.equals(kind)) {
            show(detail, "휴대폰 처리 중", null);
        } else {
            show(detail, "다시 연결", RecordingLink.STATUS);
        }
    }

    private void highlightRotary() {
        for (int i = 0; i < rotaryItems.size(); i++) {
            rotaryItems.get(i).setAlpha(i == rotarySelection ? 1f : 0.6f);
            if (i == rotarySelection) rotaryItems.get(i).requestFocus();
        }
        if (rotarySelection < rotaryItems.size()) {
            Button item = rotaryItems.get(rotarySelection);
            scroll.smoothScrollTo(0, Math.max(0, item.getTop() + recordings.getTop() - dp(40)));
        }
    }

    private void vibrate(long ms) {
        try {
            Vibrator v = (Vibrator) getSystemService(VIBRATOR_SERVICE);
            if (v != null && v.hasVibrator()) v.vibrate(VibrationEffect.createOneShot(ms, VibrationEffect.DEFAULT_AMPLITUDE));
        } catch (Exception ignored) {
        }
    }

    private void renderPlaylists(JSONObject state) {
        recordings.removeAllViews();
        rotaryItems.clear();
        if (playlistIndex < 0) {
            JSONArray lists = state.optJSONArray("playlists");
            if (lists == null || lists.length() == 0) {
                show("휴대폰에 저장한 재생목록이 없어요.", "다시 확인", PLAYLISTS);
                return;
            }
            show("베젤을 돌려 고르고 눌러 주세요.", "", null);
            for (int i = 0; i < lists.length(); i++) {
                JSONObject row = lists.optJSONObject(i);
                if (row == null) continue;
                final int index = i;
                Button item = action(row.optString("name") + " · " + row.optInt("count") + "편", false);
                item.setMinHeight(dp(48));
                item.setMaxLines(2);
                item.setOnClickListener(view -> {
                    playlistIndex = index;
                    rotarySelection = 0;
                    exchange("plist:" + index);
                });
                add(recordings, item, 6);
                rotaryItems.add(item);
            }
        } else {
            JSONArray songs = state.optJSONArray("songs");
            if (songs == null || songs.length() == 0) {
                show("이 재생목록에 담긴 영상이 없어요.", "목록으로", PLAYLISTS);
                button.setOnClickListener(view -> { playlistIndex = -1; exchange(PLAYLISTS); });
                return;
            }
            show("곡을 누르면 휴대폰에서 듣기 모드로 재생해요.", "", null);
            for (int i = 0; i < songs.length(); i++) {
                final int index = i;
                Button item = action(songs.optString(i), false);
                item.setMinHeight(dp(48));
                item.setMaxLines(2);
                item.setEllipsize(TextUtils.TruncateAt.END);
                item.setOnClickListener(view -> exchange("pplay:" + playlistIndex + ":" + index));
                add(recordings, item, 6);
                rotaryItems.add(item);
            }
        }
        rotarySelection = Math.min(rotarySelection, Math.max(0, rotaryItems.size() - 1));
        highlightRotary();
    }

    private String formatSpeed(double speed) {
        if (Math.abs(speed - Math.round(speed)) < 0.01) return Math.round(speed) + ".0x";
        if (Math.abs(speed * 10 - Math.round(speed * 10)) < 0.01)
            return String.format(java.util.Locale.US, "%.1fx", speed);
        return String.format(java.util.Locale.US, "%.2fx", speed);
    }

    private void renderPlayback(JSONObject state) {
        String mode = state.optString("player");
        String title = state.optString("title");
        if ("playing".equals(mode)) show(title, "일시정지", RecordingLink.PAUSE);
        else if ("paused".equals(mode)) show(title, "계속 재생", RecordingLink.RESUME);
        else if ("loading".equals(mode)) show(title, "재생 준비 중", null);
        else if (mode.isEmpty()) show("휴대폰 로고스박스를 업데이트해 주세요.", "다시 확인", RecordingLink.STATUS);
        else show("휴대폰에서 영상이나 음성을 재생해 주세요.", "다시 확인", RecordingLink.STATUS);
        seek.setVisibility(state.optBoolean("seekable") ? View.VISIBLE : View.GONE);
        boolean active = "playing".equals(mode) || "paused".equals(mode);
        if (controlsRow != null) {
            controlsRow.setVisibility(active ? View.VISIBLE : View.GONE);
            if (speedBtn != null) speedBtn.setText(formatSpeed(state.optDouble("speed", 1.0)));
        }
    }

    private void renderSaved(JSONObject state) {
        recordings.removeAllViews();
        JSONArray list = state.optJSONArray("files");
        String notice = state.optString("notice");
        if (list == null || list.length() == 0) {
            show(notice.isEmpty() ? "휴대폰에 저장된 녹음이 없어요." : notice, "다시 확인", RecordingLink.SAVED);
            return;
        }
        show(notice.isEmpty() ? "최근 녹음 파일" : notice, "", null);
        for (int i = 0; i < list.length(); i++) {
            JSONObject file = list.optJSONObject(i);
            if (file == null) continue;
            String name = file.optString("name");
            String key = file.optString("key");
            if (name.isEmpty() || key.isEmpty()) continue;
            Button item = action(name, false);
            item.setMaxLines(2);
            item.setEllipsize(TextUtils.TruncateAt.END);
            item.setContentDescription(name + " 삭제 메뉴");
            item.setOnClickListener(view -> confirm("이 녹음을 삭제할까요?",
                name + "\n휴대폰의 파일이 삭제돼요.", "삭제", RecordingLink.DELETE + key));
            add(recordings, item, 6);
        }
    }

    private void confirm(String title, String message, String action, String command) {
        new AlertDialog.Builder(this).setTitle(title).setMessage(message)
            .setNegativeButton("돌아가기", null)
            .setPositiveButton(action, (dialog, which) -> exchange(command)).show();
    }

    private boolean current(int ticket) {
        return visible && round == ticket;
    }

    private void offline(int ticket) {
        if (!current(ticket)) return;
        round++;
        phone = null;
        ui.removeCallbacksAndMessages(null);
        clearOptions();
        recordings.removeAllViews();
        show("휴대폰에 로고스박스를\n설치하고 연결해 주세요.", "다시 연결", statusCommand());
        ui.postDelayed(poll, 5000);
    }
}
