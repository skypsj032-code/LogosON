package com.church.logosbox.logosbox_app;

import java.net.URI;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Pattern;

/** Only clear, whole-segment HLS is accepted; no protection mechanisms are used. */
public final class LiveRecordingPlaylist {
    public record Segment(String key, URI uri) {}
    public record Manifest(URI variant, List<Segment> segments, boolean ended, long pollMillis) {}
    private static final Pattern BANDWIDTH = Pattern.compile("(?:^|,)BANDWIDTH=([0-9]+)(?:,|$)");

    public static URI https(URI uri) {
        if (!"https".equalsIgnoreCase(uri.getScheme()) || uri.getHost() == null || uri.getUserInfo() != null)
            throw new IllegalArgumentException("Expected HTTPS");
        return uri;
    }

    public static Manifest parse(URI base, String body) {
        String[] lines = body.trim().split("\\r?\\n");
        if (!lines[0].equals("#EXTM3U")) throw new IllegalArgumentException("Not HLS");
        for (String raw : lines) {
            String line = raw.trim();
            if ((line.startsWith("#EXT-X-KEY:") && !line.equals("#EXT-X-KEY:METHOD=NONE"))
                || line.startsWith("#EXT-X-SESSION-KEY:") || line.startsWith("#EXT-X-MAP:")
                || line.startsWith("#EXT-X-BYTERANGE:") || line.startsWith("#EXT-X-SKIP:"))
                throw new IllegalArgumentException("Unsupported broadcast");
        }
        URI variant = null;
        long best = Long.MAX_VALUE, rate = -1, seq = -1, index = 0, poll = 2000;
        boolean ended = false, hasSegment = false, hasVariant = false;
        List<Segment> segments = new ArrayList<>();
        for (String raw : lines) {
            String line = raw.trim();
            if (line.startsWith("#EXT-X-MEDIA-SEQUENCE:")) {
                seq = Long.parseLong(line.substring(22).trim());
                if (seq < 0) throw new IllegalArgumentException("Invalid sequence");
            } else if (line.startsWith("#EXT-X-TARGETDURATION:")) {
                poll = Math.max(1000L, Math.min(5000L, Long.parseLong(line.substring(22)) * 500L));
            } else if (line.startsWith("#EXT-X-STREAM-INF:")) {
                var match = BANDWIDTH.matcher(line.substring(18));
                rate = match.find() ? Long.parseLong(match.group(1)) : Long.MAX_VALUE;
                hasVariant = true;
            } else if (line.startsWith("#EXTINF:")) {
                hasSegment = true;
            } else if (line.equals("#EXT-X-ENDLIST")) {
                ended = true;
            } else if (!line.isEmpty() && !line.startsWith("#")) {
                if (hasVariant) {
                    if (variant == null || rate < best) {
                        variant = https(base.resolve(line));
                        best = rate;
                    }
                    hasVariant = false;
                } else if (hasSegment) {
                    URI url = https(base.resolve(line));
                    segments.add(new Segment(seq >= 0 ? Long.toString(Math.addExact(seq, index++)) : url.toString(), url));
                    hasSegment = false;
                }
            }
        }
        return new Manifest(variant, segments, ended, poll);
    }
}
