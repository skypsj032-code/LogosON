package com.church.recordmod;

import android.app.Activity;
import android.view.View;
import android.os.Handler;
import android.os.Looper;
import android.widget.LinearLayout;

/** Lifecycle wrapper so secondary screens can host {@link MiniPlaybackBar} like home/library. */
final class MiniPlaybackShell {
    private final Activity activity;
    private final Handler ui = new Handler(Looper.getMainLooper());
    private MiniPlaybackBar bar;
    private final Runnable poll = new Runnable() {
        @Override public void run() {
            if (bar != null) bar.refresh();
            ui.postDelayed(this, UiPolling.MINI_PLAYER_MS);
        }
    };

    MiniPlaybackShell(Activity activity) {
        this.activity = activity;
    }

  /** Pin the bar at the bottom of a vertical root column. */
    void dock(LinearLayout root) {
        if (bar == null) bar = new MiniPlaybackBar(activity);
        if (bar.getParent() instanceof android.view.ViewGroup)
            ((android.view.ViewGroup) bar.getParent()).removeView(bar);
        root.addView(bar, new LinearLayout.LayoutParams(-1, -2));
        bar.refresh();
    }

    void onResume() {
        if (bar != null) bar.resetAfterOpen();
        ui.removeCallbacks(poll);
        ui.post(poll);
    }

    void onPause() {
        ui.removeCallbacks(poll);
    }

    void onStop() {
        if (bar != null) bar.releaseSurface();
    }
}