import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'live_relay.dart';
import 'native_bridge.dart';
import 'recording_event_223.dart';

const String kServerCaptureHost = 'logoson-live.search-trends.workers.dev';
const String kServerCaptureBaseUrl = 'https://$kServerCaptureHost';
const String kServerCaptureDownloadedKeysPref =
    'logoson_server_capture_downloaded_keys_v1';

final RegExp kServerCaptureKeyPattern =
    RegExp(r'^rec/\d{8}-\d{4}(-\d{1,2})?\.(m4a|mp4)$');

enum ServerCaptureState {
  idle,
  requested,
  recording,
  uploading,
  done,
  error;

  static ServerCaptureState parse(Object? raw) {
    return switch (raw?.toString().trim().toLowerCase()) {
      'requested' => ServerCaptureState.requested,
      'recording' => ServerCaptureState.recording,
      'uploading' => ServerCaptureState.uploading,
      'done' => ServerCaptureState.done,
      'error' => ServerCaptureState.error,
      _ => ServerCaptureState.idle,
    };
  }
}

enum ServerCaptureDownloadState { idle, downloading, saved, failed }

class ServerCaptureStatus {
  const ServerCaptureStatus({
    this.kind = 'audio',
    this.state = ServerCaptureState.idle,
    this.stopRequested = false,
    this.session,
    this.startedAt,
    this.stoppedAt,
    this.key,
    this.bytes,
    this.durSec,
    this.err,
    this.updatedAt,
    this.recorderSeenAt,
  });

  const ServerCaptureStatus.idle()
      : kind = 'audio',
        state = ServerCaptureState.idle,
        stopRequested = false,
        session = null,
        startedAt = null,
        stoppedAt = null,
        key = null,
        bytes = null,
        durSec = null,
        err = null,
        updatedAt = null,
        recorderSeenAt = null;

  final String kind;
  final ServerCaptureState state;
  final bool stopRequested;
  final String? session;
  final int? startedAt;
  final int? stoppedAt;
  final String? key;
  final int? bytes;
  final double? durSec;
  final String? err;
  final int? updatedAt;
  final int? recorderSeenAt;

  bool get isVideo => kind == 'video';
  bool get isActive =>
      state == ServerCaptureState.requested ||
      state == ServerCaptureState.recording ||
      state == ServerCaptureState.uploading;

  static ServerCaptureStatus? fromJson(Map<String, dynamic> json) {
    if (json['ok'] != true) return null;
    final rawKey = (json['key'] as String?)?.trim();
    final validKey =
        rawKey != null && kServerCaptureKeyPattern.hasMatch(rawKey)
            ? rawKey
            : null;
    final rawKind = (json['kind'] as String?)?.trim().toLowerCase();
    final String kind;
    if (rawKind == 'video') {
      kind = 'video';
    } else if (rawKind == 'audio') {
      kind = 'audio';
    } else if (validKey != null && validKey.endsWith('.mp4')) {
      kind = 'video';
    } else {
      kind = 'audio';
    }
    return ServerCaptureStatus(
      kind: kind,
      state: ServerCaptureState.parse(json['state']),
      stopRequested: json['stopRequested'] == true,
      session: (json['session'] as String?)?.trim(),
      startedAt: (json['startedAt'] as num?)?.toInt(),
      stoppedAt: (json['stoppedAt'] as num?)?.toInt(),
      key: validKey,
      bytes: (json['bytes'] as num?)?.toInt(),
      durSec: (json['durSec'] as num?)?.toDouble(),
      err: (json['err'] as String?)?.trim(),
      updatedAt: (json['updatedAt'] as num?)?.toInt(),
      recorderSeenAt: (json['recorderSeenAt'] as num?)?.toInt(),
    );
  }
}

