package com.church.logosbox.logosbox_app;

public final class CapturePlan {
    public static boolean valid(String source, String kind, int minutes) {
        return ("church".equals(source) || "cts".equals(source))
            && ("audio".equals(kind) || "video".equals(kind))
            && (minutes == 0 || minutes == 15 || minutes == 30 || minutes == 45 || minutes == 60
                || minutes == 90 || minutes == 120 || minutes == 180);
    }

    public static boolean validScheduled(String source, String kind, int minutes) {
        return minutes > 0 && valid(source, kind, minutes);
    }

    // Capture services are independent. Only compare reservations for the same service.
    public static boolean conflicts(String a, long at, int days, int minutes,
            String b, long next, int nextDays, int nextMinutes, java.time.ZoneId zone) {
        if (a == null || !a.equals(b) || at <= 0 || next <= 0) return false;
        if (at > next) return conflicts(b, next, nextDays, nextMinutes, a, at, days, minutes, zone);
        long left = Math.max(1, minutes) * 60000L, right = Math.max(1, nextMinutes) * 60000L;
        if (next - at < left) return true;
        if (days == 0) return false;
        java.time.ZonedDateTime first = java.time.Instant.ofEpochMilli(at).atZone(zone);
        java.time.ZonedDateTime second = java.time.Instant.ofEpochMilli(next).atZone(zone);
        for (int i = 0; i <= (nextDays == 0 ? 0 : 7); i++) {
            java.time.ZonedDateTime other = second.plusDays(i);
            if (i > 0 && (nextDays & (1 << (other.getDayOfWeek().getValue()-1))) == 0) continue;
            for (int offset = -1; offset <= 1; offset++) {
                java.time.LocalDate date = other.toLocalDate().plusDays(offset);
                if ((days & (1 << (date.getDayOfWeek().getValue()-1))) == 0) continue;
                long start = date.atTime(first.toLocalTime()).atZone(zone).toInstant().toEpochMilli();
                long delta = other.toInstant().toEpochMilli() - start;
                if (start >= at && delta < left && delta > -right) return true;
            }
        }
        return false;
    }

    public static String decision(long saved, long alarm, long now, boolean busy) {
        if (saved <= 0 || saved != alarm || now < saved) return "ignore";
        if (!PlaybackWindow.due(saved, alarm, now)) return "late";
        return busy ? "busy" : "start";
    }
}
