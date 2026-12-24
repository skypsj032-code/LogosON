package com.church.recordmod;

import android.app.Activity;
import android.app.Application;
import android.os.Bundle;

/** Applies current Android window insets to every screen, including the original church UI. */
public final class LogosApp extends Application {
    @Override public void onCreate() {
        super.onCreate();
        SavedPlaybackProvider.bindAuthority(this);
        AppLogProvider.bindAuthority(this);
        AppLog.init(this);
        registerActivityLifecycleCallbacks(new ActivityLifecycleCallbacks() {
            @Override public void onActivityCreated(Activity activity, Bundle saved) {
                if (!activity.getClass().getName().startsWith("com.church.recordmod.")) return;
                activity.getWindow().getDecorView().post(() -> {
                    boolean fullscreen = activity instanceof FullscreenPlayer.OrientationOwner
                        && ((FullscreenPlayer.OrientationOwner) activity).isFullscreenPlayerActive();
                    AppleStyle.edgeToEdge(activity, fullscreen);
                });
            }
            @Override public void onActivityStarted(Activity activity) {}
            @Override public void onActivityResumed(Activity activity) {}
            @Override public void onActivityPaused(Activity activity) {}
            @Override public void onActivityStopped(Activity activity) {}
            @Override public void onActivitySaveInstanceState(Activity activity, Bundle out) {}
            @Override public void onActivityDestroyed(Activity activity) {}
        });
    }
}
