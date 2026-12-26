import 'dart:async';
import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/church_guide_api.dart';
import '../data/models.dart';

/// 5.26.202: `교우소식` · `교회 주보` new-post alerts.
///
/// The saved state lives in the native Android SharedPreferences file
/// `logoson_church_updates` (see ChurchUpdateCheck.kt) so the background
/// JobScheduler check and the foreground check share one baseline. On other
/// platforms and in widget tests the same keys are kept in SharedPreferences.
enum ChurchUpdateKind {
  news('news', '교우소식', '새 교우소식이 올라왔어요'),
  bulletin('bulletin', '교회 주보', '새 교회주보가 올라왔어요');

  const ChurchUpdateKind(this.key, this.label, this.notificationTitle);

  final String key;
  final String label;
  final String notificationTitle;
}

class ChurchUpdateItem {
  const ChurchUpdateItem(this.id, this.title);
  final String id;
  final String title;
}

class ChurchUpdateState {
  const ChurchUpdateState({
    this.newsEnabled = true,
    this.bulletinEnabled = true,
    this.onboardingDone = false,
    this.newsSeen = const <String>[],
    this.bulletinSeen = const <String>[],
    this.newsUnread = false,
    this.bulletinUnread = false,
  });

  final bool newsEnabled;
  final bool bulletinEnabled;
  final bool onboardingDone;
  final List<String> newsSeen;
  final List<String> bulletinSeen;
  final bool newsUnread;
  final bool bulletinUnread;

  bool enabled(ChurchUpdateKind kind) =>
      kind == ChurchUpdateKind.news ? newsEnabled : bulletinEnabled;

  List<String> seen(ChurchUpdateKind kind) =>
      kind == ChurchUpdateKind.news ? newsSeen : bulletinSeen;

  bool unread(ChurchUpdateKind kind) =>
      kind == ChurchUpdateKind.news ? newsUnread : bulletinUnread;

  ChurchUpdateState copyWith({
    bool? newsEnabled,
    bool? bulletinEnabled,
    bool? onboardingDone,
    List<String>? newsSeen,
    List<String>? bulletinSeen,
    bool? newsUnread,
    bool? bulletinUnread,
  }) =>
      ChurchUpdateState(
        newsEnabled: newsEnabled ?? this.newsEnabled,
        bulletinEnabled: bulletinEnabled ?? this.bulletinEnabled,
        onboardingDone: onboardingDone ?? this.onboardingDone,
        newsSeen: newsSeen ?? this.newsSeen,
        bulletinSeen: bulletinSeen ?? this.bulletinSeen,
        newsUnread: newsUnread ?? this.newsUnread,
        bulletinUnread: bulletinUnread ?? this.bulletinUnread,
      );

  ChurchUpdateState withSeen(ChurchUpdateKind kind, List<String> ids) =>
      kind == ChurchUpdateKind.news
          ? copyWith(newsSeen: ids)
          : copyWith(bulletinSeen: ids);

  ChurchUpdateState withUnread(ChurchUpdateKind kind, bool value) =>
      kind == ChurchUpdateKind.news
          ? copyWith(newsUnread: value)
          : copyWith(bulletinUnread: value);

  ChurchUpdateState withEnabled(ChurchUpdateKind kind, bool value) =>
      kind == ChurchUpdateKind.news
          ? copyWith(newsEnabled: value)
          : copyWith(bulletinEnabled: value);

  Map<String, Object?> toMap() => {
        'newsEnabled': newsEnabled,
        'bulletinEnabled': bulletinEnabled,
        'onboardingDone': onboardingDone,
        'newsSeen': jsonEncode(newsSeen),
        'bulletinSeen': jsonEncode(bulletinSeen),
        'newsUnread': newsUnread,
        'bulletinUnread': bulletinUnread,
      };

  static List<String> _ids(Object? raw) {
    if (raw is List) return raw.map((e) => e.toString()).toList();
    if (raw is String && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) return decoded.map((e) => e.toString()).toList();
      } catch (_) {}
    }
    return const <String>[];
  }

  factory ChurchUpdateState.fromMap(Map<Object?, Object?> m) => ChurchUpdateState(
        newsEnabled: m['newsEnabled'] as bool? ?? true,
        bulletinEnabled: m['bulletinEnabled'] as bool? ?? true,
        onboardingDone: m['onboardingDone'] as bool? ?? false,
        newsSeen: _ids(m['newsSeen']),
        bulletinSeen: _ids(m['bulletinSeen']),
        newsUnread: m['newsUnread'] as bool? ?? false,
        bulletinUnread: m['bulletinUnread'] as bool? ?? false,
      );
}

class ChurchUpdateOutcome {
  const ChurchUpdateOutcome({
    required this.state,
    required this.seeded,
    required this.newItems,
  });

  final ChurchUpdateState state;

  /// True when this was the first check and the baseline was recorded silently.
  final bool seeded;
  final List<ChurchUpdateItem> newItems;

