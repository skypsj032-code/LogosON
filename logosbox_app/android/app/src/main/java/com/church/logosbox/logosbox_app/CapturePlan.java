package com.church.logosbox.logosbox_app;

public final class CapturePlan {
    public static boolean valid(String source, String kind, int minutes) {
        return ("church".equals(source) || "cts".equals(source))
            && ("audio".equals(kind) || "video".equals(kind))
            && (minutes == 15 || minutes == 30 || minutes == 45 || minutes == 60);
    }

    public static String decision(long saved, long alarm, long now, boolean busy) {
        if (saved <= 0 || saved != alarm || now < saved) return "ignore";
        if (!PlaybackWindow.due(saved, alarm, now)) return "late";
        return busy ? "busy" : "start";
    }
}
