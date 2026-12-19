import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const _bridge = MethodChannel('com.church.logosbox/native_engine');

Future<void> manageLiveAlarm(BuildContext context) async {
  void tell(String text) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  String stamp(DateTime d) =>
      '${d.month}월 ${d.day}일 ${TimeOfDay.fromDateTime(d).format(context)}';

  Future<Map<String, dynamic>> send(String op, [Map<String, dynamic>? fields]) async {
    final data = await _bridge.invokeMapMethod<String, dynamic>(
      'liveAlarm', {'op': op, ...?fields});
    if (data == null || data['status'] == 'error') throw PlatformException(code: 'liveAlarm');
    return data;
  }

  try {
    final saved = await send('get');
    if (!context.mounted) return;
    final at = saved['at'] as int?;
    var source = saved['source'] as String? ?? 'church';
    var kind = saved['kind'] as String? ?? 'audio';
    var minutes = saved['minutes'] as int? ?? 30;
    String summary() => "${source == 'cts' ? 'CTS' : '연세중앙교회'} · ${kind == 'video' ? '녹화' : '녹음'} · ${minutes}분";
    final current = at == null ? '예약 없음' :
        '${stamp(DateTime.fromMillisecondsSinceEpoch(at))}\n${summary()}';
    final last = switch (saved['last']) {
      'busy' => '다른 녹음이나 녹화가 진행 중이라 건너뛰었어요.',
      'offline' => '방송이 시작되지 않아 저장하지 못했어요.',
      'saved' => '저장했어요. 보관함에서 확인해 주세요.',
      'partial' => '방송의 일부만 저장했어요.',
      'recoverable' => '저장이 중단됐어요. 플레이어에서 복구해 주세요.',
      'late' => '예약을 실행하지 못했어요. 다시 예약해 주세요.',
      'starting' => '시작을 요청했어요. 알림에서 진행 상태를 확인해 주세요.',
      '' || null => '',
      _ => '저장하지 못했어요. 방송 상태와 저장 공간을 확인해 주세요.',
    };
    final op = await showDialog<String>(
      context: context,
      builder: (dialog) => StatefulBuilder(builder: (_, update) {
        return AlertDialog(
          scrollable: true,
          title: const Text('라이브 저장 예약'),
          content: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('현재 예약 · $current'),
            if (last.isNotEmpty) Text('최근 결과 · $last'),
            const SizedBox(height: 16),
            Wrap(spacing: 8, children: [
              for (final id in ['church', 'cts'])
                ChoiceChip(label: Text(id == 'church' ? '연세중앙교회' : 'CTS'),
                  selected: source == id, onSelected: (_) => update(() => source = id)),
            ]),
            Wrap(spacing: 8, children: [
              for (final mode in ['audio', 'video'])
                ChoiceChip(label: Text(mode == 'audio' ? '녹음' : '녹화'),
                  selected: kind == mode, onSelected: (_) => update(() => kind = mode)),
            ]),
            Wrap(spacing: 6, children: [
              for (final n in [15,30,45,60])
                ChoiceChip(label: Text('${n}분'), selected: minutes == n,
                  onSelected: (_) => update(() => minutes = n)),
            ]),
            const SizedBox(height: 12),
            const Text('방송 소리만 녹음해요. 녹화는 영상도 함께 저장해요. 방송이 없거나 이미 저장 중이면 건너뛰어요. 최대 512MB까지 저장하며 모바일 데이터가 사용될 수 있어요.'),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('닫기')),
            if (at != null)
              TextButton(onPressed: () => Navigator.pop(dialog, 'cancel'), child: const Text('예약 취소')),
            TextButton(onPressed: () => Navigator.pop(dialog, 'set'), child: const Text('시간 선택')),
          ],
        );
      }),
    );
    if (op == null || !context.mounted) return;
    if (op == 'cancel') {
      await send('cancel');
      tell('라이브 저장 예약을 취소했어요.');
      return;
    }
    final time = await showTimePicker(context: context,
      initialTime: TimeOfDay.fromDateTime(DateTime.now().add(const Duration(minutes: 5))));
    if (time == null || !context.mounted) return;
    final now = DateTime.now();
    var date = DateTime(now.year, now.month, now.day, time.hour, time.minute);
    if (!date.isAfter(now)) {
      date = DateTime(now.year, now.month, now.day + 1, time.hour, time.minute);
    }
    final label = stamp(date);
    final confirm = await showDialog<bool>(context: context, builder: (dialog) => AlertDialog(
      title: Text(label),
      content: Text('${summary()}\n\n${at == null ? '한 번만 저장해요.' : '기존 라이브 예약을 교체해요.'} 휴대폰을 다시 켜거나 앱을 강제 종료하면 다시 예약해 주세요.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('돌아가기')),
        TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('예약하기')),
      ],
    ));
    if (!context.mounted || confirm != true) return;
    final reply = await send('set', {'source': source, 'kind': kind,
      'at': date.millisecondsSinceEpoch, 'minutes': minutes});
    tell(switch (reply['status']) {
      'ok' => '$label · ${summary()} 예약 완료',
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
