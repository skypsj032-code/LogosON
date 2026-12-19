package com.church.logosbox.logosbox_app;

import java.time.*;

public class LiveWeekTest {
    static final ZoneId Z = ZoneId.of("Asia/Seoul");
    static void check(boolean ok) { if (!ok) throw new AssertionError(); }
    public static void main(String[] args) {
        int count = 0;
        ZonedDateTime monday = ZonedDateTime.of(2026,12,28,9,0,0,0,Z);
        for (int mask = 1; mask <= 127; mask++) {
            for (int day = 0; day < 7; day++) {
                for (int delta = -1; delta <= 1; delta++) {
                    long now = monday.plusDays(day).toInstant().toEpochMilli() + delta;
                    int offset = delta < 0 ? 0 : 1;
                    while ((mask & (1 << ((day + offset) % 7))) == 0) offset++;
                    long expected = monday.plusDays(day + offset).toInstant().toEpochMilli();
                    check(LiveWeek.next(now,mask,540,Z) == expected);
                    check(LiveWeek.restore(now,now-5000,mask,540,Z) == expected);
                    count++;
                }
            }
        }
        check(LiveWeek.restore(100,101,0,-1,Z) == 101);
        check(LiveWeek.restore(100,99,0,-1,Z) == 0);
        check(LiveWeek.restore(100,100,0,-1,Z) == 0);
        check(LiveWeek.next(100,128,0,Z) == 0);
        check(LiveWeek.next(100,1,1440,Z) == 0);
        check(LiveWeek.next(100,1,-1,Z) == 0);
        System.out.println(count + " weekly cases plus restore and validation passed");
    }
}
