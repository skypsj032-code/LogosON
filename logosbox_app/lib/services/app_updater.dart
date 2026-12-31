import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// 5.26.208: in-app 1-tap APK updater for the Direct (sideload) flavor only.
/// The Play Store flavor (`app.logoson.player`) never shows or runs the updater.
const String kUpdateManifestUrl = 'https://logoson.pages.dev/update.json';
const String kUpdateManifestFallbackUrl = 'https://skypsj032-code.github.io/LogosON/update.json';
const String kPlayStorePackage = 'app.logoson.player';
const String kDirectPackage = 'yonsei_church.yonsei.tv.mod';
const String kAutoUpdateCheckPrefKey = 'logosbox.auto_update_check';

final RegExp _kValidVersionNamePattern = RegExp(r'^[vV]?\d+(\.\d+)*$');

/// 5.26.226: true when [version] is a dotted numeric version (optional leading v).
bool isValidVersionName(String version) =>
    _kValidVersionNamePattern.hasMatch(version.trim());

/// 5.26.226: compares dotted versions such as 5.26.226 (a leading v is ignored).
/// Returns <0, 0, >0. Non-numeric parts count as 0.
int compareVersionNames(String a, String b) {
  List<int> parts(String v) => v
      .trim()
      .replaceFirst(RegExp(r'^[vV]'), '')
      .split('.')
      .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
      .toList();
  final pa = parts(a);
  final pb = parts(b);
  final n = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < n; i++) {
    final x = i < pa.length ? pa[i] : 0;
    final y = i < pb.length ? pb[i] : 0;
    if (x != y) return x.compareTo(y);
  }
  return 0;
}

/// 5.26.226: persisted setting for automatic startup update check (Direct APK).
class UpdateCheckSettings {
  UpdateCheckSettings._();

  static final ValueNotifier<bool> autoCheckOnStart = ValueNotifier<bool>(true);

  static Future<bool> load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final enabled = prefs.getBool(kAutoUpdateCheckPrefKey) ?? true;
      autoCheckOnStart.value = enabled;
      return enabled;
    } catch (_) {
      return autoCheckOnStart.value;
    }
  }

  static Future<void> setAutoCheckOnStart(bool value) async {
    autoCheckOnStart.value = value;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(kAutoUpdateCheckPrefKey, value);
    } catch (_) {}
  }

  static Future<void> reset() async {
    autoCheckOnStart.value = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(kAutoUpdateCheckPrefKey);
    } catch (_) {}
  }
}

/// Pure rule used by the UI and tests: updater only on the Direct distribution.
bool updaterAllowedForDistribution(String? distribution) =>
    (distribution ?? 'direct').trim().toLowerCase() != 'playstore';

bool updaterAllowedForPackage(String? packageName) =>
    (packageName ?? '').trim() != kPlayStorePackage;

/// 5.26.208: one version block of the optional `changelog` array in update.json.
/// Accepts `{"version": "5.26.208", "changes": [...]}` or `{"versionName": ..., "notes": [...]}`.
class UpdateChangelogEntry {
  const UpdateChangelogEntry({required this.version, required this.changes});

  final String version;
  final List<String> changes;

  static List<UpdateChangelogEntry> parseList(Object? raw) {
    if (raw is! List) return const [];
    final out = <UpdateChangelogEntry>[];
    for (final item in raw) {
      if (item is Map) {
        final version = (item['version'] ?? item['versionName'] ?? '').toString().trim();
        final changesRaw = item['changes'] ?? item['notes'];
        final changes = changesRaw is List
            ? changesRaw.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
            : <String>[if (changesRaw != null && changesRaw.toString().trim().isNotEmpty) changesRaw.toString().trim()];
        if (version.isEmpty && changes.isEmpty) continue;
        out.add(UpdateChangelogEntry(version: version, changes: changes));
      } else if (item is String && item.trim().isNotEmpty) {
        out.add(UpdateChangelogEntry(version: '', changes: [item.trim()]));
      }
    }
    return out;
  }
}

class UpdateManifest {
  const UpdateManifest({
    required this.versionName,
    required this.versionCode,
    this.driveFileId = '',
    this.downloadUrl = '',
    this.sha256 = '',
    this.notes = const [],
    this.changelog = const [],
  });

  final String versionName;
  final int versionCode;
  final String driveFileId;
  final String downloadUrl;
  final String sha256;
  final List<String> notes;

  /// 5.26.208: optional version-by-version changes in update.json.
  final List<UpdateChangelogEntry> changelog;

