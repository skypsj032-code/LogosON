import 'package:flutter_test/flutter_test.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/backup_codec.dart';
import 'package:logosbox_app/services/backup_service.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/native_bridge.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RollbackBridge extends NativeBridge {
  _RollbackBridge({
    required this.initialNative,
    required this.initialSchedules,
    this.failSetPlaybackOnRollback = false,
    this.failRestoreSchedulesOnce = false,
  }) : currentNative = Map<String, dynamic>.from(initialNative);

  final Map<String, dynamic> initialNative;
  final List<Map<String, dynamic>> initialSchedules;
  final bool failSetPlaybackOnRollback;
  final bool failRestoreSchedulesOnce;

  Map<String, dynamic> currentNative;
  int restoreSchedulesCalls = 0;
  List<Map<String, dynamic>>? lastRestoredSchedules;
  bool _inRollback = false;

  @override
  Future<Map<String, dynamic>> exportNativeSettings() async =>
      Map<String, dynamic>.from(currentNative);

  @override
  Future<List<Map<String, dynamic>>> exportSchedules() async =>
      initialSchedules.map((e) => Map<String, dynamic>.from(e)).toList();

  @override
  Future<bool> setPlaybackSetting(String key, Object value) async {
    if (_inRollback && failSetPlaybackOnRollback) {
      throw StateError('rollback native setting failure');
    }
    currentNative[key] = value;
    return true;
  }

  @override
  Future<bool> restoreSchedules(List<Map<String, dynamic>> schedules) async {
    restoreSchedulesCalls++;
    if (failRestoreSchedulesOnce && restoreSchedulesCalls == 1) {
      _inRollback = true;
      return false;
    }
    lastRestoredSchedules =
        schedules.map((e) => Map<String, dynamic>.from(e)).toList();
    return true;
  }

  @override
  Future<PlaybackSettings> getPlaybackSettings() async =>
      const PlaybackSettings(usageStatsSend: false);
}

Future<AppState> _makeState(NativeBridge bridge) async {
  SharedPreferences.setMockInitialValues({
    'logoson.phone_options_imported_v1': true,
  });
  final store = await LocalStore.open();
  await store.saveBookmarks(const [
    SermonBookmark(
      id: 'b-before',
      video: VideoItem(
        title: '이전 북마크',
        date: '2026-12-29',
        url: 'https://cdn.yonsei.or.kr/before.mp4',
      ),
      videoKey: 'before-key',
      positionMs: 12000,
      memo: '원래 메모',
      createdAtMs: 1000,
    ),
  ]);
  final state = AppState(
    store: store,
    api: ChurchApi(),
    guideApi: ChurchGuideApi(),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
    nativeBridge: bridge,
  );
  state.reloadFromStore();
  return state;
}

void main() {
  test('restoreBackup rolls back local data and schedules when schedule restore fails', () async {
    final beforeSchedules = [
      {'id': 's1', 'title': '주일예배'},
    ];
    final bridge = _RollbackBridge(
      initialNative: {'backgroundAudio': true},
      initialSchedules: beforeSchedules,
      failRestoreSchedulesOnce: true,
    );
    final state = await _makeState(bridge);
    addTearDown(state.dispose);

    const incoming = BackupData(
      settings: {'themeMode': 'light'},
      nativeSettings: {'backgroundAudio': false},
      playlists: [],
      schedules: [
        {'id': 's2', 'title': '새 일정'},
      ],
      bookmarks: [
        SermonBookmark(
          id: 'b-after',
          video: VideoItem(
            title: '새 북마크',
            date: '2026-12-29',
            url: 'https://cdn.yonsei.or.kr/after.mp4',
          ),
          videoKey: 'after-key',
          positionMs: 5000,
          memo: '덮어쓰기 메모',
          createdAtMs: 2000,
        ),
      ],
    );

    final ok = await restoreBackup(state, incoming);
    expect(ok, isFalse);
    expect(state.bookmarks.map((b) => b.id).toList(), ['b-before']);
    expect(bridge.restoreSchedulesCalls, 2);
    expect(bridge.lastRestoredSchedules, beforeSchedules);
  });

  test('restoreBackup continues rolling back remaining steps even if native rollback throws', () async {
    final beforeSchedules = [
      {'id': 's1', 'title': '기존 예약'},
    ];
    final bridge = _RollbackBridge(
      initialNative: {'backgroundAudio': true},
      initialSchedules: beforeSchedules,
      failRestoreSchedulesOnce: true,
      failSetPlaybackOnRollback: true,
    );
    final state = await _makeState(bridge);
    addTearDown(state.dispose);

    const incoming = BackupData(
      settings: {'themeMode': 'light'},
      nativeSettings: {'backgroundAudio': false},
      playlists: [],
      schedules: [
        {'id': 's2', 'title': '변경 예약'},
      ],
      bookmarks: [
        SermonBookmark(
          id: 'b-new',
          video: VideoItem(
            title: '새 북마크',
            date: '2026-12-29',
            url: 'https://cdn.yonsei.or.kr/new.mp4',
          ),
          videoKey: 'new-key',
          positionMs: 1000,
          memo: '메모',
          createdAtMs: 3000,
        ),
      ],
    );

    final ok = await restoreBackup(state, incoming);
    expect(ok, isFalse);
    expect(state.bookmarks.map((b) => b.id).toList(), ['b-before']);
    // Even though _applyNativeSettings threw during rollback, schedules rollback still ran.
    expect(bridge.restoreSchedulesCalls, 2);
    expect(bridge.lastRestoredSchedules, beforeSchedules);
  });
}