  bool get shouldNotify => newItems.isNotEmpty;
}

/// Pure baseline / diff rule shared with the native background check.
ChurchUpdateOutcome evaluateChurchUpdate(
  ChurchUpdateState state,
  ChurchUpdateKind kind,
  List<ChurchUpdateItem> latest,
) {
  final items = latest.where((e) => e.id.isNotEmpty).toList(growable: false);
  if (items.isEmpty) {
    return ChurchUpdateOutcome(state: state, seeded: false, newItems: const []);
  }
  final seen = state.seen(kind);
  final currentIds = <String>[];
  for (final item in items) {
    if (!currentIds.contains(item.id)) currentIds.add(item.id);
  }
  if (seen.isEmpty) {
    // First check: remember what is already posted, never notify.
    return ChurchUpdateOutcome(
      state: state.withSeen(kind, currentIds.take(kChurchUpdateSeenLimit).toList()),
      seeded: true,
      newItems: const [],
    );
  }
  final seenSet = seen.toSet();
  final fresh = items.where((e) => !seenSet.contains(e.id)).toList(growable: false);
  final merged = <String>[...currentIds];
  for (final id in seen) {
    if (!merged.contains(id)) merged.add(id);
  }
  var next = state.withSeen(kind, merged.take(kChurchUpdateSeenLimit).toList());
  final notify = fresh.isNotEmpty && state.enabled(kind);
  if (notify) next = next.withUnread(kind, true);
  return ChurchUpdateOutcome(
    state: next,
    seeded: false,
    newItems: notify ? fresh : const [],
  );
}

const int kChurchUpdateSeenLimit = 120;

/// Notification body: latest title, or `제목 외 N건` when several are new.
String churchUpdateBody(List<ChurchUpdateItem> newItems) {
  if (newItems.isEmpty) return '';
  final title = newItems.first.title.trim();
  if (newItems.length == 1) return title;
  return '$title 외 ${newItems.length - 1}건';
}

List<ChurchUpdateItem> churchUpdateItemsFrom(List<GuideEntry> entries) => [
      for (final e in entries)
        ChurchUpdateItem(e.id.isNotEmpty ? e.id : e.url, e.title),
    ];

abstract class ChurchUpdateStore {
  Future<ChurchUpdateState> load();
  Future<void> save(ChurchUpdateState state);

  /// Posts (or replaces) the Android notification for [kind].
  Future<void> notify(ChurchUpdateKind kind, String body) async {}

  /// Schedules / cancels the periodic background check for the saved switches.
  Future<void> syncSchedule() async {}

  /// Whether the device currently allows this app to show notifications.
  Future<bool> notificationsEnabled() async => true;
  Future<void> openNotificationSettings() async {}
}

class PrefsChurchUpdateStore extends ChurchUpdateStore {
  static const _prefix = 'logoson.church_updates.';

  @override
  Future<ChurchUpdateState> load() async {
    final p = await SharedPreferences.getInstance();
    return ChurchUpdateState.fromMap({
      'newsEnabled': p.getBool('${_prefix}newsEnabled'),
      'bulletinEnabled': p.getBool('${_prefix}bulletinEnabled'),
      'onboardingDone': p.getBool('${_prefix}onboardingDone'),
      'newsSeen': p.getString('${_prefix}newsSeen'),
      'bulletinSeen': p.getString('${_prefix}bulletinSeen'),
      'newsUnread': p.getBool('${_prefix}newsUnread'),
      'bulletinUnread': p.getBool('${_prefix}bulletinUnread'),
    });
  }

  @override
  Future<void> save(ChurchUpdateState state) async {
    final p = await SharedPreferences.getInstance();
    final m = state.toMap();
    await p.setBool('${_prefix}newsEnabled', state.newsEnabled);
    await p.setBool('${_prefix}bulletinEnabled', state.bulletinEnabled);
    await p.setBool('${_prefix}onboardingDone', state.onboardingDone);
    await p.setString('${_prefix}newsSeen', m['newsSeen']! as String);
    await p.setString('${_prefix}bulletinSeen', m['bulletinSeen']! as String);
    await p.setBool('${_prefix}newsUnread', state.newsUnread);
    await p.setBool('${_prefix}bulletinUnread', state.bulletinUnread);
  }
}

class NativeChurchUpdateStore extends ChurchUpdateStore {
  NativeChurchUpdateStore({ChurchUpdateStore? fallback})
      : _fallback = fallback ?? PrefsChurchUpdateStore();

  static const channel = MethodChannel('logoson/church-updates');
  final ChurchUpdateStore _fallback;
  bool _useFallback = false;

  bool get _android =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  @override
  Future<ChurchUpdateState> load() async {
    if (_android && !_useFallback) {
      try {
        final raw = await channel.invokeMethod<Object?>('getState');
        if (raw is Map) return ChurchUpdateState.fromMap(raw);
      } on MissingPluginException {
        _useFallback = true;
      } on PlatformException {
        _useFallback = true;
      }
    }
    return _fallback.load();
  }

