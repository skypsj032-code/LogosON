import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// 5.26.223: SharedPreferences key for manual church event recording naming.
/// Stored as JSON string so Android LiveCaptureService can read
/// `flutter.logoson.recording_event.v1` directly from FlutterSharedPreferences.
const String kRecordingEventPrefsKey = 'logoson.recording_event.v1';

class RecordingEventPeriod {
  const RecordingEventPeriod({
    required this.name,
    required this.startDate,
    required this.endDate,
  });

  final String name;
  final String startDate; // YYYY-MM-DD
  final String endDate; // YYYY-MM-DD

  static final RegExp _isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

  bool get isValid {
    final clean = RecordingEventNaming.sanitizeEventName(name);
    if (clean.isEmpty) return false;
    if (!_isoDate.hasMatch(startDate) || !_isoDate.hasMatch(endDate)) {
      return false;
    }
    return startDate.compareTo(endDate) <= 0;
  }

  bool matchesDate(DateTime localTime) {
    if (!isValid) return false;
    final ymd = RecordingEventNaming.isoDate(localTime);
    return ymd.compareTo(startDate) >= 0 && ymd.compareTo(endDate) <= 0;
  }

  Map<String, dynamic> toJson() => {
        'name': RecordingEventNaming.sanitizeEventName(name),
        'startDate': startDate,
        'endDate': endDate,
      };

  static RecordingEventPeriod? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final name = (raw['name'] ?? '').toString().trim();
    final startDate = (raw['startDate'] ?? '').toString().trim();
    final endDate = (raw['endDate'] ?? '').toString().trim();
    final period = RecordingEventPeriod(
      name: name,
      startDate: startDate,
      endDate: endDate,
    );
    return period.isValid ? period : null;
  }

  static RecordingEventPeriod? decode(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      return fromJson(jsonDecode(raw));
    } catch (_) {
      return null;
    }
  }

  String encode() => jsonEncode(toJson());
}

class RecordingEventStore {
  const RecordingEventStore._();

  static Future<RecordingEventPeriod?> load() async {
    final prefs = await SharedPreferences.getInstance();
    return RecordingEventPeriod.decode(prefs.getString(kRecordingEventPrefsKey));
  }

  static Future<void> save(RecordingEventPeriod period) async {
    final prefs = await SharedPreferences.getInstance();
    if (!period.isValid) {
      await prefs.remove(kRecordingEventPrefsKey);
      return;
    }
    await prefs.setString(kRecordingEventPrefsKey, period.encode());
  }

  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(kRecordingEventPrefsKey);
  }
}

/// 5.26.223: Event-based live recording file name builder.
/// Format: `NN_<행사 이름> YYYYMMDD<slot>` (e.g. `01_설날 축복 대성회 20260216am`).
/// Mirrors Android `RecordingEventNaming.java`.
class RecordingEventNaming {
  const RecordingEventNaming._();

  static const int maxEventNameLength = 60;

  static final RegExp _forbiddenChars =
      RegExp(r'[/\\:*?"<>|\r\n\t\x00-\x1f]');
  static final RegExp _multiSpace = RegExp(r'\s+');
  static final RegExp _edgeDots = RegExp(r'^\.+|\.+$');

  static final RegExp _eventKeyword = RegExp(
    r'(?:대성회|축복성회|부흥성회|성회|부흥회|수련회|세미나|집회|컨퍼런스|특별새벽|캠프)',
  );

  // Strip schedule prefix such as "월,화,수,목,금,토,주일 (04:00 ~ 07:30) "
  static final RegExp _liveBrPrefix = RegExp(
    r'^(?:[월화수목금토일주,~·\s]+)?(?:\([^)]*\d{1,2}:\d{2}[^)]*\)|\d{1,2}:\d{2}\s*[~\-]\s*\d{1,2}:\d{2})\s*',
  );

