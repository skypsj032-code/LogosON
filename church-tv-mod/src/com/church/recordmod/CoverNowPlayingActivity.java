package com.church.recordmod;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.content.res.Configuration;
import android.graphics.Typeface;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.TextUtils;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.ImageButton;
import android.widget.LinearLayout;
import android.widget.TextView;

/** Z Flip cover: «지금 재생 중» first; idle shows live / last sermon shortcuts. */
public final class CoverNowPlayingActivity extends Activity {
    private static final String LAST_URL = "last_stream_url";
    private static final String LAST_TITLE = "last_stream_title";
    private static final String LAST_LIVE = "last_stream_live";

    private boolean renderedDark;
    private boolean resumed;
    private final Handler handler = new Handler(Looper.getMainLooper());
    private LinearLayout root;
    private LinearLayout playing;
    private LinearLayout idle;
    private TextView title;
    private TextView liveBadge;
    private final Runnable refreshUi = this::render;

    @Override public void onCreate(Bundle state) {
        renderedDark = AppleStyle.prepare(this);
        super.onCreate(state);
        AppleStyle.window(this);
        AppSettings.applyOrientation(this);
        Configuration launch=getResources().getConfiguration();
        if (!FoldableCoverScreen.isCover(launch.screenWidthDp, launch.screenHeightDp,
            launch.smallestScreenWidthDp)) {
            CoverDisplayRouting.openUnfoldedHome(this);
            return;
        }
        build();
        render();
    }

    @Override public void onResume() {
        super.onResume();
        if (AppleStyle.refreshIfChanged(this, renderedDark)) return;
        resumed = true;
        handler.removeCallbacks(refreshUi);
        handler.post(refreshUi);
    }

    @Override public void onPause() {
        resumed = false;
        handler.removeCallbacks(refreshUi);
        super.onPause();
    }

    @Override protected void onDestroy() {
        resumed = false;
        handler.removeCallbacksAndMessages(null);
        super.onDestroy();
    }

    @Override public void onConfigurationChanged(Configuration configuration) {
        super.onConfigurationChanged(configuration);
        if (!FoldableCoverScreen.isCover(configuration.screenWidthDp, configuration.screenHeightDp,
            configuration.smallestScreenWidthDp)) {
            CoverDisplayRouting.openUnfoldedHome(this);
            return;
        }
        render();
    }

    private int dp(float v) {
        return AppleStyle.dp(this, v);
    }

    private void build() {
        root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setGravity(Gravity.CENTER_HORIZONTAL);
        root.setPadding(dp(16), dp(18), dp(16), dp(18));
        root.setBackgroundColor(AppleStyle.CANVAS);
        TextView heading = AppleStyle.label(this, "지금 재생 중", 17, AppleStyle.INK, true);
        if (android.os.Build.VERSION.SDK_INT >= 28) AppleStyle.accessibilityHeading(heading);
        heading.setGravity(Gravity.CENTER);
        root.addView(heading, new LinearLayout.LayoutParams(-1, -2));
        playing = new LinearLayout(this);
        playing.setOrientation(LinearLayout.VERTICAL);
        playing.setGravity(Gravity.CENTER_HORIZONTAL);
        title = AppleStyle.label(this, "", 15, AppleStyle.INK, true);
        title.setMaxLines(1);
        title.setEllipsize(TextUtils.TruncateAt.END);
        title.setGravity(Gravity.CENTER);
        title.setPadding(dp(4), dp(10), dp(4), dp(4));
        playing.addView(title, new LinearLayout.LayoutParams(-1, -2));
        liveBadge = AppleStyle.label(this, "", 12, AppleStyle.ACCENT, true);
        liveBadge.setGravity(Gravity.CENTER);
        playing.addView(liveBadge, new LinearLayout.LayoutParams(-1, -2));
        LinearLayout transport = new LinearLayout(this);
        transport.setGravity(Gravity.CENTER);
        transport.setPadding(dp(8),dp(4),dp(8),dp(4));
        transport.setBackground(AppleStyle.cardBackground(this));
        AppleStyle.styleCardElevation(transport);
        ImageButton back = coverIconButton(LogosIcons.Icon.UNDO, "10초 뒤로");
        ImageButton toggle = coverIconButton(LogosIcons.Icon.PAUSE, "재생·일시정지");
        ImageButton forward = coverIconButton(LogosIcons.Icon.REDO, "10초 앞으로");
        transport.addView(back);
        transport.addView(toggle);
        transport.addView(forward);
        playing.addView(transport, new LinearLayout.LayoutParams(-1, -2));
        back.setOnClickListener(v -> seekBy(-10_000));
        forward.setOnClickListener(v -> seekBy(10_000));
        toggle.setOnClickListener(v -> {
            PlaybackSessionService session = PlaybackSessionService.get();
            if (session == null) return;
            if (session.isPlaying()) session.userPause();
            else session.userResume();
            render();
        });
        root.addView(playing, new LinearLayout.LayoutParams(-1, 0, 1f));
        idle = new LinearLayout(this);
        idle.setOrientation(LinearLayout.VERTICAL);
        idle.setGravity(Gravity.CENTER_HORIZONTAL);
        TextView idleHint = AppleStyle.label(this, "재생 중인 방송이 없어요", 14, AppleStyle.SECONDARY, false);
        idleHint.setGravity(Gravity.CENTER);
        idle.addView(idleHint);
        Button live = AppleStyle.button(this, "라이브 시청", true);
        live.setMinimumHeight(dp(50));
        live.setOnClickListener(v -> openLive());
        LinearLayout.LayoutParams liveP = new LinearLayout.LayoutParams(-1, -2);
        liveP.topMargin = dp(14);
        idle.addView(live, liveP);
        Button recent = AppleStyle.button(this, "최근 설교 이어듣기", false);
        AppleStyle.quietAction(recent, false);
        recent.setMinimumHeight(dp(40));
        recent.setOnClickListener(v -> openLastSermon());
        LinearLayout.LayoutParams recentP = new LinearLayout.LayoutParams(-1, -2);
        recentP.topMargin = dp(8);
        idle.addView(recent, recentP);
        Button unfold = AppleStyle.button(this, "펼쳐서 더 보기", false);
        AppleStyle.quietAction(unfold, false);
        unfold.setContentDescription("본 화면에서 홈·검색 사용");
        unfold.setOnClickListener(v -> CoverDisplayRouting.openUnfoldedHome(this));
        LinearLayout.LayoutParams unfoldP = new LinearLayout.LayoutParams(-1, -2);
        unfoldP.topMargin = dp(12);
        idle.addView(unfold, unfoldP);
        root.addView(idle, new LinearLayout.LayoutParams(-1, 0, 1f));
        setContentView(root);
    }

