package com.church.logosbox.logosbox_app;

import java.nio.ByteBuffer;
import java.nio.ByteOrder;

public final class MediaPolicy {
    private MediaPolicy() {}
    public static int peak(ByteBuffer pcm) {
        int max = 0;
        pcm.order(ByteOrder.LITTLE_ENDIAN);
        while (pcm.remaining() >= 2) max = Math.max(max, Math.abs((int) pcm.getShort()));
        return max;
    }
    public static boolean clip(long start, long end, long durationUs) {
        return start >= 0 && end - start >= 250 && end <= durationUs / 1000 + 100;
    }
    public static boolean complete(long bytes, long declared, long cap) {
        return bytes > 0 && bytes <= cap && (declared < 0 || bytes == declared);
    }
    public static boolean canSave(long expected, long actual, String state) {
        return expected > 0 && expected == actual && "audio".equals(state);
    }
    public static boolean overlaps(int oldDays, int days, int oldMinute, int minute,
            long oldTime, long time, boolean oldPlay, boolean play) {
        if (oldPlay != play) return false;
        if (oldTime == time) return true;
        return oldDays > 0 && days > 0 && (oldDays & days) != 0 && oldMinute == minute;
    }
}
