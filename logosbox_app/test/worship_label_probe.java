package com.church.logosbox.logosbox_app;

import java.util.Calendar;

final class WorshipLabelProbe {
    private static void check(int dayOfWeek, int hour, int minute, String expected) {
        String actual = WorshipLabel.worshipLabelFor(dayOfWeek, hour, minute);
        if (!expected.equals(actual)) {
            throw new AssertionError(
                "day=" + dayOfWeek + " " + hour + ":" + minute +
                " expected=" + expected + " actual=" + actual);
        }
    }

    public static void main(String[] args) {
        // Daily dawn worship 04:30 ~ 06:30
        check(Calendar.SUNDAY, 4, 29, "라이브");
        check(Calendar.SUNDAY, 4, 30, "새벽예배");
        check(Calendar.MONDAY, 5, 15, "새벽예배");
        check(Calendar.SATURDAY, 6, 30, "새벽예배");
        check(Calendar.SATURDAY, 6, 31, "라이브");

        // Sunday 1~5부
        check(Calendar.SUNDAY, 7, 14, "라이브");
        check(Calendar.SUNDAY, 7, 15, "주일 1부예배");
        check(Calendar.SUNDAY, 9, 14, "주일 1부예배");
        check(Calendar.SUNDAY, 9, 15, "주일 2부예배");
        check(Calendar.SUNDAY, 12, 4, "주일 2부예배");
        check(Calendar.SUNDAY, 12, 5, "주일 3부예배");
        check(Calendar.SUNDAY, 15, 4, "주일 3부예배");
        check(Calendar.SUNDAY, 15, 5, "주일 4부예배");
        check(Calendar.SUNDAY, 18, 44, "주일 4부예배");
        check(Calendar.SUNDAY, 18, 45, "주일 5부예배");
        check(Calendar.SUNDAY, 21, 30, "주일 5부예배");
        check(Calendar.SUNDAY, 21, 31, "라이브");

        // Wednesday 삼일예배
        check(Calendar.WEDNESDAY, 13, 49, "라이브");
        check(Calendar.WEDNESDAY, 13, 50, "삼일예배");
        check(Calendar.WEDNESDAY, 16, 30, "삼일예배");
        check(Calendar.WEDNESDAY, 16, 31, "라이브");
        check(Calendar.WEDNESDAY, 18, 29, "라이브");
        check(Calendar.WEDNESDAY, 18, 30, "삼일예배");
        check(Calendar.WEDNESDAY, 21, 30, "삼일예배");
        check(Calendar.WEDNESDAY, 21, 31, "라이브");

        // Friday night ~ Saturday early morning 금요철야예배
        check(Calendar.FRIDAY, 19, 59, "라이브");
        check(Calendar.FRIDAY, 20, 0, "금요철야예배");
        check(Calendar.FRIDAY, 23, 59, "금요철야예배");
        check(Calendar.SATURDAY, 0, 0, "금요철야예배");
        check(Calendar.SATURDAY, 2, 59, "금요철야예배");
        check(Calendar.SATURDAY, 3, 0, "라이브");

        // Regular weekday outside schedule -> 라이브
        check(Calendar.TUESDAY, 14, 0, "라이브");
        check(Calendar.THURSDAY, 20, 0, "라이브");
        System.out.println("WorshipLabelProbe OK (33 assertions)");
    }
}
