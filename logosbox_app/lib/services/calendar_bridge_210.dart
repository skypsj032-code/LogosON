import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 5.26.210: 1-tap "캘린더 추가" through the native ACTION_INSERT calendar intent.
class CalendarBridge210 {
  static const MethodChannel _channel = MethodChannel('logoson/calendar210');

  static Future<bool> addEvent({
    required String title,
    int? beginMs,
    int? endMs,
    String location = '',
    String description = '',
  }) async {
    try {
      return await _channel.invokeMethod<bool>('insertEvent', {
            'title': title,
            'beginMs': beginMs ?? 0,
            'endMs': endMs ?? 0,
            'location': location,
            'description': description,
          }) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> addAndNotify(
    BuildContext context, {
    required String title,
    int? beginMs,
    int? endMs,
    String location = '',
    String description = '',
  }) async {
    final ok = await addEvent(
      title: title,
      beginMs: beginMs,
      endMs: endMs,
      location: location,
      description: description,
    );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(ok ? '캘린더 앱을 열었어요. 저장을 누르면 추가돼요.' : '캘린더 앱을 열 수 없어요.'),
      ));
  }

  /// Parses a worship time like "오전 11:00", "11:00", "오후 7:30" into the next
  /// occurrence on or after today. Returns null when no clock time is found.
  static DateTime? nextOccurrence(String timeText, {DateTime? now, int? weekday}) {
    final m = RegExp(r'(\d{1,2})\s*[:시]\s*(\d{1,2})?').firstMatch(timeText);
    if (m == null) return null;
    var hour = int.parse(m.group(1)!);
    final minute = int.tryParse(m.group(2) ?? '') ?? 0;
    if (hour > 23 || minute > 59) return null;
    if (timeText.contains('오후') && hour < 12) hour += 12;
    if (timeText.contains('오전') && hour == 12) hour = 0;
    final base = now ?? DateTime.now();
    var day = DateTime(base.year, base.month, base.day, hour, minute);
    if (weekday != null) {
      while (day.weekday != weekday) {
        day = day.add(const Duration(days: 1));
      }
    }
    if (!day.isAfter(base)) day = day.add(Duration(days: weekday != null ? 7 : 1));
    return day;
  }

  /// Weekday from a worship group title such as "주일예배", "수요예배", "금요철야".
  static int? weekdayFromGroup(String group) {
    if (group.contains('주일') || group.contains('주간')) return DateTime.sunday;
    if (group.contains('월')) return DateTime.monday;
    if (group.contains('화')) return DateTime.tuesday;
    if (group.contains('삼일') || group.contains('수요')) return DateTime.wednesday;
    if (group.contains('목')) return DateTime.thursday;
    if (group.contains('금')) return DateTime.friday;
    if (group.contains('토')) return DateTime.saturday;
    if (group.contains('새벽')) return null;
    return null;
  }
}

/// Small 48dp "캘린더 추가" button.
class AddToCalendarButton extends StatelessWidget {
  const AddToCalendarButton({
    super.key,
    required this.title,
    this.beginMs,
    this.endMs,
    this.location = '',
    this.description = '',
    this.compact = false,
  });

  final String title;
  final int? beginMs;
  final int? endMs;
  final String location;
  final String description;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    void onTap() => CalendarBridge210.addAndNotify(
          context,
          title: title,
          beginMs: beginMs,
          endMs: endMs,
          location: location,
          description: description,
        );
    if (compact) {
      return IconButton(
        tooltip: '캘린더 추가',
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        icon: const Icon(Icons.event_available_rounded),
        onPressed: onTap,
      );
    }
    return OutlinedButton.icon(
      style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
      icon: const Icon(Icons.event_available_rounded, size: 18),
      label: const Text('캘린더 추가'),
      onPressed: onTap,
    );
  }
}
