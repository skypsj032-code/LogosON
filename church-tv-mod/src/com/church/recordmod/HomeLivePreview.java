package com.church.recordmod;

import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Matrix;
import android.graphics.SurfaceTexture;
import android.graphics.drawable.InsetDrawable;
import android.graphics.drawable.RippleDrawable;
import android.media.AudioManager;
import android.media.MediaPlayer;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.Surface;
import android.view.TextureView;
import android.view.View;
import android.view.ViewConfiguration;
import android.widget.Button;
import android.widget.FrameLayout;
import android.widget.TextView;

/** Starts decoding when the user previews the live stream. */
final class HomeLivePreview extends FrameLayout implements TextureView.SurfaceTextureListener {
    static final long KEEP_PLAYING_MS = 10000;
    private static final String IDLE = "길게 눌러 무음으로 보기\n10초간 누르면 계속 재생돼요";
    private final TextureView video;
    private final TextView status;
    private final Button sound, stop;
    private final AudioManager audioManager;
    private final AudioManager.OnAudioFocusChangeListener audioFocus = change -> {
        AppLog.i("LogosboxPreview", "AUDIO_FOCUS change=" + AppLog.focusName(change) + " audible=" + this.audible
            + " live=true" + PlaybackSessionService.stateSummary());
        if (change < 0) post(() -> setSound(false));
    };
    private final int touchSlop;
    private MediaPlayer player;
    private String stream;
    private float downX, downY;
    private boolean inViewport, touching, held, continuing, audible;
    private final Runnable startHold = () -> {
        if (!touching || stream == null || !inViewport) return;
        held = true;
        setSound(false);
        retry();
    };
    private final Runnable keepPlaying = () -> {
        if (touching && held && !continuing) {
            continuing = true;
            updateControls();
            performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS);
            announceForAccessibility("계속 재생");
        }
    };

    HomeLivePreview(Context context) {
        super(context);
        audioManager = (AudioManager) context.getSystemService(Context.AUDIO_SERVICE);
        touchSlop = ViewConfiguration.get(context).getScaledTouchSlop();
        setBackground(AppleStyle.rounded(context, Color.BLACK, 12));
        setClipToOutline(true);
        video = new TextureView(context);
        video.setSurfaceTextureListener(this);
        addView(video, new LayoutParams(-1, -1));
        status = AppleStyle.label(context, IDLE, 14, Color.WHITE, true);
        status.setGravity(Gravity.CENTER);
        int space = AppleStyle.dp(context, 8);
        status.setPadding(space * 2, space, space * 2, space);
        status.setBackgroundColor(Color.BLACK);
        addView(status, new LayoutParams(-1, -1));
        sound = previewButton("소리 켜기", Gravity.END);
        sound.setOnClickListener(v -> {
            if (setSound(!audible)) {
                continuing = true;
                retry();
            }
            updateControls();
        });
        stop = previewButton("멈추기", Gravity.START);
        stop.setContentDescription("미리보기 멈추기");
        stop.setOnClickListener(v -> stopPreview());
        setContentDescription("라이브 미리보기. 길게 누르면 무음으로 재생, 탭하면 크게 보기");
        setOnLongClickListener(v -> {
            if (!inViewport || stream == null) return false;
            if (continuing) stopPreview();
            else {
                setSound(false);
                continuing = true;
                updateControls();
                retry();
            }
            return true;
        });
        setFocusable(true);
        updateControls();
    }

    private Button previewButton(String title, int edge) {
        Button button = AppleStyle.button(getContext(), title, false);
        button.setTextColor(Color.WHITE);
        button.setTextSize(12);
        Context context = getContext();
        int space = AppleStyle.dp(context, 8);
        int verticalInset = AppleStyle.dp(context, 9);
        int touchWidth = AppleStyle.dp(context, 48);
        button.setMinWidth(touchWidth);
        button.setMinimumWidth(touchWidth);
        RippleDrawable background = new RippleDrawable(ColorStateList.valueOf(0x33ffffff),
            AppleStyle.rounded(context, 0xd91c1917, 999), null);
        button.setBackground(new InsetDrawable(background, 0, verticalInset, 0, verticalInset));
        button.setPaddingRelative(space, verticalInset, space, verticalInset);
        LayoutParams layout = new LayoutParams(-2, -2, edge | Gravity.BOTTOM);
        layout.setMargins(space, 0, space, 0);
        addView(button, layout);
        return button;
    }

    void setStream(String url, boolean visible) {
        if (!android.text.TextUtils.equals(stream, url)) {
            stream = url;
            stopPreview();
        }
        if (inViewport == visible) return;
        inViewport = visible;
        if (visible) retry();
        else {
            endHold();
            setSound(false);
            release("viewport-hidden (tab/scroll)");
        }
    }

    @Override public boolean onTouchEvent(MotionEvent event) {
        switch (event.getActionMasked()) {
            case MotionEvent.ACTION_DOWN:
                if (stream == null || !inViewport) return false;
                touching = true;
                downX = event.getX();
                downY = event.getY();
                postDelayed(startHold, ViewConfiguration.getLongPressTimeout());
                postDelayed(keepPlaying, KEEP_PLAYING_MS);
                return true;
            case MotionEvent.ACTION_MOVE:
                if (Math.abs(event.getX() - downX) > touchSlop ||
                    Math.abs(event.getY() - downY) > touchSlop) endHold();
                return true;
            case MotionEvent.ACTION_UP:
                boolean tap = touching && !held;
                if (held && event.getEventTime() - event.getDownTime() >= KEEP_PLAYING_MS)
                    keepPlaying.run();
                endHold();
                if (tap) performClick();
                return true;
            case MotionEvent.ACTION_CANCEL:
            case MotionEvent.ACTION_POINTER_DOWN:
                endHold();
                return true;
            default:
                return true;
        }
    }

    private void endHold() {
        removeCallbacks(startHold);
        removeCallbacks(keepPlaying);
        touching = false;
        if (!held) return;
        held = false;
        if (!continuing) release("hold-ended");
    }

    private void stopPreview() {
        endHold();
        continuing = false;
        setSound(false);
        release("preview-stopped/stream-changed");
        updateControls();
    }

    private boolean setSound(boolean enabled) {
        if (enabled != audible) {
            if (enabled) {
                if (stream == null || !inViewport || audioManager == null) return false;
                int granted = audioManager.requestAudioFocus(audioFocus, AudioManager.STREAM_MUSIC,
                    AudioManager.AUDIOFOCUS_GAIN_TRANSIENT);
                AppLog.i("LogosboxPreview", "SOUND_ON focusRequest="
                    + (granted == AudioManager.AUDIOFOCUS_REQUEST_GRANTED ? "GRANTED" : "DENIED") + " live=true");
                if (granted != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) return false;
                PlaybackSessionService other = PlaybackSessionService.get();
                if (other != null && other.isPlaying()) {
                    AppLog.i("LogosboxPreview", "PAUSING_SESSION_FOR_PREVIEW_SOUND" + PlaybackSessionService.stateSummary());
                    other.userPause();
                }
            } else if (audioManager != null) {
                audioManager.abandonAudioFocus(audioFocus);
                AppLog.i("LogosboxPreview", "SOUND_OFF focus abandoned live=true");
            }
            audible = enabled;
            if (player != null) player.setVolume(enabled ? 1f : 0f, enabled ? 1f : 0f);
            updateControls();
        }
        return true;
    }

    private void updateControls() {
        sound.setText(audible ? "소리 끄기" : "소리 켜기");
        stop.setVisibility(continuing ? View.VISIBLE : View.GONE);
    }

    void retry() {
        if (stream == null || !inViewport || (!held && !continuing) ||
            player != null || !video.isAvailable()) return;
        try {
            AppLog.i("LogosboxPreview", "PREVIEW_START live=true audible=" + audible
                + " held=" + held + " continuing=" + continuing);
            player = new MediaPlayer();
            Surface surface = new Surface(video.getSurfaceTexture());
            try {
                player.setSurface(surface);
            } finally {
                surface.release();
            }
            status.setText("방송 연결 중…");
            player.setDataSource(stream);
            player.setVolume(audible ? 1f : 0f, audible ? 1f : 0f);
            player.setOnPreparedListener(ready -> {
                AppLog.i("LogosboxPreview", "PREVIEW_PREPARED live=true audible=" + audible);
                if (ready == player) ready.start();
            });
            player.setOnVideoSizeChangedListener((source, width, height) -> {
                if (source != player || width <= 0 || height <= 0) return;
                float viewWidth = video.getWidth(), viewHeight = video.getHeight();
                if (viewWidth <= 0 || viewHeight <= 0) return;
                float scale = Math.min(viewWidth / width, viewHeight / height);
                Matrix fit = new Matrix();
                fit.setScale(width * scale / viewWidth, height * scale / viewHeight,
                    viewWidth / 2, viewHeight / 2);
                video.setTransform(fit);
            });
            player.setOnInfoListener((source, what, extra) -> {
                if (source == player && what == MediaPlayer.MEDIA_INFO_VIDEO_RENDERING_START)
                    status.setVisibility(View.GONE);
                return false;
            });
            player.setOnErrorListener((source, what, extra) -> {
                AppLog.w("LogosboxPreview", "PREVIEW_ERROR what=" + what + " extra=" + extra + " current=" + (source == player));
                if (source == player) showUnavailable();
                return true;
            });
            player.setOnCompletionListener(source -> {
                AppLog.i("LogosboxPreview", "PREVIEW_COMPLETED current=" + (source == player));
                if (source == player) showUnavailable();
            });
            player.prepareAsync();
            AppLog.i("LogosboxPreview", "PREVIEW_PREPARE_ASYNC live=true");
        } catch (java.io.IOException | RuntimeException unavailable) {
            showUnavailable();
        }
    }

    private void release(String reason) {
        MediaPlayer previous = player;
        player = null;
        if (previous != null) AppLog.i("LogosboxPreview", "PREVIEW_RELEASE reason=" + reason + " audible=" + audible + " live=true");
        if (previous != null) previous.release();
        status.setVisibility(View.VISIBLE);
        status.setText(IDLE);
    }

    private void showUnavailable() {
        release("unavailable");
        setSound(false);
        status.setText("미리보기를 연결하지 못했어요\n탭해서 라이브 화면 열기");
    }

    @Override protected void onMeasure(int widthSpec, int heightSpec) {
        int width = MeasureSpec.getSize(widthSpec);
        super.onMeasure(widthSpec, MeasureSpec.makeMeasureSpec(width * 9 / 16, MeasureSpec.EXACTLY));
    }

    @Override public void onSurfaceTextureAvailable(SurfaceTexture texture, int width, int height) { retry(); }
    @Override public void onSurfaceTextureSizeChanged(SurfaceTexture texture, int width, int height) {}
    @Override public void onSurfaceTextureUpdated(SurfaceTexture texture) {}
    @Override public boolean onSurfaceTextureDestroyed(SurfaceTexture texture) {
        endHold();
        setSound(false);
        release("texture-destroyed");
        return true;
    }
}
