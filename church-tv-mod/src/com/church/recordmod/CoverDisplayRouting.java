package com.church.recordmod;

import android.app.Activity;
import android.content.Intent;
import android.content.res.Configuration;

/** Routes launch intents to cover playback shell or full home. */
final class CoverDisplayRouting {
    private CoverDisplayRouting() {}

    static Intent homeIntent(Activity activity) {
        Configuration configuration = activity.getResources().getConfiguration();
        if (FoldableCoverScreen.isCover(configuration.screenWidthDp, configuration.screenHeightDp,
            configuration.smallestScreenWidthDp))
            return new Intent(activity, CoverNowPlayingActivity.class);
        return new Intent(activity, MobileHomeActivity.class);
    }

    static boolean redirectIfNeeded(Activity activity) {
        android.content.res.Configuration configuration=activity.getResources().getConfiguration();
        if (!FoldableCoverScreen.isCover(configuration.screenWidthDp, configuration.screenHeightDp,
            configuration.smallestScreenWidthDp)) return false;
        if (activity instanceof CoverNowPlayingActivity) return false;
        LogosMotion.swap(activity, homeIntent(activity).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP));
        activity.finish();
        return true;
    }

    static void openUnfoldedHome(Activity activity) {
        Intent home = new Intent(activity, MobileHomeActivity.class);
        home.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        LogosMotion.swap(activity, home);
        if (!(activity instanceof MobileHomeActivity)) activity.finish();
    }
}