package com.church.logosbox.logosbox_app;

import java.net.URI;
import java.util.HashMap;
import java.util.HashSet;
import java.util.Map;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/** Conservative fast path. Leave complex masters to the original HLS player. */
public final class LiveAudioPlaylist {
    private LiveAudioPlaylist() {}
    private static final Pattern ATTRIBUTE =
        Pattern.compile("([A-Z0-9-]+)=(\"[^\"]*\"|[^,\"]+)(?:,|$)");

    private static Map<String,String> attributes(String line) {
        Matcher m = ATTRIBUTE.matcher(line);
        int offset = line.indexOf(':') + 1;
        Map<String,String> fields = new HashMap<>();
        while (offset < line.length()) {
            m.region(offset, line.length());
            if (!m.lookingAt()) return null;
            String value = m.group(2);
            if (value.startsWith("\"")) value = value.substring(1, value.length()-1);
            if (fields.put(m.group(1), value) != null) return null;
            offset = m.end();
        }
        return fields;
    }

    /** Bounded probe of a known live master. Never follow a redirect or download media. */
    public static String resolve(String url) {
        javax.net.ssl.HttpsURLConnection connection = null;
        try {
            URI uri = URI.create(url);
            if (!"https".equalsIgnoreCase(uri.getScheme()) || uri.getHost() == null ||
                    uri.getUserInfo() != null || !uri.getPath().toLowerCase(java.util.Locale.ROOT).endsWith(".m3u8"))
                return null;
            connection = (javax.net.ssl.HttpsURLConnection) uri.toURL().openConnection();
            connection.setInstanceFollowRedirects(false);
            connection.setConnectTimeout(1500);
            connection.setReadTimeout(1500);
            connection.setUseCaches(false);
            if (connection.getResponseCode() != 200 || connection.getContentLength() > 131072) return null;
            long deadline = System.nanoTime() + 1500000000L;
            try (java.io.InputStream in = connection.getInputStream()) {
                byte[] bytes = new byte[131073];
                int size = 0;
                while (size < bytes.length && System.nanoTime() < deadline) {
                    int count = in.read(bytes, size, bytes.length - size);
                    if (count < 0) return choose(url, new String(bytes, 0, size, java.nio.charset.StandardCharsets.UTF_8));
                    size += count;
                }
            }
        } catch (Exception unavailable) {
            return null;
        } finally {
            if (connection != null) connection.disconnect();
        }
        return null;
    }

    public static String choose(String url, String body) {
        try {
            URI base = URI.create(url);
            if (!"https".equalsIgnoreCase(base.getScheme()) || base.getHost() == null ||
                    base.getUserInfo() != null || !body.trim().startsWith("#EXTM3U\n") &&
                    !body.trim().startsWith("#EXTM3U\r\n")) return null;
            Set<String> groups = new HashSet<>();
            String[] lines = body.split("\n");
            for (String raw : lines) {
                String line = raw.trim();
                if (line.startsWith("#EXT-X-SESSION-KEY:") || line.startsWith("#EXT-X-DEFINE:")
                        || line.startsWith("#EXT-X-KEY:")) return null;
                if (line.startsWith("#EXT-X-STREAM-INF:")) {
                    Map<String,String> a = attributes(line);
                    if (a == null || !a.containsKey("AUDIO")) return null;
                    groups.add(a.get("AUDIO"));
                }
            }
            if (groups.size() != 1) return null;
            String selected = null;
            for (String raw : lines) {
                String line = raw.trim();
                if (!line.startsWith("#EXT-X-MEDIA:")) continue;
                Map<String,String> a = attributes(line);
                if (a == null) return null;
                if (!"AUDIO".equals(a.get("TYPE")) || !groups.contains(a.get("GROUP-ID"))
                        || !"YES".equals(a.get("DEFAULT"))) continue;
                String path = a.get("URI");
                if (selected != null || path == null || path.isEmpty()) return null;
                URI resolved = base.resolve(path);
                if (!"https".equalsIgnoreCase(resolved.getScheme()) || resolved.getHost() == null ||
                        !base.getHost().equalsIgnoreCase(resolved.getHost()) ||
                        base.getPort() != resolved.getPort() || resolved.getUserInfo() != null ||
                        resolved.getFragment() != null || resolved.equals(base)) return null;
                selected = resolved.toASCIIString();
            }
            return selected;
        } catch (IllegalArgumentException invalid) {
            return null;
        }
    }
}