/// Converts any raw server error string into a safe Korean message with zero
/// URLs, secrets, keys, or internal stack traces.
String sanitizeServerCaptureError(
  String? rawErr, {
  required String kind,
  bool hasPartialKey = false,
}) {
  final isVideo = kind == 'video';
  final noun = isVideo ? '녹화' : '녹음';
  if (hasPartialKey) {
    return '$noun가 중단되어 일부만 저장됐어요.';
  }
  final lower = (rawErr ?? '').toLowerCase();
  if (lower.contains('partial') ||
      lower.contains('interrupt') ||
      lower.contains('abort') ||
      lower.contains('중단')) {
    return '$noun가 중단되어 일부만 저장됐어요.';
  }
  if (lower.contains('offline') ||
      lower.contains('no_stream') ||
      lower.contains('not_live') ||
      lower.contains('no_broadcast')) {
    return '지금은 방송 중이 아니에요.';
  }
  if (lower.contains('limit') ||
      lower.contains('max_dur') ||
      lower.contains('4h')) {
    return '최대 4시간에 도달해 자동으로 멈췄어요.';
  }
  if (lower.contains('upload') ||
      lower.contains('storage') ||
      lower.contains('put')) {
    return '파일을 올리지 못했어요. 잠시 후 다시 시도해 주세요.';
  }
  if (lower.contains('timeout') ||
      lower.contains('stall') ||
      lower.contains('worker') ||
      lower.contains('recorder')) {
    return '서버 응답이 지연되고 있어요. 잠시 후 다시 시도해 주세요.';
  }
  return '서버에서 $noun을 마치지 못했어요. 다시 시도해 주세요.';
}

typedef ServerCaptureDownloadSaver = Future<({String status, String? uri})>
    Function({
  required String key,
  required String kind,
  required String title,
});

typedef ServerCaptureExistingNamesLoader = Future<List<String>> Function(
  String kind,
);

/// 5.26.225: Admin-only manual server audio/video capture controller and
/// automatic MediaStore downloader (once per key, Wi-Fi and cellular allowed).
class ServerCaptureService extends ChangeNotifier {
  ServerCaptureService({
    http.Client? client,
    Future<String?> Function()? passwordLoader,
    ServerCaptureDownloadSaver? downloadSaver,
    ServerCaptureExistingNamesLoader? existingNamesLoader,
    DateTime Function()? now,
    this.pollInterval = const Duration(seconds: 4),
    this.timeout = const Duration(seconds: 10),
  })  : _injectedClient = client,
        _passwordLoader = passwordLoader ?? LiveRelay.loadPassword,
        _customDownloadSaver = downloadSaver,
        _customExistingNamesLoader = existingNamesLoader,
        _now = now ?? LiveRelay.clock {
    LiveRelay.lockChanges.addListener(_handleRelayLockOrRoleChange);
    LiveRelay.adminChanges.addListener(_handleRelayLockOrRoleChange);
  }

  static final ServerCaptureService instance = ServerCaptureService();

  http.Client? _injectedClient;
  http.Client? _ownedClient;
  Future<String?> Function() _passwordLoader;
  ServerCaptureDownloadSaver? _customDownloadSaver;
  ServerCaptureExistingNamesLoader? _customExistingNamesLoader;
  DateTime Function() _now;
  final Duration pollInterval;
  final Duration timeout;

  ServerCaptureStatus _status = const ServerCaptureStatus.idle();
  bool _busy = false;
  bool _polling = false;
  bool _foreground = true;
  int _activeCards = 0;
  int _generation = 0;
  ServerCaptureDownloadState _downloadState = ServerCaptureDownloadState.idle;
  String? _savedUri;
  String? _savedTitle;
  String? _savedKey;
  String? _localError;
  String? _latestLiveBr;

  Timer? _pollTimer;
  Timer? _elapsedTimer;

  final Set<String> _downloadedKeys = <String>{};
  bool _downloadedKeysLoaded = false;
  final Set<String> _downloadingKeys = <String>{};
  Future<void>? _pendingDownload;

  ServerCaptureStatus get status => _status;
  bool get busy => _busy;
  ServerCaptureDownloadState get downloadState => _downloadState;
  String? get savedUri => _savedUri;
  String? get savedTitle => _savedTitle;
  String? get savedKey => _savedKey;
  String? get localError => _localError;
  bool get isPollingScheduled => _pollTimer != null;
  String? get latestLiveBr => _latestLiveBr;

  set latestLiveBr(String? value) {
    final trimmed = value?.trim();
    if (trimmed != null && trimmed.isNotEmpty) {
      _latestLiveBr = trimmed;
    }
  }

  void setClient(http.Client? client) {
    if (client != null) _injectedClient = client;
  }

  http.Client _effectiveClient() {
    if (_injectedClient != null) return _injectedClient!;
    return _ownedClient ??= http.Client();
  }

