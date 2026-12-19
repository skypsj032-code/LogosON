package com.church.logosbox.logosbox_app;

import java.time.*;

public final class LiveWeek {
    // Monday is bit 0. A zero mask preserves the original one-shot alarm.
    public static long next(long now, int days, int minute, ZoneId zone) {
        if (days < 1 || days > 127 || minute < 0 || minute >= 1440) return 0;
        LocalDate start = Instant.ofEpochMilli(now).atZone(zone).toLocalDate();
        for (int i = 0; i <= 7; i++) {
            LocalDate d = start.plusDays(i);
            if ((days & (1 << (d.getDayOfWeek().getValue() - 1))) == 0) continue;
            long at = d.atTime(minute / 60, minute % 60).atZone(zone).toInstant().toEpochMilli();
            if (at > now) return at;
        }
        return 0;
    }

    public static long restore(long now, long saved, int days, int minute, ZoneId zone) {
        if (days == 0) return saved > now ? saved : 0;
        return next(now, days, minute, zone);
    }
}