  @override
  Future<void> save(ChurchUpdateState state) async {
    if (_android && !_useFallback) {
      try {
        await channel.invokeMethod<void>('setState', state.toMap());
        return;
      } on MissingPluginException {
        _useFallback = true;
      } on PlatformException {
        _useFallback = true;
      }
    }
    await _fallback.save(state);
  }

  Future<void> _call(String method, [Object? args]) async {
    if (!_android) return;
    try {
      await channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Tests / no native side.
    } on PlatformException {
      // Ignore.
    }
  }

  @override
  Future<void> notify(ChurchUpdateKind kind, String body) =>
      _call('notify', {'kind': kind.key, 'body': body});

  @override
  Future<void> syncSchedule() => _call('syncSchedule');

  @override
  Future<bool> notificationsEnabled() async {
    if (!_android) return true;
    try {
      return await channel.invokeMethod<bool>('notificationsEnabled') ?? true;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return true;
    }
  }

  @override
  Future<void> openNotificationSettings() => _call('openNotificationSettings');
}

typedef ChurchUpdateFetcher = Future<List<ChurchUpdateItem>> Function(
    ChurchUpdateKind kind);

class ChurchUpdateAlerts extends ChangeNotifier {
  ChurchUpdateAlerts({
    required ChurchUpdateStore store,
    required ChurchUpdateFetcher fetch,
  })  : _store = store, // ignore: prefer_initializing_formals
        _fetch = fetch; // ignore: prefer_initializing_formals

  factory ChurchUpdateAlerts.forApi(ChurchGuideApi api, {ChurchUpdateStore? store}) =>
      ChurchUpdateAlerts(
        store: store ?? NativeChurchUpdateStore(),
        fetch: (kind) async {
          final page = kind == ChurchUpdateKind.news
              ? await api.news(1)
              : await api.bulletins(1);
          return churchUpdateItemsFrom(page.entries);
        },
      );

  final ChurchUpdateStore _store;
  final ChurchUpdateFetcher _fetch;
  ChurchUpdateState _state = const ChurchUpdateState();
  bool _loaded = false;
  Future<void>? _checking;
  bool _disposed = false;

  ChurchUpdateState get state => _state;
  ChurchUpdateStore get store => _store;
  bool get loaded => _loaded;

  bool unread(ChurchUpdateKind kind) => _state.unread(kind);

  static bool get inFlutterTest =>
      !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST');

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  Future<void> load() async {
    try {
      _state = await _store.load();
    } catch (_) {}
    _loaded = true;
    _emit();
  }

  Future<void> _save() async {
    try {
      await _store.save(_state);
    } catch (_) {}
  }

  /// Foreground check (launch / resume). Background checks run natively with
  /// the same rule; reload first so their baseline and badges are respected.
  Future<void> checkNow() {
    return _checking ??= _check().whenComplete(() => _checking = null);
  }

  Future<void> _check() async {
    await load();
    for (final kind in ChurchUpdateKind.values) {
      List<ChurchUpdateItem> latest;
      try {
        latest = await _fetch(kind);
      } catch (_) {
        continue;
      }
      // Re-read before writing: the background job may have updated meanwhile.
      try {
        _state = await _store.load();
      } catch (_) {}
      final outcome = evaluateChurchUpdate(_state, kind, latest);
      _state = outcome.state;
      await _save();
      if (outcome.shouldNotify) {
        await _store.notify(kind, churchUpdateBody(outcome.newItems));
      }
    }
    _emit();
  }

  Future<void> markRead(ChurchUpdateKind kind) async {
    if (!_loaded) await load();
    try {
      _state = await _store.load();
    } catch (_) {}
    if (!_state.unread(kind)) {
      _emit();
      return;
    }
    _state = _state.withUnread(kind, false);
    await _save();
    _emit();
  }

  Future<void> setEnabled(ChurchUpdateKind kind, bool value) async {
    if (!_loaded) await load();
    try {
      _state = await _store.load();
    } catch (_) {}
    _state = _state.withEnabled(kind, value);
    if (!value) _state = _state.withUnread(kind, false);
    await _save();
    await _store.syncSchedule();
    _emit();
  }

  /// Saves the first-launch choice and marks onboarding complete.
  Future<void> completeOnboarding({required bool news, required bool bulletin}) async {
    if (!_loaded) await load();
    try {
      _state = await _store.load();
    } catch (_) {}
    _state = _state.copyWith(
      newsEnabled: news,
      bulletinEnabled: bulletin,
      onboardingDone: true,
    );
    await _save();
    await _store.syncSchedule();
    _emit();
    // Seed the baseline right away so posts already online never alert.
    if (news || bulletin) unawaited(checkNow());
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
