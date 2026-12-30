import '../widgets/logos_motion.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../data/models.dart';
import '../services/app_state.dart';
import '../services/network_guard.dart';

const _bridge = MethodChannel('com.church.logosbox/native_engine');

Map<String, Object> _metadata(VideoItem item) => {
  'url': item.url, 'title': item.title, 'date': item.date, 'seq': item.seq,
  'alternate': item.detailUrl, 'thumbnail': item.thumbnail,
};

Future<void> phonePage(BuildContext context, String page, {Uri? uri, String? title}) async {
  final playback = AppStateScope.of(context).playback;
  final item = playback.currentVideo;
  final resume = playback.isPlaying && (page == 'player' || page == 'home' || page == 'saved');
  try {
    if (resume) await playback.togglePlayPause();
    if (!context.mounted) return;
    await _bridge.invokeMethod<bool>('phonePage', {
      'page': page,
      if (uri != null) 'uri': uri.toString(),
      'title': ?title,
      if (page == 'player' && item != null) ...{
        ..._metadata(item), 'position': playback.position.inMilliseconds,
        'duration': playback.duration.inMilliseconds, 'live': playback.isLive,
      },
    });
  } catch (_) {
    if (resume && item == playback.currentVideo && !playback.isPlaying) await playback.togglePlayPause();
    if (context.mounted) {
      ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
      const SnackBar(content: Text('화면을 열지 못했어요. 다시 시도해 주세요.')));
    }
  }
}

/// 5.26.184 (M6): open a saved file in another app via the system chooser.
Future<void> openSavedExternally(BuildContext context, Uri uri, {String? title}) async {
  try {
    await _bridge.invokeMethod<bool>('phonePage', {
      'page': 'openSaved',
      'uri': uri.toString(),
      'title': ?title,
    });
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(content: Text('이 파일을 열 수 있는 앱을 찾지 못했어요.')),
      );
    }
  }
}

Future<void> queueMedia(BuildContext context, VideoItem video) async {
  // 5.26.208: ask before downloading on mobile data.
  if (!await NetworkGuard.instance.confirmIfCellular(action: '저장')) return;
  if (!context.mounted) return;
  final choice = await showDialog<String>(context: context, builder: (d) => AlertDialog(
    title: const Text('백그라운드 저장'),
    content: Text('${video.title}\n\n화면을 닫아도 계속 받아요. Wi-Fi 전용 설정은 더보기에서, 진행 상황과 다시 시도는 보관함의 다운로드 대기열에서 확인하세요.'),
    actions: [
      TextButton(onPressed: () => Navigator.pop(d), child: const Text('취소')),
      TextButton(onPressed: () => Navigator.pop(d,'audio'), child: const Text('음성만')),
      TextButton(onPressed: () => Navigator.pop(d,'video'), child: const Text('영상')),
    ],
  ));
  if (choice == null || !context.mounted) return;
  String? message;
  try {
    message = await _bridge.invokeMethod<String>('queueDownload',
        {..._metadata(video), 'audio': choice == 'audio'});
  } on PlatformException { message = null; }
  if (context.mounted) {
    if (message != null && !message.contains('못했어요') && !message.contains('이용할 수 있어요')) {
      FlyToLibrary.fly(context, icon: Icons.download_done_rounded);
    }
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
      SnackBar(content: Text(message ?? '다운로드를 시작하지 못했어요.')));
  }
}

Future<void> queueDirectDownload(
  BuildContext context,
  VideoItem video, {
  required bool audio,
}) async {
  // 5.26.208: ask before downloading on mobile data.
  if (!await NetworkGuard.instance.confirmIfCellular(action: '저장')) return;
  if (!context.mounted) return;
  String? message;
  try {
    message = await _bridge.invokeMethod<String>(
      'queueDownload',
      {..._metadata(video), 'audio': audio},
    );
  } on MissingPluginException {
    message = 'Android 기기에서 다운로드를 이용할 수 있어요.';
  } on PlatformException {
    message = null;
  }
  if (context.mounted) {
    if (message != null && !message.contains('못했어요') && !message.contains('이용할 수 있어요')) {
      FlyToLibrary.fly(context, icon: Icons.download_done_rounded);
    }
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(content: Text(message ?? '다운로드를 시작하지 못했어요.')),
      );
  }
}
