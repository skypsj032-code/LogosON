import '../widgets/mini_player_dock.dart';
import '../widgets/tab_swipe_navigation.dart';
import '../services/calendar_bridge_210.dart';
import '../services/recording_event_223.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';

const _bridge = MethodChannel('com.church.logosbox/native_engine');

int clampScheduledMinutes(int minutes) {
  return minutes < 1 ? 1 : minutes;
}

int legacyRepeatToDaysMask(String? repeat, int weekday) {
  return switch (repeat) {
    'daily' => 127,
    'weekly' => 1 << ((weekday - 1).clamp(0, 6)),
    _ => 0,
  };
}

Future<void> manageLiveAlarm(BuildContext context, {Map<String, dynamic> saved = const {}}) async {
  void tell(String text) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  String stamp(DateTime d) =>
      '${d.month}월 ${d.day}일 ${TimeOfDay.fromDateTime(d).format(context)}';

  Future<Map<String, dynamic>> send(String op, [Map<String, dynamic>? fields]) async {
    final data = await _bridge.invokeMapMethod<String, dynamic>(
      'liveAlarm', {'op': op, 'id': saved['id'], ...?fields});
    if (data == null || data['status'] == 'error') throw PlatformException(code: 'liveAlarm');
    return data;
  }

  try {
    final play = saved['kind'] == 'play';
    final isLegacy = saved['legacy'] == true;
    final legacyId = (saved['legacyId'] as num?)?.toInt();
    if (!context.mounted) return;
    final at = saved['at'] as int?;
    var source = saved['source'] as String? ?? 'church';
    var kind = saved['kind'] as String? ?? 'audio';
    var minutes = clampScheduledMinutes((saved['minutes'] as num?)?.toInt() ?? 60);
    final minutesCtrl = TextEditingController(text: minutes.toString());
    const names = ['월', '화', '수', '목', '금', '토', '일'];
    final atDate = at == null ? DateTime.now() : DateTime.fromMillisecondsSinceEpoch(at);
    var days = isLegacy
        ? legacyRepeatToDaysMask(saved['repeat']?.toString(), atDate.weekday)
        : (saved['days'] as int? ?? 0);
    final failed = saved['restoreFailed'] == true;
    String repeatLabel() => days == 0 ? '한 번' : days == 127 ? '매일' :
        '매주 ${[for (var i = 0; i < 7; i++) if ((days & (1 << i)) != 0) names[i]].join("·")}';
    String summary() => play ? "${saved['title']} · ${repeatLabel()}" : "${source == 'cts' ? 'CTS' : '연세중앙교회'} · ${kind == 'video' ? '녹화' : '녹음'} · $minutes분 · ${repeatLabel()}";
    final current = failed ? '예약 복원 실패 · 권한을 확인하고 다시 예약해 주세요.' : at == null ? '예약 없음' :
        '${stamp(DateTime.fromMillisecondsSinceEpoch(at))}\n${summary()}';
    final last = switch (saved['last']) {
      'played' => '재생을 마쳤어요.',
      'interrupted' => '재생이 중단됐어요.',
      'busy' when play => '다른 예약 재생 중이라 건너뛰었어요.',
      'busy' => '다른 녹음이나 녹화가 진행 중이라 건너뛰었어요.',
      'offline' => '방송이 시작되지 않아 저장하지 못했어요.',
      'saved' => '저장했어요. 보관함에서 확인해 주세요.',
      'spaceSaved' => '저장 공간이 부족해 일부만 저장했어요.',
      'noSpace' => '저장 공간이 부족했어요.',
      'partial' => '방송의 일부만 저장했어요.',
      'recoverable' => '저장이 중단됐어요. 플레이어에서 복구해 주세요.',
      'late' => '시작 시간이 지나 이번 방송은 건너뛰었어요.',
      'starting' => '시작을 요청했어요. 알림에서 진행 상태를 확인해 주세요.',
      '' || null => '',
      _ => '저장하지 못했어요. 방송 상태와 저장 공간을 확인해 주세요.',
    };
    String? op;
    try {
      op = await showDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(builder: (_, update) {
        return AlertDialog(
          scrollable: true,
          title: Text(play ? '말씀·찬양 예약 재생' : '라이브 저장 예약'),
          content: SingleChildScrollView(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (play) Text(saved['title'].toString()),
            Text('현재 예약 · $current'),
            if (last.isNotEmpty) Text('최근 결과 · $last'),
            const SizedBox(height: 16),
            if (!play) ...[
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final id in ['church', 'cts'])
                SanctuaryFilterChip(
                  label: id == 'church' ? '연세중앙교회' : 'CTS',
                  selected: source == id,
                  onTap: () => update(() => source = id),
                ),
            ]),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final mode in ['audio', 'video'])
                SanctuaryFilterChip(
                  label: mode == 'audio' ? '녹음' : '녹화',
                  selected: kind == mode,
                  onTap: () => update(() => kind = mode),
                ),
            ]),
            const SizedBox(height: 8),
            TextField(
              controller: minutesCtrl,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: '저장 시간(분)',
                hintText: '예: 60',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              onChanged: (raw) {
                final parsed = int.tryParse(raw.trim());
                if (parsed != null && parsed > 0) {
                  minutes = clampScheduledMinutes(parsed);
                }
              },
            ),
            const SizedBox(height: 12),
            ],
            Text('반복 · ${repeatLabel()}'),
            Wrap(spacing: 4, children: [
              for (var i = 0; i < names.length; i++)
                FilterChip(
                  label: Text(names[i]),
                  selected: (days & (1 << i)) != 0,
                  onSelected: (_) => update(() => days ^= 1 << i),
                ),
            ]),
            Wrap(children: [
              TextButton(onPressed: () => update(() => days = 0), child: const Text('한 번만')),
              TextButton(onPressed: () => update(() => days = 127), child: const Text('매일')),
            ]),
            if (play) const Text('인터넷에 연결되어 있으면 처음부터 소리로 재생해요.') else const Text('방송 소리만 녹음해요. 녹화는 영상도 함께 저장해요. 방송이 없거나 이미 저장 중이면 건너뛰어요. 10분 또는 256MiB 단위로 나눠 저장하며 모바일 데이터가 사용될 수 있어요.'),
          ])),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('닫기')),
            if (saved['id'] != null || isLegacy)
              TextButton(onPressed: () => Navigator.pop(dialog, 'cancel'), child: Text(at == null ? '기록 삭제' : '예약 취소')),
            TextButton(onPressed: () => Navigator.pop(dialog, 'set'), child: const Text('시간 선택')),
          ],
        );
      }),
    );
      final parsedMinutes = int.tryParse(minutesCtrl.text.trim());
      if (parsedMinutes != null) {
        minutes = clampScheduledMinutes(parsedMinutes);
      }
    } finally {
      minutesCtrl.dispose();
    }
    if (op == null || !context.mounted) return;
    if (op == 'cancel') {
      if (isLegacy && legacyId != null) {
        final deleted = await _bridge.invokeMethod<bool>(
              'deleteLegacySchedule',
              {'id': legacyId},
            ) ??
            false;
        tell(deleted ? '이전 버전 예약을 삭제했어요.' : '예약을 삭제하지 못했어요.');
      } else {
        await send('cancel');
        tell('목록에서 삭제했어요.');
      }
      return;
    }
    final time = await showTimePicker(context: context,
      initialTime: TimeOfDay.fromDateTime(at == null ? DateTime.now().add(const Duration(minutes: 5)) : DateTime.fromMillisecondsSinceEpoch(at)));
    if (time == null || !context.mounted) return;
    final now = DateTime.now();
    var date = DateTime(now.year, now.month, now.day, time.hour, time.minute);
    for (var offset = 1; offset <= 7; offset++) {
      if (date.isAfter(now) && (days == 0 || (days & (1 << (date.weekday - 1))) != 0)) break;
      date = DateTime(now.year, now.month, now.day + offset, time.hour, time.minute);
    }
    final label = stamp(date);
    final confirm = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
      title: Text(label),
      content: Text('${summary()}\n\n${at == null ? '이 일정으로 예약할까요?' : '기존 예약을 교체해요.'} 앱을 강제 종료하면 다시 예약해 주세요.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('돌아가기')),
        TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('예약하기')),
      ],
    ));
    if (!context.mounted || confirm != true) return;
    final reply = await send('set', {'source': source, 'kind': kind,
      'days': days, 'minute': time.hour * 60 + time.minute,
      'title': saved['title'], 'url': saved['url'], 'at': date.millisecondsSinceEpoch, 'minutes': minutes});
    if (reply['status'] == 'ok' && isLegacy && legacyId != null) {
      await _bridge.invokeMethod<bool>('deleteLegacySchedule', {'id': legacyId});
    }
    tell(switch (reply['status']) {
      'ok' => '$label · ${summary()} 예약 완료',
      'conflict' => '같은 종류의 예약과 시간이 겹쳐요. 시작 시간이나 길이를 바꿔 주세요.',
      'permission' => '알람 및 리마인더를 허용한 뒤 다시 예약해 주세요.',
      'notify' => '알림을 허용한 뒤 다시 예약해 주세요.',
      _ => '예약 시간을 다시 선택해 주세요.',
    });
  } on PlatformException {
    tell('예약을 처리하지 못했어요. 앱 권한을 확인해 주세요.');
  } on MissingPluginException {
    tell('이 버전에서는 예약할 수 없어요.');
  }
}

