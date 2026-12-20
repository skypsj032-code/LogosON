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
    // Snapshot, converted file, MediaStore copy and a fixed safety margin.
    public static boolean fits(long available, long audio, long video, long incoming) {
        if (available < 100L*1024*1024 || incoming < 0 || audio < 0 || video < 0) return false;
        long reserve = available - 100L*1024*1024;
        if (incoming > reserve) return false;
        long budget = (reserve - incoming) / 3;
        return audio <= budget && video <= budget - audio && incoming <= budget - audio - video;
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