  Duration get elapsed {
    if (_status.state == ServerCaptureState.done ||
        _status.state == ServerCaptureState.error) {
      if (_status.durSec != null && _status.durSec! > 0) {
        return Duration(seconds: _status.durSec!.round());
      }
      if (_status.startedAt != null &&
          _status.stoppedAt != null &&
          _status.stoppedAt! >= _status.startedAt!) {
        return Duration(milliseconds: _status.stoppedAt! - _status.startedAt!);
      }
    }
    final started = _status.startedAt;
    if (started == null) return Duration.zero;
    final diff = _now().millisecondsSinceEpoch - started;
    return diff > 0 ? Duration(milliseconds: diff) : Duration.zero;
  }

  static String formatDuration(Duration d) {
    final totalSec = d.inSeconds < 0 ? 0 : d.inSeconds;
    final h = (totalSec ~/ 3600).toString().padLeft(2, '0');
    final m = ((totalSec % 3600) ~/ 60).toString().padLeft(2, '0');
    final s = (totalSec % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  void _handleRelayLockOrRoleChange() {
    if (!LiveRelay.isAdmin) {
      resetState();
    } else {
      _syncTimers();
    }
  }

  void attachCard() {
    _activeCards++;
    _syncTimers();
  }

  void detachCard() {
    if (_activeCards > 0) _activeCards--;
    _syncTimers();
  }

  void setForeground(bool foreground) {
    if (_foreground == foreground) return;
    _foreground = foreground;
    if (!foreground) {
      _cancelTimers();
    } else {
      _syncTimers();
      if (LiveRelay.isAdmin && _activeCards > 0) {
        unawaited(refreshStatus(silent: true));
      }
    }
  }

  void _cancelTimers() {
    _pollTimer?.cancel();
    _pollTimer = null;
    _elapsedTimer?.cancel();
    _elapsedTimer = null;
  }

  void _syncTimers() {
    if (!LiveRelay.isAdmin || !_foreground || _activeCards <= 0) {
      _cancelTimers();
      return;
    }
    if (_status.isActive) {
      _pollTimer ??= Timer(pollInterval, () {
        _pollTimer = null;
        if (LiveRelay.isAdmin && _foreground && _activeCards > 0) {
          unawaited(refreshStatus(silent: true));
        }
      });
    } else {
      _pollTimer?.cancel();
      _pollTimer = null;
    }
    if (_status.state == ServerCaptureState.recording) {
      _elapsedTimer ??= Timer.periodic(
        const Duration(seconds: 1),
        (_) => notifyListeners(),
      );
    } else {
      _elapsedTimer?.cancel();
      _elapsedTimer = null;
    }
  }

  void resetState() {
    _generation++;
    _cancelTimers();
    _status = const ServerCaptureStatus.idle();
    _busy = false;
    _polling = false;
    _downloadState = ServerCaptureDownloadState.idle;
    _savedUri = null;
    _savedTitle = null;
    _savedKey = null;
    _localError = null;
    _downloadingKeys.clear();
    notifyListeners();
  }

  Future<http.Response?> _postJson(
    String path,
    Map<String, Object?> payload,
    int gen,
  ) async {
    final uri = Uri.parse('$kServerCaptureBaseUrl$path');
    if (uri.scheme != 'https' || uri.host != kServerCaptureHost) {
      return null;
    }
    final req = http.Request('POST', uri)
      ..followRedirects = false
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode(payload);
    final res = await _effectiveClient()
        .send(req)
        .then(http.Response.fromStream)
        .timeout(timeout);
    if (gen != _generation) return null;
    if (res.statusCode == 403) {
      await LiveRelay.lock(force: true);
      return null;
    }
    if (res.statusCode == 429) {
      await LiveRelay.recordRateLimited();
      _localError = '요청이 많아 잠시 후 다시 시도해 주세요.';
      notifyListeners();
      return null;
    }
    return res;
  }

  Future<bool> refreshStatus({bool silent = false}) async {
    if (!LiveRelay.isAdmin || _polling) return false;
    final gen = _generation;
    _polling = true;
    try {
      final password = await _passwordLoader();
      if (gen != _generation || !LiveRelay.isAdmin) return false;
      if (password == null || password.isEmpty) {
        resetState();
        return false;
      }
      final res = await _postJson('/v1/rec/status', {'p': password}, gen);
      if (res == null || gen != _generation || !LiveRelay.isAdmin) return false;
      if (res.statusCode != 200) {
        if (!silent) {
          _localError = '서버 상태를 확인하지 못했어요. 잠시 후 다시 시도해 주세요.';
          notifyListeners();
        }
        return false;
      }
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map<String, dynamic>) return false;
      final parsed = ServerCaptureStatus.fromJson(decoded);
      if (parsed == null) return false;
      await _applyStatus(parsed, gen);
      return true;
    } catch (_) {
      if (!silent && gen == _generation) {
        _localError = '서버 상태를 확인하지 못했어요. 잠시 후 다시 시도해 주세요.';
        notifyListeners();
      }
      return false;
    } finally {
      _polling = false;
      if (gen == _generation) _syncTimers();
    }
  }

  Future<bool> start(String kind) async {
    if (_busy || !LiveRelay.isAdmin || _status.isActive) return false;
    final normalized = kind == 'video' ? 'video' : 'audio';
    final gen = _generation;
    _busy = true;
    _localError = null;
    notifyListeners();
    try {
      final password = await _passwordLoader();
      if (gen != _generation || !LiveRelay.isAdmin) return false;
      if (password == null || password.isEmpty) {
        resetState();
        return false;
      }
      final res = await _postJson(
        '/v1/rec/start',
        {'p': password, 'kind': normalized},
        gen,
      );
      if (res == null || gen != _generation || !LiveRelay.isAdmin) return false;
      if (res.statusCode != 200) {
        _localError = normalized == 'video'
            ? '서버 녹화를 시작하지 못했어요. 잠시 후 다시 시도해 주세요.'
            : '서버 녹음을 시작하지 못했어요. 잠시 후 다시 시도해 주세요.';
        return false;
      }
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map<String, dynamic>) return false;
      final parsed = ServerCaptureStatus.fromJson(decoded);
      if (parsed == null) return false;
      await _applyStatus(parsed, gen);
      return true;
    } catch (_) {
      if (gen == _generation) {
        _localError = normalized == 'video'
            ? '서버 녹화를 시작하지 못했어요. 잠시 후 다시 시도해 주세요.'
            : '서버 녹음을 시작하지 못했어요. 잠시 후 다시 시도해 주세요.';
      }
      return false;
    } finally {
      if (gen == _generation) {
        _busy = false;
        _syncTimers();
        notifyListeners();
      }
    }
  }