class ScheduleList extends StatefulWidget {
  const ScheduleList({super.key, required this.live});
  final bool live;
  @override
  State<ScheduleList> createState() => _ScheduleListState();
}

class _ScheduleListState extends State<ScheduleList> with WidgetsBindingObserver {
  List<Map<String,dynamic>>? items;
  bool failed = false;
  RecordingEventPeriod? _eventPeriod;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refresh();
    _loadEventPeriod();
  }
  Future<void> _loadEventPeriod() async {
    try {
      final loaded = await RecordingEventStore.load();
      if (mounted) setState(() => _eventPeriod = loaded);
    } catch (_) {}
  }
  Future<void> _editEventPeriod() async {
    final saved = await showRecordingEventDialog(context, initial: _eventPeriod);
    if (saved && mounted) await _loadEventPeriod();
  }
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refresh();
  }
  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
  Future<void> refresh() async {
    try {
      final rows = await _bridge.invokeListMethod<dynamic>('scheduleList');
      if (mounted) {
        setState(() {
        items = [for (final row in rows ?? const []) Map<String,dynamic>.from(row as Map)];
        failed = false;
      });
      }
    } catch (_) { if (mounted) setState(() => failed = true); }
  }
  Future<void> edit([Map<String,dynamic> row = const {}]) async {
    await manageLiveAlarm(context, saved: row);
    if (mounted) await refresh();
  }
  @override
  Widget build(BuildContext context) => SwipeBackRegion(child: Scaffold(
    backgroundColor: context.logos.canvas,
    body: Column(children: [
      SanctuaryHeader(
        title: '예약 관리',
        onBack: () => Navigator.of(context).maybePop(),
        trailing: IconButton(
          icon: const Icon(Icons.refresh),
          tooltip: '새로고침',
          onPressed: refresh,
        ),
      ),
      Expanded(child: ListView(padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)), children: [
      if (widget.live) OutlinedButton.icon(onPressed: () => edit(), icon: const Icon(Icons.add),
        label: const Text('라이브 녹음·녹화 추가')),
      if (widget.live)
        const Text('녹음과 녹화를 같은 시각에 각각 예약할 수 있어요.'),
      const Text('말씀·찬양은 플레이어의 알람 버튼에서 추가하세요. 항목을 누르면 변경하거나 취소할 수 있어요.'),
      const SizedBox(height: 12),
      _eventNamingCard(context),
      const SizedBox(height: 8),
      if (failed) const Text('목록을 불러오지 못했어요.')
      else if (items == null) const LinearProgressIndicator()
      else if (items!.isEmpty) const Text('등록한 예약이 없어요.')
      else for (final row in items!) _tile(row),
    ])),
    ]),
  ));
  Widget _eventNamingCard(BuildContext context) {
    final c = context.logos;
    final p = _eventPeriod;
    final sample = p == null
        ? null
        : RecordingEventNaming.buildEventTitle(
            localStart: DateTime.tryParse('${p.startDate}T10:00:00') ??
                DateTime.now(),
            manualEvent: p,
          );
    return SanctuaryCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: ListTile(
        key: const ValueKey('recording-event-entry'),
        contentPadding: EdgeInsets.zero,
        leading: Icon(Icons.event_note_rounded, color: c.accent),
        title: const Text(
          '행사 이름 붙이기',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        subtitle: Text(
          p == null
              ? '성회 기간과 이름을 적으면 녹음 파일에 자동으로 붙어요.'
              : '${p.name} (${p.startDate} ~ ${p.endDate})${sample != null ? '\n예: $sample' : ''}',
          style: TextStyle(fontSize: 12.5, color: c.secondary),
        ),
        trailing: Text(
          p == null ? '설정' : '변경',
          style: TextStyle(
            color: c.accent,
            fontWeight: FontWeight.w600,
          ),
        ),
        onTap: _editEventPeriod,
      ),
    );
  }

  Widget _tile(Map<String,dynamic> row) {
    final at = row['at'] as int?;
    final date = at == null ? null : DateTime.fromMillisecondsSinceEpoch(at);
    if (row['legacy'] == true) {
      final audio = row['kind'] == 'audio';
      final repeat = switch (row['repeat']) {'daily' => '매일', 'weekly' => '매주', _ => '한 번'};
      final whenText = date == null ? '지난 예약' :
          '${date.month}월 ${date.day}일 ${TimeOfDay.fromDateTime(date).format(context)}';
      return ListTile(
        leading: Icon(audio ? Icons.graphic_eq_rounded : Icons.videocam_outlined),
        title: Text("이전 버전 ${audio ? '녹음' : '녹화'} 예약 · ${row['minutes']}분"),
        subtitle: Text('$whenText · $repeat'),
        trailing: AddToCalendarButton(
          compact: true,
          title: "이전 버전 ${audio ? '녹음' : '녹화'} 예약",
          beginMs: at,
          endMs: at == null ? null : at + ((row['minutes'] as num?)?.toInt() ?? 60) * 60000,
        ),
        onTap: () => edit(row),
      );
    }
    final play = row['kind'] == 'play';
    final days = row['days'] as int? ?? 0;
    final repeat = days == 0 ? '한 번' : days == 127 ? '매일' :
        '매주 ${[for (int i=0;i<7;i++) if ((days & (1<<i)) != 0) '월화수목금토일'[i]].join('·')}';
    final status = row['restoreFailed'] == true ? '권한 확인 필요' : date == null ? '지난 예약' :
        '${date.month}월 ${date.day}일 ${TimeOfDay.fromDateTime(date).format(context)}';
    return ListTile(
      leading: Icon(play ? Icons.headphones : row['kind'] == 'audio' ? Icons.graphic_eq_rounded : Icons.videocam_outlined),
      title: Text(play ? row['title'].toString() :
        "${row['source']=='cts' ? 'CTS':'연세중앙교회'} ${row['kind']=='audio'?'녹음':'녹화'} · ${row['minutes']}분"),
      subtitle: Text('$status · $repeat'),
      trailing: AddToCalendarButton(
        compact: true,
        title: play
            ? row['title'].toString()
            : "${row['source'] == 'cts' ? 'CTS' : '연세중앙교회'} ${row['kind'] == 'audio' ? '녹음' : '녹화'} 예약",
        beginMs: at,
        endMs: at == null
            ? null
            : at + (play ? 60 : ((row['minutes'] as num?)?.toInt() ?? 60)) * 60000,
      ),
      onTap: () => edit(row),
    );
  }
}


