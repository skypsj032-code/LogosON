package com.church.logosbox.logosbox_app;

public final class PlaybackWindow {
    public static boolean future(long time, long now) {
        return time > now && time <= now + 26 * 3600000L;
    }
    public static boolean due(long saved, long requested, long now) {
        return saved > 0 && saved == requested && now >= saved && now - saved < 300000;
    }
}