  Future<bool> stop() async {
    if (_busy || !LiveRelay.isAdmin || _status.stopRequested) return false;
    final gen = _generation;
    _busy = true;
    _localError = null;
    notifyListeners();
    try {
      final password = await _passwordLoader();
      if (gen != _generation || !LiveRelay.isAdmin) return false;
      if (password == null || password.isEmpty) {
        resetState();
        return false;
      }
      final res = await _postJson('/v1/rec/stop', {'p': password}, gen);
      if (res == null || gen != _generation || !LiveRelay.isAdmin) return false;
      if (res.statusCode != 200) {
        _localError = '중지 요청을 보내지 못했어요. 다시 시도해 주세요.';
        return false;
      }
      final decoded = jsonDecode(utf8.decode(res.bodyBytes));
      if (decoded is! Map<String, dynamic>) return false;
      final parsed = ServerCaptureStatus.fromJson(decoded);
      if (parsed == null) return false;
      await _applyStatus(parsed, gen);
      return true;
    } catch (_) {
      if (gen == _generation) {
        _localError = '중지 요청을 보내지 못했어요. 다시 시도해 주세요.';
      }
      return false;
    } finally {
      if (gen == _generation) {
        _busy = false;
        _syncTimers();
        notifyListeners();
      }
    }
  }

  Future<void> _applyStatus(ServerCaptureStatus next, int gen) async {
    if (gen != _generation || !LiveRelay.isAdmin) return;
    _status = next;
    _localError = null;
    await _loadDownloadedKeys();
    if (gen != _generation || !LiveRelay.isAdmin) return;

    final key = next.key;
    final shouldAutoDownload =
        (next.state == ServerCaptureState.done ||
            next.state == ServerCaptureState.error) &&
        key != null &&
        kServerCaptureKeyPattern.hasMatch(key);

    if (shouldAutoDownload) {
      if (_downloadedKeys.contains(key)) {
        _savedKey = key;
        if (_downloadState != ServerCaptureDownloadState.downloading) {
          _downloadState = ServerCaptureDownloadState.saved;
        }
      } else {
        _pendingDownload = _downloadForStatus(next, gen);
        unawaited(_pendingDownload);
      }
    } else if (next.isActive || next.state == ServerCaptureState.idle) {
      if (_downloadingKeys.isEmpty) {
        _downloadState = ServerCaptureDownloadState.idle;
      }
    }

    _syncTimers();
    notifyListeners();
  }

