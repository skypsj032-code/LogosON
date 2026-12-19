package com.church.logosbox.logosbox_app;

public class PlaybackWindowTest {
    private static void check(boolean ok) { if (!ok) throw new AssertionError(); }
    public static void main(String[] args) {
        long t = 1800000000000L;
        check(!PlaybackWindow.future(t, t));
        check(!PlaybackWindow.future(t - 1, t));
        check(PlaybackWindow.future(t + 1, t));
        check(PlaybackWindow.future(t + 25 * 3600000L, t));
        check(!PlaybackWindow.future(t + 27 * 3600000L, t));
        check(!PlaybackWindow.due(0, 0, t));
        check(!PlaybackWindow.due(t, t - 1, t));
        check(!PlaybackWindow.due(t, t, t - 1));
        check(PlaybackWindow.due(t, t, t));
        check(PlaybackWindow.due(t, t, t + 299999));
        check(!PlaybackWindow.due(t, t, t + 300000));
        System.out.println("11 playback window checks passed");
    }
}
