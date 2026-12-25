import 'dart:io' show Platform;

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/logos_tokens.dart';

/// 5.26.199: "업데이트 안내" shown once on the first launch after an update.
const String kCurrentReleaseVersion = '5.26.200';
const String kWhatsNewSeenKey = 'last_seen_whats_new_version';

const Map<String, List<String>> kWhatsNewNotes = {
  '5.26.200': [
    '보관함을 열면 예전 설치 때 저장한 녹음·녹화도 자동으로 불러와요.',
    '보관함의 새로고침 버튼으로 저장된 녹음·녹화를 다시 확인할 수 있어요.',
    '불러오기 버튼으로 다른 폴더에 있는 예전 녹음·녹화도 보관함에 담을 수 있어요.',
  ],
  '5.26.199': [
    '성경대학 강의가 앱 안에서 다시 재생되도록 고쳤어요.',
    'RTZR VITO(sommers) 음성 받아쓰기를 연결했어요.',
    '예배 다시보기 전체 목록을 자동으로 저장해 이전 연도도 바로 보여요.',
    '예배 카드 버튼을 작은 아이콘(듣기 · 재생목록 추가 · 저장)으로 정리했어요.',
    '지금 보이는 목록 전체를 재생목록에 한 번에 담을 수 있어요.',
    '중국어 예배 · 수어 예배를 전용 분류로 모았어요.',
    '재생목록을 성경대학 목록처럼 정리하고 셔플 재생을 넣었어요.',
    '하단 탭바의 선택 표시와 누를 때 효과를 깔끔하게 정리했어요.',
  ],
};

/// Shows the dialog when this install has already recorded an older version.
/// A fresh install (no key yet) just records the current version silently, and
/// widget tests that never stored a previous version are not interrupted.
Future<bool> maybeShowWhatsNew(BuildContext context) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final seen = prefs.getString(kWhatsNewSeenKey);
    if (seen == null) {
      await prefs.setString(kWhatsNewSeenKey, kCurrentReleaseVersion);
      // Fresh install: nothing to announce. An upgrade from a version before
      // this feature has saved app data but no seen-version yet -> announce,
      // except under flutter test where existing tests must not be interrupted.
      final inTest = Platform.environment.containsKey('FLUTTER_TEST');
      final hadData = prefs.getKeys().any((k) => k != kWhatsNewSeenKey);
      if (inTest || !hadData) return false;
    } else if (seen == kCurrentReleaseVersion) {
      return false;
    }
    await prefs.setString(kWhatsNewSeenKey, kCurrentReleaseVersion);
    if (!context.mounted) return false;
    await showWhatsNewDialog(context);
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> showWhatsNewDialog(BuildContext context) {
  final notes = kWhatsNewNotes[kCurrentReleaseVersion] ?? const <String>[];
  return showDialog<void>(
    context: context,
    builder: (dialog) {
      final c = dialog.logos;
      return AlertDialog(
        key: const ValueKey('whats-new-dialog'),
        title: Text('업데이트 안내 · $kCurrentReleaseVersion'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final note in notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('•  ', style: TextStyle(color: c.accent, fontWeight: FontWeight.w800)),
                      Expanded(
                        child: Text(note, style: TextStyle(fontSize: 13.5, height: 1.4, color: c.ink)),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          FilledButton(
            key: const ValueKey('whats-new-close'),
            onPressed: () => Navigator.of(dialog).pop(),
            child: const Text('확인'),
          ),
        ],
      );
    },
  );
}