  Future<void> retryDownload() async {
    if (!LiveRelay.isAdmin) return;
    final key = _status.key;
    if (key == null || !kServerCaptureKeyPattern.hasMatch(key)) return;
    _pendingDownload = _downloadForStatus(_status, _generation, force: true);
    await _pendingDownload;
  }

  Future<void> _loadDownloadedKeys() async {
    if (_downloadedKeysLoaded) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_downloadedKeysLoaded) return;
      final raw = prefs.getString(kServerCaptureDownloadedKeysPref);
      _downloadedKeysLoaded = true;
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        for (final item in decoded) {
          if (item is String && kServerCaptureKeyPattern.hasMatch(item)) {
            _downloadedKeys.add(item);
          }
        }
      }
    } catch (_) {
      _downloadedKeysLoaded = true;
    }
  }

  Future<void> _recordDownloadedKey(String key) async {
    await _loadDownloadedKeys();
    _downloadedKeys.add(key);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        kServerCaptureDownloadedKeysPref,
        jsonEncode(_downloadedKeys.toList(growable: false)),
      );
    } catch (_) {
      // Keep in-memory set even if preferences fail.
    }
  }

  Future<List<String>> _loadExistingNames(String kind) async {
    final loader = _customExistingNamesLoader;
    if (loader != null) {
      try {
        return await loader(kind);
      } catch (_) {
        return const [];
      }
    }
    try {
      final rows = await const NativeBridge().listRecordings();
      if (rows == null) return const [];
      final names = <String>[];
      for (final row in rows) {
        if (row['kind']?.toString() != kind) continue;
        final name = row['name']?.toString().trim() ?? '';
        if (name.isNotEmpty) names.add(name);
      }
      return names;
    } catch (_) {
      return const [];
    }
  }

  /// Builds the MediaStore file title (without extension) for [target].
  /// Applies [RecordingEventNaming.buildEventTitle] when a church event matches;
  /// otherwise uses KST date/time (`연세중앙교회 생방송 YYYYMMDD_HHMMSS`).
  Future<String> buildTitleForStatus(ServerCaptureStatus target) async {
    final startUtc = target.startedAt != null
        ? DateTime.fromMillisecondsSinceEpoch(target.startedAt!, isUtc: true)
        : _now().toUtc();
    final kst = startUtc.add(const Duration(hours: 9));
    final kstLocal = DateTime(
      kst.year,
      kst.month,
      kst.day,
      kst.hour,
      kst.minute,
      kst.second,
    );
    RecordingEventPeriod? manualEvent;
    try {
      manualEvent = await RecordingEventStore.load();
    } catch (_) {
      manualEvent = null;
    }
    final existing = await _loadExistingNames(target.kind);
    final eventTitle = RecordingEventNaming.buildEventTitle(
      localStart: kstLocal,
      manualEvent: manualEvent,
      liveBr: _latestLiveBr,
      existingFileNames: existing,
    );
    if (eventTitle != null && eventTitle.isNotEmpty) return eventTitle;

    String two(int v) => v.toString().padLeft(2, '0');
    final y = kstLocal.year.toString().padLeft(4, '0');
    final stamp =
        '$y${two(kstLocal.month)}${two(kstLocal.day)}_${two(kstLocal.hour)}${two(kstLocal.minute)}${two(kstLocal.second)}';
    return '연세중앙교회 생방송 $stamp';
  }

  Future<void> _downloadForStatus(
    ServerCaptureStatus target,
    int gen, {
    bool force = false,
  }) async {
    final key = target.key;
    if (key == null || !kServerCaptureKeyPattern.hasMatch(key)) return;
    await _loadDownloadedKeys();
    if (gen != _generation || !LiveRelay.isAdmin) return;
    if (!force && _downloadedKeys.contains(key)) {
      _savedKey = key;
      _downloadState = ServerCaptureDownloadState.saved;
      notifyListeners();
      return;
    }
    if (!_downloadingKeys.add(key)) return;
    _downloadState = ServerCaptureDownloadState.downloading;
    notifyListeners();
    try {
      final title = await buildTitleForStatus(target);
      if (gen != _generation || !LiveRelay.isAdmin) return;
      final saver = _customDownloadSaver ??
          ({
            required String key,
            required String kind,
            required String title,
          }) =>
              const NativeBridge().saveServerCapture(
                key: key,
                kind: kind,
                title: title,
              );
      final result = await saver(key: key, kind: target.kind, title: title);
      final uri = result.uri?.trim();
      if (result.status == 'ok' && uri != null && uri.isNotEmpty) {
        // Persist dedupe key even if LiveRelay.lock() raced with publish completion
        // so re-unlocking never re-downloads an already published file.
        await _recordDownloadedKey(key);
        if (gen != _generation || !LiveRelay.isAdmin) return;
        _savedUri = uri;
        _savedTitle = title;
        _savedKey = key;
        _downloadState = ServerCaptureDownloadState.saved;
        notifyListeners();
        return;
      }
      if (gen != _generation || !LiveRelay.isAdmin) return;
      if (result.status == 'forbidden') {
        await LiveRelay.lock(force: true);
        return;
      }
      if (result.status == 'rateLimited') {
        await LiveRelay.recordRateLimited();
        _downloadState = ServerCaptureDownloadState.failed;
        notifyListeners();
        return;
      }
      _downloadState = ServerCaptureDownloadState.failed;
      notifyListeners();
    } catch (_) {
      if (gen == _generation && LiveRelay.isAdmin) {
        _downloadState = ServerCaptureDownloadState.failed;
        notifyListeners();
      }
    } finally {
      if (gen == _generation) {
        _downloadingKeys.remove(key);
      }
    }
  }

  @visibleForTesting
  Future<void> waitForPendingDownloadForTest() async {
    final pending = _pendingDownload;
    if (pending != null) await pending;
  }

  @visibleForTesting
  Future<void> simulateRestartForTest() async {
    await waitForPendingDownloadForTest();
    _generation++;
    _cancelTimers();
    _status = const ServerCaptureStatus.idle();
    _busy = false;
    _polling = false;
    _downloadState = ServerCaptureDownloadState.idle;
    _savedUri = null;
    _savedTitle = null;
    _savedKey = null;
    _localError = null;
    _downloadingKeys.clear();
    _downloadedKeys.clear();
    _downloadedKeysLoaded = false;
    notifyListeners();
  }

  @visibleForTesting
  void configureForTest({
    http.Client? client,
    Future<String?> Function()? passwordLoader,
    ServerCaptureDownloadSaver? downloadSaver,
    ServerCaptureExistingNamesLoader? existingNamesLoader,
    DateTime Function()? now,
  }) {
    _injectedClient = client;
    _passwordLoader = passwordLoader ?? LiveRelay.loadPassword;
    _customDownloadSaver = downloadSaver;
    _customExistingNamesLoader = existingNamesLoader;
    _now = now ?? LiveRelay.clock;
  }

  @visibleForTesting
  void resetForTest() {
    _generation++;
    _cancelTimers();
    _injectedClient = null;
    _passwordLoader = LiveRelay.loadPassword;
    _customDownloadSaver = null;
    _customExistingNamesLoader = null;
    _now = LiveRelay.clock;
    _status = const ServerCaptureStatus.idle();
    _busy = false;
    _polling = false;
    _foreground = true;
    _activeCards = 0;
    _downloadState = ServerCaptureDownloadState.idle;
    _savedUri = null;
    _savedTitle = null;
    _savedKey = null;
    _localError = null;
    _latestLiveBr = null;
    _downloadedKeys.clear();
    _downloadedKeysLoaded = false;
    _downloadingKeys.clear();
    _pendingDownload = null;
    notifyListeners();
  }

  @override
  void dispose() {
    LiveRelay.lockChanges.removeListener(_handleRelayLockOrRoleChange);
    LiveRelay.adminChanges.removeListener(_handleRelayLockOrRoleChange);
    _cancelTimers();
    _ownedClient?.close();
    super.dispose();
  }
}
