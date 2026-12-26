package com.church.logosbox.logosbox_app;

/**
 * 5.26.206: church live recording/capture file label by worship time slot.
 * Schedule source: app.yonsei.or.kr worship guide (Asia/Seoul).
 *   새벽예배 매일 05:10, 주일 1부 07:50, 2부 09:50, 3부 12:40, 4부 15:40, 5부 19:20,
 *   삼일 1부 수 14:30, 삼일 2부 수 19:10, 금요철야 금 20:40 (runs past midnight).
 * dayOfWeek uses java.util.Calendar constants (SUNDAY=1 .. SATURDAY=7).
 */
public final class WorshipLabel {
    public static final String LIVE = "라이브";

    private WorshipLabel() {}

    private static boolean between(int minuteOfDay, int fromHour, int fromMinute, int toHour, int toMinute) {
        int from = fromHour * 60 + fromMinute;
        int to = toHour * 60 + toMinute;
        return minuteOfDay >= from && minuteOfDay <= to;
    }

    public static String worshipLabelFor(int dayOfWeek, int hour, int minute) {
        if (hour < 0 || hour > 23 || minute < 0 || minute > 59) return LIVE;
        int t = hour * 60 + minute;
        // Daily dawn service.
        if (between(t, 4, 30, 6, 30)) return "새벽예배";
        switch (dayOfWeek) {
            case 1: // Sunday
                if (between(t, 7, 15, 9, 14)) return "주일 1부예배";
                if (between(t, 9, 15, 12, 4)) return "주일 2부예배";
                if (between(t, 12, 5, 15, 4)) return "주일 3부예배";
                if (between(t, 15, 5, 18, 44)) return "주일 4부예배";
                if (between(t, 18, 45, 21, 30)) return "주일 5부예배";
                return LIVE;
            case 4: // Wednesday
                if (between(t, 13, 50, 16, 30) || between(t, 18, 30, 21, 30)) return "삼일예배";
                return LIVE;
            case 6: // Friday
                if (between(t, 20, 0, 23, 59)) return "금요철야예배";
                return LIVE;
            case 7: // Saturday, after midnight continuation of 금요철야
                if (between(t, 0, 0, 2, 59)) return "금요철야예배";
                return LIVE;
            default:
                return LIVE;
        }
    }
}