Future<bool> showRecordingEventDialog(
  BuildContext context, {
  RecordingEventPeriod? initial,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (_) => _RecordingEventDialog(initial: initial),
  );
  return result == true;
}

class _RecordingEventDialog extends StatefulWidget {
  const _RecordingEventDialog({this.initial});
  final RecordingEventPeriod? initial;

  @override
  State<_RecordingEventDialog> createState() => _RecordingEventDialogState();
}

class _RecordingEventDialogState extends State<_RecordingEventDialog> {
  late final TextEditingController _nameCtrl;
  late DateTime _startDate;
  late DateTime _endDate;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final initial = widget.initial;
    _nameCtrl = TextEditingController(text: initial?.name ?? '');
    _startDate = (initial != null ? DateTime.tryParse(initial.startDate) : null) ?? today;
    _endDate = (initial != null ? DateTime.tryParse(initial.endDate) : null) ??
        today.add(const Duration(days: 3));
    if (_endDate.isBefore(_startDate)) _endDate = _startDate;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate(bool isStart) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isStart ? _startDate : _endDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2100),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _startDate = picked;
        if (_endDate.isBefore(_startDate)) _endDate = _startDate;
      } else {
        _endDate = picked;
        if (_endDate.isBefore(_startDate)) _startDate = _endDate;
      }
      _errorText = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final startIso = RecordingEventNaming.isoDate(_startDate);
    final endIso = RecordingEventNaming.isoDate(_endDate);
    final cleanName = RecordingEventNaming.sanitizeEventName(_nameCtrl.text);
    final preview = cleanName.isEmpty
        ? null
        : RecordingEventNaming.buildEventTitle(
            localStart: DateTime(_startDate.year, _startDate.month, _startDate.day, 10, 0),
            manualEvent: RecordingEventPeriod(
              name: cleanName,
              startDate: startIso,
              endDate: endIso,
            ),
          );

    return AlertDialog(
      title: const Text('행사 이름 붙이기'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              key: const ValueKey('recording-event-name-field'),
              controller: _nameCtrl,
              decoration: InputDecoration(
                labelText: '행사 이름',
                hintText: '예: 설날 축복 대성회',
                errorText: _errorText,
              ),
              maxLength: RecordingEventNaming.maxEventNameLength,
              onChanged: (_) => setState(() => _errorText = null),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('recording-event-start-btn'),
                    onPressed: () => _pickDate(true),
                    child: Text('시작 $startIso'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton(
                    key: const ValueKey('recording-event-end-btn'),
                    onPressed: () => _pickDate(false),
                    child: Text('종료 $endIso'),
                  ),
                ),
              ],
            ),
            if (preview != null) ...[
              const SizedBox(height: 10),
              Text(
                '저장 예시: $preview',
                style: TextStyle(
                  fontSize: 12.5,
                  color: context.logos.secondary,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        if (widget.initial != null)
          TextButton(
            key: const ValueKey('recording-event-clear-btn'),
            onPressed: () async {
              await RecordingEventStore.clear();
              if (context.mounted) Navigator.of(context).pop(true);
            },
            child: const Text('해제'),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('취소'),
        ),
        FilledButton(
          key: const ValueKey('recording-event-save-btn'),
          onPressed: () async {
            final cleaned = RecordingEventNaming.sanitizeEventName(_nameCtrl.text);
            if (cleaned.isEmpty) {
              setState(() => _errorText = '행사 이름을 입력해 주세요.');
              return;
            }
            await RecordingEventStore.save(RecordingEventPeriod(
              name: cleaned,
              startDate: startIso,
              endDate: endIso,
            ));
            if (context.mounted) Navigator.of(context).pop(true);
          },
          child: const Text('저장'),
        ),
      ],
    );
  }
}