    private ImageButton coverIconButton(LogosIcons.Icon icon, String description) {
        ImageButton b = LogosIcons.button(this, icon, description);
        b.setMinimumHeight(dp(56));
        b.setMinimumWidth(dp(56));
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(dp(64), dp(64));
        p.leftMargin = dp(6);
        p.rightMargin = dp(6);
        b.setLayoutParams(p);
        return b;
    }

    private void render() {
        if (isFinishing() || (Build.VERSION.SDK_INT >= 17 && isDestroyed())) return;
        PlaybackSessionService session = PlaybackSessionService.get();
        boolean active = session != null && PlaybackSessionService.hasSession();
        playing.setVisibility(active ? View.VISIBLE : View.GONE);
        idle.setVisibility(active ? View.GONE : View.VISIBLE);
        if (!active) {
            String url = AppSettings.prefs(this).getString(LAST_URL, "");
            View recent = idle.getChildAt(2);
            if (recent instanceof Button)
                recent.setVisibility(url.isEmpty() ? View.GONE : View.VISIBLE);
            return;
        }
        title.setText(session.getTitle());
        boolean live = session.isLive();
        liveBadge.setText(live ? "방송 중" : FullscreenPlayer.format(session.getPosition()));
        liveBadge.setVisibility(View.VISIBLE);
        ImageButton toggle = (ImageButton) ((LinearLayout) playing.getChildAt(2)).getChildAt(1);
        LogosIcons.show(toggle, session.isPlaying() ? LogosIcons.Icon.PAUSE : LogosIcons.Icon.PLAY);
        toggle.setContentDescription(session.isPlaying() ? "일시정지" : "재생");
        View transport = playing.getChildAt(2);
        transport.setVisibility(live ? View.GONE : View.VISIBLE);
        handler.removeCallbacks(refreshUi);
        if (resumed) handler.postDelayed(refreshUi, UiPolling.MINI_PLAYER_MS);
    }

    private void seekBy(int delta) {
        PlaybackSessionService session = PlaybackSessionService.get();
        if (session == null || session.isLive()) return;
        session.seek(Math.max(0, session.getPosition() + delta));
        render();
    }

    private void openLive() {
        new Thread(() -> {
            try {
                LiveBroadcastApi.LiveInfo info = LiveBroadcastApi.current(CoverNowPlayingActivity.this);
                handler.post(() -> {
                    if (isFinishing() || (Build.VERSION.SDK_INT >= 17 && isDestroyed())) return;
                    if (info != null && info.open && info.url != null && !info.url.isEmpty())
                        PlaybackSessionService.start(this, info.url, "라이브 생방송", true, null);
                    render();
                });
            } catch (Exception error) {
                handler.post(() -> {
                    if (isFinishing() || (Build.VERSION.SDK_INT >= 17 && isDestroyed())) return;
                    android.widget.Toast.makeText(this,
                        "라이브를 확인하지 못했어요. 펼쳐서 다시 시도해 주세요.", android.widget.Toast.LENGTH_SHORT).show();
                });
            }
        }, "cover-live").start();
    }

    private void openLastSermon() {
        String url = AppSettings.prefs(this).getString(LAST_URL, "");
        String title = AppSettings.prefs(this).getString(LAST_TITLE, "최근 설교");
        boolean live = AppSettings.prefs(this).getBoolean(LAST_LIVE, false);
        if (url.isEmpty()) return;
        PlaybackSessionService.start(this, url, title, live, null);
        render();
    }

    static void rememberStream(Context context, String url, String title, boolean live) {
        if (url == null || url.isEmpty()) return;
        AppSettings.prefs(context).edit()
            .putString(LAST_URL, url)
            .putString(LAST_TITLE, title == null ? "재생 중" : title)
            .putBoolean(LAST_LIVE, live)
            .apply();
    }
}