  static String sanitizeEventName(String raw) {
    var out = raw.replaceAll(_forbiddenChars, ' ');
    out = out.replaceAll(_multiSpace, ' ').trim();
    out = out.replaceAll(_edgeDots, '').trim();
    if (out.length > maxEventNameLength) {
      out = out.substring(0, maxEventNameLength).trim();
    }
    return out;
  }

  /// Derives a special church event name from `liveurl.php` `livebr` when it
  /// clearly names a special event (성회/부흥회/수련회/집회/세미나 etc.).
  /// Regular worship strings like "매일 새벽예배" return null.
  static String? extractEventFromLiveBr(String? liveBr) {
    if (liveBr == null || liveBr.trim().isEmpty) return null;
    var cleaned = liveBr.replaceAll('\u00a0', ' ').trim();
    cleaned = cleaned.replaceFirst(_liveBrPrefix, '').trim();
    if (!_eventKeyword.hasMatch(cleaned)) return null;
    final sanitized = sanitizeEventName(cleaned);
    return sanitized.isEmpty ? null : sanitized;
  }

  /// Slot rule using official 연세중앙교회 worship schedule (same window as WorshipLabel.java):
  /// - Sunday 4부 (15:05..18:44) -> `sun4`
  /// - before 12:00 -> `am`
  /// - 12:00 or later -> `pm`
  static String slotFor(DateTime localTime) {
    final minuteOfDay = localTime.hour * 60 + localTime.minute;
    if (localTime.weekday == DateTime.sunday &&
        minuteOfDay >= 15 * 60 + 5 &&
        minuteOfDay <= 18 * 60 + 44) {
      return 'sun4';
    }
    return localTime.hour < 12 ? 'am' : 'pm';
  }

  static String isoDate(DateTime localTime) {
    final y = localTime.year.toString().padLeft(4, '0');
    final m = localTime.month.toString().padLeft(2, '0');
    final d = localTime.day.toString().padLeft(2, '0');
    return '$y-$m-$d';
  }

  static String compactDate(DateTime localTime) {
    final y = localTime.year.toString().padLeft(4, '0');
    final m = localTime.month.toString().padLeft(2, '0');
    final d = localTime.day.toString().padLeft(2, '0');
    return '$y$m$d';
  }

  /// Counts existing files for [sanitizedEventName] and returns the next 1-based number.
  /// Matches `NN_<eventName> ...` (with or without extension).
  static int nextNumber(
    Iterable<String> existingFileNames,
    String sanitizedEventName,
  ) {
    final clean = sanitizeEventName(sanitizedEventName);
    if (clean.isEmpty) return 1;
    final prefix = RegExp(
      '^(\\d{2,})_${RegExp.escape(clean)}(?:\\s|\$)',
      caseSensitive: false,
    );
    var count = 0;
    var maxNum = 0;
    for (final raw in existingFileNames) {
      final base = raw.split('/').last.split('\\').last.trim();
      final m = prefix.firstMatch(base);
      if (m == null) continue;
      count++;
      final n = int.tryParse(m.group(1) ?? '') ?? 0;
      if (n > maxNum) maxNum = n;
    }
    return (count > maxNum ? count : maxNum) + 1;
  }

  /// Returns event-formatted title without extension, or null when no event applies
  /// (caller keeps the regular worship file naming unchanged).
  static String? buildEventTitle({
    required DateTime localStart,
    RecordingEventPeriod? manualEvent,
    String? liveBr,
    Iterable<String> existingFileNames = const [],
  }) {
    String? eventName;
    if (manualEvent != null && manualEvent.matchesDate(localStart)) {
      eventName = sanitizeEventName(manualEvent.name);
    } else {
      eventName = extractEventFromLiveBr(liveBr);
    }
    if (eventName == null || eventName.isEmpty) return null;

    final num = nextNumber(existingFileNames, eventName);
    final nn = num.toString().padLeft(2, '0');
    final date = compactDate(localStart);
    final slot = slotFor(localStart);
    return '${nn}_$eventName $date$slot';
  }
}
