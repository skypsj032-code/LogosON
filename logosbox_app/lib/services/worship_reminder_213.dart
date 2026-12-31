import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// 5.26.213: 예배 10분 전 알림 categories (주일 · 수요 · 금요철야/기도회 · 새벽).
enum WorshipReminderCategory213 {
  sunday('sunday', '주일예배'),
  wednesday('wednesday', '수요예배'),
  friday('friday', '금요철야/기도회'),
  dawn('dawn', '새벽예배');

  const WorshipReminderCategory213(this.key, this.label);
  final String key;
  final String label;
}

/// One service in the official 연세중앙교회 weekly timetable.
class WorshipSlot213 {
  const WorshipSlot213(this.category, this.name, this.weekday, this.hour, this.minute);

  final WorshipReminderCategory213 category;
  final String name;

  /// DateTime.monday..sunday, or 0 for every day (새벽예배).
  final int weekday;
  final int hour;
  final int minute;
}

/// Official timetable (same source as the native WorshipLabel):
/// 새벽예배 매일 05:10 · 주일 1부 07:50, 2부 09:50, 3부 12:40, 4부 15:40, 5부 19:20 ·
/// 수요(삼일) 1부 14:30, 2부 19:10 · 금요철야 20:40.
const List<WorshipSlot213> kWorshipSlots213 = [
  WorshipSlot213(WorshipReminderCategory213.dawn, '새벽예배', 0, 5, 10),
  WorshipSlot213(WorshipReminderCategory213.sunday, '주일 1부 예배', DateTime.sunday, 7, 50),
  WorshipSlot213(WorshipReminderCategory213.sunday, '주일 2부 예배', DateTime.sunday, 9, 50),
  WorshipSlot213(WorshipReminderCategory213.sunday, '주일 3부 예배', DateTime.sunday, 12, 40),
  WorshipSlot213(WorshipReminderCategory213.sunday, '주일 4부 예배', DateTime.sunday, 15, 40),
  WorshipSlot213(WorshipReminderCategory213.sunday, '주일 5부 예배', DateTime.sunday, 19, 20),
  WorshipSlot213(WorshipReminderCategory213.wednesday, '수요 1부 예배', DateTime.wednesday, 14, 30),
  WorshipSlot213(WorshipReminderCategory213.wednesday, '수요 2부 예배', DateTime.wednesday, 19, 10),
  WorshipSlot213(WorshipReminderCategory213.friday, '금요철야예배', DateTime.friday, 20, 40),
];

const Duration kWorshipReminderLead213 = Duration(minutes: 10);

class WorshipOccurrence213 {
  const WorshipOccurrence213(this.slot, this.start);
  final WorshipSlot213 slot;
  final DateTime start;
  DateTime get reminderAt => start.subtract(kWorshipReminderLead213);
}

/// Next start of [slot] strictly after [after].
DateTime nextSlotStart213(WorshipSlot213 slot, DateTime after) {
  for (var d = 0; d <= 8; d++) {
    final day = DateTime(after.year, after.month, after.day + d, slot.hour, slot.minute);
    if (slot.weekday != 0 && day.weekday != slot.weekday) continue;
    if (day.isAfter(after)) return day;
  }
  // Unreachable for a weekly slot.
  return DateTime(after.year, after.month, after.day + 7, slot.hour, slot.minute);
}

/// Next service start (any category) after [now].
WorshipOccurrence213 nextWorship213(DateTime now) {
  WorshipOccurrence213? best;
  for (final slot in kWorshipSlots213) {
    final start = nextSlotStart213(slot, now);
    if (best == null || start.isBefore(best.start)) best = WorshipOccurrence213(slot, start);
  }
  return best!;
}

/// Next reminder (service start − 10분) for [category], strictly after [now].
WorshipOccurrence213 nextReminder213(WorshipReminderCategory213 category, DateTime now) {
  WorshipOccurrence213? best;
  for (final slot in kWorshipSlots213.where((s) => s.category == category)) {
    // The reminder must still be in the future: start > now + 10분.
    final start = nextSlotStart213(slot, now.add(kWorshipReminderLead213));
    if (best == null || start.isBefore(best.start)) best = WorshipOccurrence213(slot, start);
  }
  return best!;
}

