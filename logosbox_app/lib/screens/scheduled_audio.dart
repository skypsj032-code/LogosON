import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

const _channel = MethodChannel('com.church.logosbox/native_engine');

Future<void> scheduleAudio(BuildContext context, String title, String url) async {
  void message(String text) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<Map<String, dynamic>> send(String op, [int? at]) async {
    final reply = await _channel.invokeMapMethod<String, dynamic>(
      'scheduledAudio', {'op': op, 'at': at, 'title': title, 'url': url},
    );
    if (reply == null || reply['status'] == 'error') {
      throw PlatformException(code: 'schedule');
    }
    return reply;
  }

  String label(DateTime date) =>
      '${date.month}월 ${date.day}일 ${TimeOfDay.fromDateTime(date).format(context)}';

  try {
    final saved = await send('get');
    if (!context.mounted) return;
    final old = saved['at'] as int?;
    final choice = await showDialog<String>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('예약 재생'),
        scrollable: true,
        content: Text([
          if (old != null)
            '현재 예약 · ${label(DateTime.fromMillisecondsSinceEpoch(old))}\n${saved['title']}\n',
          title,
          '다음에 이 시간이 되면 처음부터 소리로 한 번 재생해요. 인터넷 연결이 필요해요.',
          '휴대폰을 다시 켜거나 앱을 강제 종료하면 다시 예약해 주세요.',
        ].join('\n\n')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('닫기')),
          if (old != null)
            TextButton(onPressed: () => Navigator.pop(dialog, 'cancel'), child: const Text('예약 취소')),
          TextButton(onPressed: () => Navigator.pop(dialog, 'set'),
            child: Text(old == null ? '시간 선택' : '예약 변경')),
        ],
      ),
    );
    if (choice == null || !context.mounted) return;
    if (choice == 'cancel') {
      await send('cancel');
      message('예약을 취소했어요.');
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
    final when = label(date);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(when),
        content: Text('$title\n\n${old == null ? '이 시간에 재생할까요?' : '기존 예약을 이 내용으로 바꿀까요?'}'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialog), child: const Text('돌아가기')),
          TextButton(onPressed: () => Navigator.pop(dialog, true), child: const Text('예약하기')),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final result = await send('set', date.millisecondsSinceEpoch);
    message(switch (result['status']) {
      'ok' => '$when 재생을 예약했어요.',
      'permission' => '알람 및 리마인더를 허용한 뒤 다시 예약해 주세요.',
      'notify' => '재생 중지 버튼을 사용할 수 있도록 알림을 허용한 뒤 다시 예약해 주세요.',
      _ => '재생 주소와 예약 시간을 확인해 주세요.',
    });
  } on PlatformException {
    message('예약을 처리하지 못했어요. 앱 권한을 확인해 주세요.');
  } on MissingPluginException {
    message('이 버전에서는 예약 재생을 지원하지 않아요.');
  }
}
