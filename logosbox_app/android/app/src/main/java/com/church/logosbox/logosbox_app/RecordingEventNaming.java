package com.church.logosbox.logosbox_app;

import java.util.Locale;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * 5.26.223: Event-based live recording file name builder.
 * Format: NN_<행사 이름> YYYYMMDD<slot> (e.g. 01_설날 축복 대성회 20260216am).
 * Mirrors Dart RecordingEventNaming.
 */
public final class RecordingEventNaming {
    public static final int MAX_EVENT_NAME_LENGTH = 60;

    private static final Pattern FORBIDDEN_CHARS =
            Pattern.compile("[/\\\\:*?\"<>|\\r\\n\\t\\u0000-\\u001f]");
    private static final Pattern MULTI_SPACE = Pattern.compile("\\s+");
    private static final Pattern EDGE_DOTS = Pattern.compile("^\\.+|\\.+$");
    private static final Pattern ISO_DATE = Pattern.compile("^\\d{4}-\\d{2}-\\d{2}$");
    private static final Pattern EVENT_KEYWORD = Pattern.compile(
            "(대성회|축복성회|부흥성회|성회|부흥회|수련회|세미나|집회|컨퍼런스|특별새벽|캠프)");
    private static final Pattern LIVE_BR_PREFIX = Pattern.compile(
            "^(?:[월화수목금토일주,~·\\s]+)?(?:\\([^)]*\\d{1,2}:\\d{2}[^)]*\\)|\\d{1,2}:\\d{2}\\s*[~\\-]\\s*\\d{1,2}:\\d{2})\\s*");

    private RecordingEventNaming() {}

    public static String sanitizeEventName(String raw) {
        if (raw == null) return "";
        String out = FORBIDDEN_CHARS.matcher(raw).replaceAll(" ");
        out = MULTI_SPACE.matcher(out).replaceAll(" ").trim();
        out = EDGE_DOTS.matcher(out).replaceAll("").trim();
        if (out.length() > MAX_EVENT_NAME_LENGTH) {
            out = out.substring(0, MAX_EVENT_NAME_LENGTH).trim();
        }
        return out;
    }

    public static String extractEventFromLiveBr(String liveBr) {
        if (liveBr == null || liveBr.trim().isEmpty()) return null;
        String cleaned = liveBr.replace('\u00a0', ' ').trim();
        cleaned = LIVE_BR_PREFIX.matcher(cleaned).replaceFirst("").trim();
        if (!EVENT_KEYWORD.matcher(cleaned).find()) return null;
        String sanitized = sanitizeEventName(cleaned);
        return sanitized.isEmpty() ? null : sanitized;
    }

    /**
     * Slot rule aligned with WorshipLabel (Asia/Seoul):
     * - Sunday 4부 (15:05..18:44) -> "sun4"
     * - before 12:00 -> "am"
     * - 12:00 or later -> "pm"
     */
    public static String slotFor(int dayOfWeek, int hour, int minute) {
        if ("주일 4부예배".equals(WorshipLabel.worshipLabelFor(dayOfWeek, hour, minute))) {
            return "sun4";
        }
        return hour < 12 ? "am" : "pm";
    }

    public static boolean matchesDateRange(String isoDate, String startDate, String endDate) {
        if (isoDate == null || startDate == null || endDate == null) return false;
        if (!ISO_DATE.matcher(isoDate).matches()
                || !ISO_DATE.matcher(startDate).matches()
                || !ISO_DATE.matcher(endDate).matches()) {
            return false;
        }
        if (startDate.compareTo(endDate) > 0) return false;
        return isoDate.compareTo(startDate) >= 0 && isoDate.compareTo(endDate) <= 0;
    }

    public static int nextNumber(Iterable<String> existingFileNames, String sanitizedEventName) {
        String clean = sanitizeEventName(sanitizedEventName);
        if (clean.isEmpty()) return 1;
        Pattern prefix = Pattern.compile(
                "^(\\d{2,})_" + Pattern.quote(clean) + "(?:\\s|$)",
                Pattern.CASE_INSENSITIVE | Pattern.UNICODE_CASE);
        int count = 0;
        int maxNum = 0;
        if (existingFileNames != null) {
            for (String raw : existingFileNames) {
                if (raw == null) continue;
                String base = raw;
                int slash = Math.max(base.lastIndexOf('/'), base.lastIndexOf('\\'));
                if (slash >= 0) base = base.substring(slash + 1);
                base = base.trim();
                Matcher m = prefix.matcher(base);
                if (!m.find()) continue;
                count++;
                try {
                    int n = Integer.parseInt(m.group(1));
                    if (n > maxNum) maxNum = n;
                } catch (NumberFormatException ignored) { }
            }
        }
        return Math.max(count, maxNum) + 1;
    }

    public static String resolveEventName(
            String isoDate,
            String manualName,
            String manualStartDate,
            String manualEndDate,
            String liveBr) {
        String manualClean = sanitizeEventName(manualName);
        if (!manualClean.isEmpty() && matchesDateRange(isoDate, manualStartDate, manualEndDate)) {
            return manualClean;
        }
        return extractEventFromLiveBr(liveBr);
    }

    public static String buildEventTitle(
            int dayOfWeek,
            int year,
            int month,
            int day,
            int hour,
            int minute,
            String manualName,
            String manualStartDate,
            String manualEndDate,
            String liveBr,
            Iterable<String> existingFileNames) {
        String iso = String.format(Locale.US, "%04d-%02d-%02d", year, month, day);
        String eventName = resolveEventName(iso, manualName, manualStartDate, manualEndDate, liveBr);
        if (eventName == null || eventName.isEmpty()) return null;
        int next = nextNumber(existingFileNames, eventName);
        String compact = String.format(Locale.US, "%04d%02d%02d", year, month, day);
        String slot = slotFor(dayOfWeek, hour, minute);
        return String.format(Locale.US, "%02d_%s %s%s", next, eventName, compact, slot);
    }
}