String _two(int n) => n.toString().padLeft(2, '0');

/// e.g. "오늘 오전 7:40", "내일 오전 5:00", "주일 오전 7:40".
String formatReminderTime213(DateTime at, DateTime now) {
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(at.year, at.month, at.day);
  final diff = day.difference(today).inDays;
  const names = ['월', '화', '수', '목', '금', '토', '주일'];
  final dayLabel = diff == 0
      ? '오늘'
      : diff == 1
          ? '내일'
          : at.weekday == DateTime.sunday
              ? '주일' // 5.26.221: not '주일요일'
              : '${names[at.weekday - 1]}요일';
  final ampm = at.hour < 12 ? '오전' : '오후';
  final h12 = at.hour % 12 == 0 ? 12 : at.hour % 12;
  return '$dayLabel $ampm $h12:${_two(at.minute)}';
}

/// Native bridge to WorshipReminderScheduler213.
class WorshipReminderBridge213 {
  WorshipReminderBridge213._();
  static const MethodChannel channel = MethodChannel('logoson/worship213');

  static bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<Map<Object?, Object?>?> getSettings() => _call('getSettings');

  static Future<Map<Object?, Object?>?> setEnabled(WorshipReminderCategory213 c, bool enabled) =>
      _call('setEnabled', {'category': c.key, 'enabled': enabled});

  /// Returns false when device notifications are off.
  static Future<bool> testNotification(WorshipReminderCategory213 c) async {
    if (!_android) return true;
    try {
      return await channel.invokeMethod<bool>('testNotification', {'category': c.key}) ?? true;
    } catch (_) {
      return true;
    }
  }

  static Future<Map<Object?, Object?>?> _call(String method, [Map<String, Object?>? args]) async {
    if (!_android) return null;
    try {
      final raw = await channel.invokeMethod<Object?>(method, args);
      return raw is Map ? raw : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }
}


/// 5.26.213: 설정 → 알림의 한 줄 컴팩트 타일. 켜진 예배 알림 개수를 요약하고,
/// 누르면 바텀시트에서 주일 · 수요 · 금요철야/기도회 · 새벽 스위치를 고른다.
class WorshipReminderSettingsCard213 extends StatefulWidget {
  const WorshipReminderSettingsCard213({super.key, this.requestPermission, this.now});

  /// Requests POST_NOTIFICATIONS (Android 13+). Optional.
  final Future<bool> Function()? requestPermission;

  /// Test hook for a fixed clock.
  final DateTime Function()? now;

  @override
  State<WorshipReminderSettingsCard213> createState() => _WorshipReminderSettingsCard213State();
}

class _WorshipReminderSettingsCard213State extends State<WorshipReminderSettingsCard213> {
  final Map<WorshipReminderCategory213, bool> _enabled = {
    for (final c in WorshipReminderCategory213.values) c: false,
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _apply(Map<Object?, Object?>? m) {
    if (m == null || !mounted) return;
    final enabled = m['enabled'];
    if (enabled is! Map) return;
    setState(() {
      for (final c in WorshipReminderCategory213.values) {
        _enabled[c] = enabled[c.key] == true;
      }
    });
  }

  Future<void> _load() async => _apply(await WorshipReminderBridge213.getSettings());

  String get _summary {
    final on = WorshipReminderCategory213.values.where((c) => _enabled[c] == true).toList();
    if (on.isEmpty) return '꺼짐 · 예배별 설정';
    return '켜짐 ${on.length}개 · ${on.map((c) => c.label).join(' · ')}';
  }

  Future<void> _open() async {
    await showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => WorshipReminderSheet213(
        requestPermission: widget.requestPermission,
        now: widget.now,
      ),
    );
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return InkWell(
      key: const ValueKey('worship-reminder-213-tile'),
      onTap: _open,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(
            children: [
              Icon(Icons.notifications_active_outlined, size: 22, color: c.onSurfaceVariant),
              const SizedBox(width: 12),
              const Expanded(
                child: Text('예배 10분 전 알림', maxLines: 1, overflow: TextOverflow.ellipsis),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  _summary,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: TextStyle(fontSize: 12.5, color: c.onSurfaceVariant),
                ),
              ),
              const Icon(Icons.chevron_right_rounded),
            ],
          ),
        ),
      ),
    );
  }
}

