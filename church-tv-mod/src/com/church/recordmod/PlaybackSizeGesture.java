package com.church.recordmod;

import android.view.MotionEvent;
import android.view.View;
import android.view.ViewConfiguration;

/** A swipe commits on release. Short taps still activate the original control. */
final class PlaybackSizeGesture implements View.OnTouchListener {
    private final PlaybackDragMotion motion;
    private final Runnable expand, shrink;
    private float startX, startY;
    private boolean tracking, single, moved;
    private static long lastDisabledLog;

    PlaybackSizeGesture(PlaybackDragMotion motion, Runnable expand, Runnable shrink) {
        this.motion = motion;
        this.expand = expand;
        this.shrink = shrink;
    }

    @Override public boolean onTouch(View view, MotionEvent event) {
        if (motion.isCommitting()) {
            if (event.getActionMasked() == MotionEvent.ACTION_DOWN)
                AppLog.i("LogosboxGesture", "GESTURE_BUSY committing view=" + view.getClass().getSimpleName());
            return true;
        }
        int action = event.getActionMasked();
        if (action == MotionEvent.ACTION_DOWN) {
            tracking = FullscreenPlayer.gesturesEnabled(view.getContext());
            if (!tracking) {
                long now = android.os.SystemClock.uptimeMillis();
                if (now - lastDisabledLog > 5000) {
                    lastDisabledLog = now;
                    AppLog.i("LogosboxGesture", "GESTURE_IGNORED gestures are turned off (전체화면 설정 > 제스처 끄기) view="
                        + view.getClass().getSimpleName());
                }
                return false;
            }
            motion.begin();
            startX = event.getRawX();
            startY = event.getRawY();
            single = true;
            moved = false;
            return true;
        }
        if (!tracking) return false;
        if (action == MotionEvent.ACTION_POINTER_DOWN) {
            single = false;
            motion.settle();
        }
        float dx = event.getRawX() - startX, dy = event.getRawY() - startY;
        int slop = ViewConfiguration.get(view.getContext()).getScaledTouchSlop();
        moved |= Math.max(Math.abs(dx), Math.abs(dy)) > slop;
        int direction = FullscreenGesturePolicy.resizeDirection(dx, dy, slop);
        if (action == MotionEvent.ACTION_MOVE && single && moved) {
            motion.follow(actionFor(direction) != null ? dy : 0);
        }
        if (action == MotionEvent.ACTION_CANCEL) {
            tracking = false;
            motion.settle();
        }
        if (action == MotionEvent.ACTION_UP) {
            tracking = false;
            if (single) {
                direction = FullscreenGesturePolicy.resizeDirection(dx, dy, AppleStyle.dp(view.getContext(), 48));
                Runnable target = actionFor(direction);
                if (target != null) {
                    AppLog.i("LogosboxGesture", "GESTURE_COMMIT " + (direction < 0 ? "up" : "down") + " dy=" + Math.round(dy)
                        + " view=" + view.getClass().getSimpleName());
                    motion.commit(direction, target);
                    return true;
                }
                if (moved) AppLog.i("LogosboxGesture", "GESTURE_NO_ACTION dx=" + Math.round(dx) + " dy=" + Math.round(dy)
                    + " direction=" + direction + " view=" + view.getClass().getSimpleName());
                if (!moved && view.isClickable()) view.performClick();
            }
            motion.settle();
        }
        return true;
    }

    private Runnable actionFor(int direction) {
        return direction < 0 ? expand : direction > 0 ? shrink : null;
    }

    void cancel() {
        tracking = false;
        motion.cancel();
    }
}