  /// Parses `update.json`. Returns null for invalid JSON or a missing versionCode.
  static UpdateManifest? parse(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map) return null;
      final code = _asInt(decoded['versionCode']);
      if (code == null) return null;
      final notes = decoded['notes'];
      final changelog = decoded['changelog'];
      return UpdateManifest(
        versionName: (decoded['versionName'] ?? '').toString().trim(),
        versionCode: code,
        driveFileId: (decoded['driveFileId'] ?? '').toString().trim(),
        downloadUrl: (decoded['downloadUrl'] ?? '').toString().trim(),
        sha256: (decoded['sha256'] ?? '').toString().trim().toLowerCase(),
        notes: notes is List
            ? notes.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList()
            : const [],
        changelog: UpdateChangelogEntry.parseList(changelog),
      );
    } catch (_) {
      return null;
    }
  }

  static int? _asInt(Object? v) {
    if (v is int) return v;
    if (v is num) return v.toInt();
    if (v is String) return int.tryParse(v.trim());
    return null;
  }

  bool isNewerThan(int currentVersionCode) => versionCode > currentVersionCode;

  /// 5.26.226: changelog entries newer than [currentVersionName], newest first.
  /// Falls back to [notes] when no newer versioned changelog entry is available
  /// (unless [currentVersionName] is already equal to or newer than [versionName]).
  List<UpdateChangelogEntry> changesSince(String currentVersionName) {
    final current = currentVersionName.trim();
    if (isValidVersionName(current)) {
      final matched = changelog
          .where((entry) =>
              isValidVersionName(entry.version) &&
              entry.changes.isNotEmpty &&
              compareVersionNames(entry.version, current) > 0)
          .toList()
        ..sort((a, b) => compareVersionNames(b.version, a.version));
      if (matched.isNotEmpty) return matched;
      if (isValidVersionName(versionName) &&
          compareVersionNames(versionName, current) <= 0) {
        return const [];
      }
    }
    if (notes.isNotEmpty) {
      return [UpdateChangelogEntry(version: versionName, changes: notes)];
    }
    return const [];
  }

  /// 5.26.226: changelog entries at or older than [currentVersionName], newest first.
  List<UpdateChangelogEntry> olderChanges(String currentVersionName) {
    final current = currentVersionName.trim();
    if (!isValidVersionName(current)) return const [];
    final matched = changelog
        .where((entry) =>
            isValidVersionName(entry.version) &&
            entry.changes.isNotEmpty &&
            compareVersionNames(entry.version, current) <= 0)
        .toList()
      ..sort((a, b) => compareVersionNames(b.version, a.version));
    return matched;
  }

  /// 5.26.226: number of versions behind latest. Returns 0 when up to date.
  int versionsBehind({
    required int currentVersionCode,
    String currentVersionName = '',
  }) {
    if (currentVersionCode <= 0 || !isNewerThan(currentVersionCode)) return 0;
    final current = currentVersionName.trim();
    if (isValidVersionName(current)) {
      final versionedCount = changelog
          .where((entry) =>
              isValidVersionName(entry.version) &&
              entry.changes.isNotEmpty &&
              compareVersionNames(entry.version, current) > 0)
          .length;
      if (versionedCount > 0) return versionedCount;
    }
    return versionCode - currentVersionCode;
  }

  /// Google Drive direct download URL (confirm=t skips the virus-scan page).
  static String driveDirectUrl(String fileId) =>
      'https://drive.usercontent.google.com/download?id=${Uri.encodeQueryComponent(fileId.trim())}&export=download&confirm=t';

  /// downloadUrl wins when present; otherwise the Drive id; empty when neither.
  String get resolvedDownloadUrl {
    if (downloadUrl.isNotEmpty) return downloadUrl;
    if (driveFileId.isNotEmpty) return driveDirectUrl(driveFileId);
    return '';
  }

  /// Browser fallback page (Drive file view or the download URL).
  String get browserUrl {
    if (driveFileId.isNotEmpty) {
      return 'https://drive.google.com/file/d/${Uri.encodeComponent(driveFileId)}/view';
    }
    return downloadUrl;
  }
}

enum UpdateInstallResult { started, needsPermission, fallbackBrowser, unavailable, blocked }

class DownloadOutcome {
  const DownloadOutcome(this.status, {this.path, this.message});
  final String status; // ok | mismatch | failed | cancelled
  final String? path;
  final String? message;
  bool get ok => status == 'ok';
}

/// Native bridge for the updater (separate from [NativeBridge] to keep changes small).
class UpdaterNative {
  const UpdaterNative();

  static const _channel = MethodChannel('com.church.logosbox/native_engine');

  bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<String> distribution() async {
    if (!_android) return 'direct';
    try {
      return await _channel.invokeMethod<String>('getDistribution') ?? 'direct';
    } catch (_) {
      return 'direct';
    }
  }

  Future<Map<String, dynamic>> buildInfo() async {
    if (!_android) return const {};
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('getAppBuildInfo');
      return raw ?? const {};
    } catch (_) {
      return const {};
    }
  }

  Future<String?> cacheDir() async {
    if (!_android) return null;
    try {
      return await _channel.invokeMethod<String>('getCacheDirPath');
    } catch (_) {
      return null;
    }
  }

  Future<String?> sha256File(String path) async {
    if (!_android) return null;
    try {
      return await _channel.invokeMethod<String>('sha256File', {'path': path});
    } catch (_) {
      return null;
    }
  }

  Future<String> installApkFile(String path) async {
    if (!_android) return 'unavailable';
    try {
      return await _channel.invokeMethod<String>('installApkFile', {'path': path}) ?? 'unavailable';
    } catch (_) {
      return 'unavailable';
    }
  }

  Future<bool> openInstallPermissionSettings() async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('openInstallPermissionSettings') ?? false;
    } catch (_) {
      return false;
    }
  }
}