/// 5.26.213: 예배별 ON/OFF 스위치 + 다음 알림 시각 + 미리 보기 바텀시트.
class WorshipReminderSheet213 extends StatefulWidget {
  const WorshipReminderSheet213({super.key, this.requestPermission, this.now});

  final Future<bool> Function()? requestPermission;
  final DateTime Function()? now;

  @override
  State<WorshipReminderSheet213> createState() => _WorshipReminderSheet213State();
}

class _WorshipReminderSheet213State extends State<WorshipReminderSheet213> {
  final Map<WorshipReminderCategory213, bool> _enabled = {
    for (final c in WorshipReminderCategory213.values) c: false,
  };
  bool _notificationsOff = false;
  bool _exactOff = false;

  DateTime get _now => widget.now?.call() ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _apply(Map<Object?, Object?>? m) {
    if (m == null || !mounted) return;
    final enabled = m['enabled'];
    setState(() {
      if (enabled is Map) {
        for (final c in WorshipReminderCategory213.values) {
          _enabled[c] = enabled[c.key] == true;
        }
      }
      _notificationsOff = m['notificationsAllowed'] == false;
      _exactOff = m['exactAlarmsAllowed'] == false;
    });
  }

  Future<void> _load() async => _apply(await WorshipReminderBridge213.getSettings());

  Future<void> _toggle(WorshipReminderCategory213 c, bool value) async {
    setState(() => _enabled[c] = value);
    if (value && widget.requestPermission != null) {
      await widget.requestPermission!.call();
    }
    final m = await WorshipReminderBridge213.setEnabled(c, value);
    if (m != null) _apply(m);
  }

  Future<void> _test() async {
    if (widget.requestPermission != null) await widget.requestPermission!.call();
    final ok = await WorshipReminderBridge213.testNotification(WorshipReminderCategory213.sunday);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(
        content: Text(ok ? '미리 보기 알림을 보냈어요.' : '기기 알림이 꺼져 있어요. 휴대폰 설정에서 알림을 허용해 주세요.'),
      ));
    await _load();
  }

  String _subtitle(WorshipReminderCategory213 c) {
    final next = nextReminder213(c, _now);
    final when = formatReminderTime213(next.reminderAt, _now);
    if (_enabled[c] != true) return '다음 알림 예정: $when · ${next.slot.name}';
    return '다음 알림: $when · ${next.slot.name}';
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '예배 10분 전 알림',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 4, bottom: 4),
              child: Text('예배 시작 10분 전에 알려 드려요. 알림을 누르면 라이브 화면이 열려요.'),
            ),
            if (_notificationsOff)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Text('기기 알림이 꺼져 있어요. 휴대폰 설정에서 로고스온 알림을 허용해 주세요.'),
              ),
            for (final c in WorshipReminderCategory213.values)
              SwitchListTile.adaptive(
                key: ValueKey('worship-reminder-213-${c.key}'),
                contentPadding: EdgeInsets.zero,
                title: Text(c.label),
                subtitle: Text(_subtitle(c)),
                value: _enabled[c] ?? false,
                onChanged: (v) => _toggle(c, v),
              ),
            if (_exactOff)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Text('정확한 알람이 허용되지 않아 알림이 몇 분 늦게 올 수 있어요.'),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(
                key: const ValueKey('worship-reminder-213-test'),
                style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
                onPressed: _test,
                child: const Text('알림 미리 보기'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
