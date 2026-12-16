package com.church.recordmod;

import java.net.URI;
import java.net.URISyntaxException;

final class ReplayAutoplay {
    static final int NONE = -1;
    static final int PREFERRED = -2;
    static final long DELAY_MS = 10_000;
    private long deadlineMs;

    interface GroupUrl {
        String at(int index);
    }

    static int nextIndex(String current, String preferred, int index, int size, GroupUrl urlAt) {
        if (!isOnline(current)) return NONE;
        if (isOnline(preferred) && !preferred.equals(current)) {
            for (int i = 0; i < size; i++) {
                if (preferred.equals(urlAt.at(i))) return i;
            }
            return PREFERRED;
        }
        if (index < 0 || index >= size || !current.equals(urlAt.at(index))) return NONE;
        for (int i = index + 1; i < size; i++) {
            String url = urlAt.at(i);
            if (isOnline(url) && !url.equals(current)) return i;
        }
        return NONE;
    }

    private static boolean isOnline(String url) {
        if (!PlaybackSource.supported(url) || PlaybackSource.isSaved(url)) return false;
        try { return new URI(url).getHost() != null; }
        catch (URISyntaxException ignored) { return false; }
    }

    void schedule(long nowMs) { deadlineMs = nowMs + DELAY_MS; }

    void cancel() { deadlineMs = 0; }

    long deadline() { return deadlineMs; }

    int remainingSeconds(long nowMs, boolean eligible) {
        if (!eligible) cancel();
        if (deadlineMs == 0) return NONE;
        long remaining = deadlineMs - nowMs;
        if (remaining <= 0) {
            cancel();
            return 0;
        }
        return (int)((remaining + 999) / 1000);
    }
}