class AppUpdater {
  AppUpdater({http.Client? client, this.native = const UpdaterNative()})
      : _client = client ?? http.Client();

  final http.Client _client;
  final UpdaterNative native;

  Future<UpdateManifest?> fetchManifest({String url = kUpdateManifestUrl}) async {
    final manifest = await _fetchManifest(url);
    if (manifest == null && url == kUpdateManifestUrl) {
      return _fetchManifest(kUpdateManifestFallbackUrl);
    }
    return manifest;
  }

  /// 5.26.226: fetches both primary and fallback manifest URLs in parallel,
  /// ignoring individual errors/timeouts, and returns whichever has the higher
  /// versionCode (primary wins on ties).
  Future<UpdateManifest?> fetchLatestManifest({
    Duration timeout = const Duration(seconds: 6),
  }) async {
    final results = await Future.wait<UpdateManifest?>([
      _fetchManifest(kUpdateManifestUrl, timeout: timeout),
      _fetchManifest(kUpdateManifestFallbackUrl, timeout: timeout),
    ]);
    final primary = results[0];
    final fallback = results[1];
    if (primary == null) return fallback;
    if (fallback == null) return primary;
    if (fallback.versionCode > primary.versionCode) return fallback;
    return primary;
  }

  Future<UpdateManifest?> _fetchManifest(
    String url, {
    Duration timeout = const Duration(seconds: 12),
  }) async {
    try {
      final res = await _client
          .get(Uri.parse(url), headers: const {'Cache-Control': 'no-cache'})
          .timeout(timeout);
      if (res.statusCode != 200) return null;
      return UpdateManifest.parse(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  /// Downloads the APK into the app cache and verifies SHA-256 when provided.
  Future<DownloadOutcome> download(
    UpdateManifest manifest, {
    void Function(int received, int? total)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final url = manifest.resolvedDownloadUrl;
    if (url.isEmpty) return const DownloadOutcome('failed', message: '다운로드 주소가 아직 없어요.');
    final cache = await native.cacheDir();
    if (cache == null) return const DownloadOutcome('failed', message: '저장 공간을 찾지 못했어요.');
    final dir = Directory('$cache/updates');
    final file = File('${dir.path}/logoson-${manifest.versionCode}.apk');
    try {
      if (!dir.existsSync()) dir.createSync(recursive: true);
      final req = http.Request('GET', Uri.parse(url))..followRedirects = true;
      final res = await _client.send(req).timeout(const Duration(seconds: 30));
      if (res.statusCode != 200) {
        return DownloadOutcome('failed', message: '다운로드하지 못했어요 (${res.statusCode}).');
      }
      final sink = file.openWrite();
      var received = 0;
      try {
        await for (final chunk in res.stream) {
          if (isCancelled?.call() ?? false) {
            await sink.close();
            _deleteQuietly(file);
            return const DownloadOutcome('cancelled');
          }
          sink.add(chunk);
          received += chunk.length;
          onProgress?.call(received, res.contentLength);
        }
      } finally {
        await sink.close();
      }
      if (received == 0) {
        _deleteQuietly(file);
        return const DownloadOutcome('failed', message: '받은 파일이 비어 있어요.');
      }
      // Drive may answer with an HTML page instead of the APK.
      final head = await file.openRead(0, 64).fold<List<int>>(<int>[], (a, b) => a..addAll(b));
      final headText = String.fromCharCodes(head).trimLeft().toLowerCase();
      if (headText.startsWith('<!doctype') || headText.startsWith('<html')) {
        _deleteQuietly(file);
        return const DownloadOutcome(
          'failed',
          message: 'APK 대신 웹 페이지(로그인·권한 확인)가 내려왔어요. 아래 ‘브라우저로 받기’로 받아 주세요.',
        );
      }
      if (manifest.sha256.isNotEmpty) {
        final actual = (await native.sha256File(file.path))?.toLowerCase();
        if (actual == null || actual != manifest.sha256) {
          _deleteQuietly(file);
          return const DownloadOutcome('mismatch', message: '파일 검증(SHA-256)에 실패해 삭제했어요.');
        }
      }
      return DownloadOutcome('ok', path: file.path);
    } catch (_) {
      _deleteQuietly(file);
      return const DownloadOutcome('failed', message: '다운로드 중 연결이 끊겼어요.');
    }
  }

  Future<UpdateInstallResult> install(String path) async {
    if (!updaterAllowedForDistribution(await native.distribution())) {
      return UpdateInstallResult.blocked;
    }
    switch (await native.installApkFile(path)) {
      case 'started':
        return UpdateInstallResult.started;
      case 'permission':
        return UpdateInstallResult.needsPermission;
      case 'blocked':
        return UpdateInstallResult.blocked;
      default:
        return UpdateInstallResult.fallbackBrowser;
    }
  }

  static void _deleteQuietly(File f) {
    try {
      if (f.existsSync()) f.deleteSync();
    } catch (_) {}
  }
}
