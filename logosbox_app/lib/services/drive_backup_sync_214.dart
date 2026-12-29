import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'backup_codec.dart';

/// 5.26.214: Google Drive `appDataFolder` backup sync (pure Dart client).
///
/// Uses the existing local backup JSON (settings, playlists, schedules,
/// bookmarks, resume positions). API keys (`logoson_stt_secrets`) and email
/// addresses are stripped before anything is uploaded.
///
/// The OAuth access token comes from a native bridge or a Google Sign-In hook.
/// While no OAuth client is registered the feature reports "not configured"
/// honestly instead of pretending to succeed.

const String kDriveBackupFileName = 'logoson-backup.json';
const String kDriveFilesUrl = 'https://www.googleapis.com/drive/v3/files';
const String kDriveUploadUrl = 'https://www.googleapis.com/upload/drive/v3/files';
const String kDriveScope = 'https://www.googleapis.com/auth/drive.appdata';

const String kDriveLastBackupPrefKey = 'logosbox.drive_backup_last_at';
const String kDriveAutoSyncPrefKey = 'logosbox.drive_backup_auto';

/// Shown when Play Console / Google Cloud OAuth is not set up yet.
const String kDriveNotConfiguredMessage =
    'Play Console / Google Cloud OAuth 설정 후 활성화됩니다 · 지금은 아래 기기 내 파일 백업/복원을 사용하세요';
const String kDriveSecurityNote = 'API 키는 보안상 기기에만 보관돼요';

enum DriveSyncStatus { ok, notConfigured, noBackup, invalidBackup, unauthorized, failed }

class DriveSyncResult {
  const DriveSyncResult(this.status, {this.message = '', this.payload, this.mergedWithLocal = false});

  final DriveSyncStatus status;
  final String message;

  /// Downloaded (and possibly merged) backup JSON, for [DriveSyncStatus.ok] restores.
  final String? payload;
  final bool mergedWithLocal;

  bool get ok => status == DriveSyncStatus.ok;
}

/// Supplies an OAuth access token with the `drive.appdata` scope, or null.
typedef DriveTokenProvider = Future<String?> Function();

/// Default hook: asks the native side. Returns "not configured" when the
/// platform has no Google OAuth client registered (current state).
class DriveOAuthBridge214 {
  DriveOAuthBridge214({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('logoson/drive_backup_214');

  final MethodChannel _channel;

  Future<bool> isConfigured() async {
    try {
      return await _channel.invokeMethod<bool>('isOAuthConfigured') ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<String?> accessToken() async {
    try {
      final t = await _channel.invokeMethod<String>('getAccessToken');
      return (t == null || t.trim().isEmpty) ? null : t.trim();
    } catch (_) {
      return null;
    }
  }
}

final RegExp _emailRe = RegExp(r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}');
final RegExp _secretKeyRe = RegExp(
  r'(api[_\-]?key|secret|token|password|passwd|credential|authorization|e[_\-]?mail|stt[_\-]?key)',
  caseSensitive: false,
);
final RegExp _secretValueRe = RegExp(
  r'(AIza[0-9A-Za-z_\-]{10,}|gsk_[0-9A-Za-z_\-]{10,}|\bsk-[0-9A-Za-z_\-]{10,}|logoson_key:)',
  caseSensitive: false,
);

const Set<String> _userContentSections = {
  'timestampNotes',
  'transcripts',
  'reviewNotes',
};

Object? _scrub(Object? v, {bool inUserContent = false}) {
  if (v is Map) {
    final out = <String, dynamic>{};
    v.forEach((k, val) {
      final key = k.toString();
      if (!inUserContent &&
          (_secretKeyRe.hasMatch(key) || key.toLowerCase().contains('logoson_stt_secrets'))) {
        return;
      }
      if (inUserContent && key.toLowerCase().contains('logoson_stt_secrets')) return;
      final childUserContent = inUserContent || _userContentSections.contains(key);
      out[key] = _scrub(val, inUserContent: childUserContent);
    });
    return out;
  }
  if (v is List) return v.map((item) => _scrub(item, inUserContent: inUserContent)).toList();
  if (v is String) {
    if (_secretValueRe.hasMatch(v)) {
      return inUserContent ? v.replaceAll(_secretValueRe, '[REDACTED]') : '';
    }
    if (!inUserContent && _emailRe.hasMatch(v)) return '';
    return v;
  }
  return v;
}

/// Removes API keys, secret-looking fields and email addresses from backup JSON.
/// Throws [BackupFormatException] when the input is not a valid LogosON backup.
String sanitizeBackupForDrive(String backupJson) {
  parseBackup(backupJson); // validate format first
  final decoded = jsonDecode(backupJson.trim().replaceFirst('\uFEFF', ''));
  return jsonEncode(_scrub(decoded));
}

/// True when [backupJson] still contains an email or key-looking value.
bool backupContainsSecrets(String backupJson) =>
    _emailRe.hasMatch(backupJson) ||
    _secretValueRe.hasMatch(backupJson) ||
    backupJson.contains('logoson_stt_secrets');

List<Map<String, dynamic>> _unionById(List a, List b, String Function(Map<String, dynamic>) idOf) {
  final out = <Map<String, dynamic>>[];
  final seen = <String>{};
  for (final item in [...a, ...b]) {
    if (item is! Map) continue;
    final m = Map<String, dynamic>.from(item);
    final id = idOf(m);
    if (id.isEmpty || seen.add(id)) out.add(m);
  }
  return out;
}

/// Merges a remote backup into the local one. Local values win for settings and
/// resume positions; playlists, bookmarks and schedules are unioned.
String mergeBackupJson(String localJson, String remoteJson) {
  final local = Map<String, dynamic>.from(jsonDecode(sanitizeBackupForDrive(localJson)) as Map);
  final remote = Map<String, dynamic>.from(jsonDecode(sanitizeBackupForDrive(remoteJson)) as Map);

  final rSettings = remote['settings'] is Map ? Map<String, dynamic>.from(remote['settings'] as Map) : <String, dynamic>{};
  final lSettings = local['settings'] is Map ? Map<String, dynamic>.from(local['settings'] as Map) : <String, dynamic>{};
  final settings = <String, dynamic>{...rSettings, ...lSettings};
  if (rSettings['native'] is Map || lSettings['native'] is Map) {
    settings['native'] = {
      if (rSettings['native'] is Map) ...Map<String, dynamic>.from(rSettings['native'] as Map),
      if (lSettings['native'] is Map) ...Map<String, dynamic>.from(lSettings['native'] as Map),
    };
  }

  List listOf(Map m, String k) => m[k] is List ? m[k] as List : const [];
  final merged = <String, dynamic>{
    ...remote,
    ...local,
    'format': backupFormat,
    'version': backupSchemaVersion,
    'settings': settings,
    'playlists': _unionById(listOf(local, 'playlists'), listOf(remote, 'playlists'), (m) => '${m['id'] ?? ''}'),
    'bookmarks': _unionById(
      listOf(local, 'bookmarks'),
      listOf(remote, 'bookmarks'),
      (m) => '${m['url'] ?? m['id'] ?? jsonEncode(m)}',
    ),
    'schedules': _unionById(
      listOf(local, 'schedules'),
      listOf(remote, 'schedules'),
      (m) => '${m['id'] ?? jsonEncode(m)}',
    ),
    'resumeMap': {
      if (remote['resumeMap'] is Map) ...Map<String, dynamic>.from(remote['resumeMap'] as Map),
      if (local['resumeMap'] is Map) ...Map<String, dynamic>.from(local['resumeMap'] as Map),
    },
    'timestampNotes': _unionById(
      listOf(local, 'timestampNotes'),
      listOf(remote, 'timestampNotes'),
      (m) => '${m['id'] ?? jsonEncode(m)}',
    ),
    'transcripts': {
      if (remote['transcripts'] is Map) ...Map<String, dynamic>.from(remote['transcripts'] as Map),
      if (local['transcripts'] is Map) ...Map<String, dynamic>.from(local['transcripts'] as Map),
    },
    'reviewNotes': {
      if (remote['reviewNotes'] is Map) ...Map<String, dynamic>.from(remote['reviewNotes'] as Map),
      if (local['reviewNotes'] is Map) ...Map<String, dynamic>.from(local['reviewNotes'] as Map),
    },
  };
  final out = jsonEncode(merged);
  parseBackup(out);
  return out;
}

class DriveBackupSync214 {
  DriveBackupSync214({
    http.Client? client,
    this.tokenProvider,
    this.configuredCheck,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final DriveTokenProvider? tokenProvider;
  final Future<bool> Function()? configuredCheck;
  final DriveOAuthBridge214 _bridge = DriveOAuthBridge214();

  /// Whether a Google OAuth client is registered for this app.
  Future<bool> isConfigured() async {
    final check = configuredCheck;
    if (check != null) return check();
    if (tokenProvider != null) return true;
    return _bridge.isConfigured();
  }

  Future<String?> _token() async {
    if (!await isConfigured()) return null;
    final provider = tokenProvider;
    final t = provider != null ? await provider() : await _bridge.accessToken();
    return (t == null || t.trim().isEmpty) ? null : t.trim();
  }

  Map<String, String> _auth(String token) => {'Authorization': 'Bearer $token'};

  Future<String?> _findFileId(String token) async {
    final uri = Uri.parse(kDriveFilesUrl).replace(queryParameters: {
      'spaces': 'appDataFolder',
      'q': "name = '$kDriveBackupFileName' and trashed = false",
      'fields': 'files(id,name,modifiedTime)',
      'orderBy': 'modifiedTime desc',
      'pageSize': '1',
    });
    final res = await _client.get(uri, headers: _auth(token)).timeout(const Duration(seconds: 20));
    if (res.statusCode == 401 || res.statusCode == 403) throw const _DriveAuthException();
    if (res.statusCode != 200) throw StateError('list ${res.statusCode}');
    final body = jsonDecode(utf8.decode(res.bodyBytes));
    final files = body is Map ? body['files'] : null;
    if (files is List && files.isNotEmpty && files.first is Map) {
      return (files.first as Map)['id']?.toString();
    }
    return null;
  }

  Future<String?> _download(String token, String fileId) async {
    final uri = Uri.parse('$kDriveFilesUrl/$fileId').replace(queryParameters: {'alt': 'media'});
    final res = await _client.get(uri, headers: _auth(token)).timeout(const Duration(seconds: 30));
    if (res.statusCode == 401 || res.statusCode == 403) throw const _DriveAuthException();
    if (res.statusCode == 404) return null;
    if (res.statusCode != 200) throw StateError('download ${res.statusCode}');
    return utf8.decode(res.bodyBytes);
  }

  Future<void> _upload(String token, String payload, String? existingId) async {
    http.Response res;
    if (existingId != null) {
      res = await _client
          .patch(
            Uri.parse('$kDriveUploadUrl/$existingId').replace(queryParameters: {'uploadType': 'media'}),
            headers: {..._auth(token), 'Content-Type': 'application/json; charset=utf-8'},
            body: utf8.encode(payload),
          )
          .timeout(const Duration(seconds: 30));
    } else {
      const boundary = 'logoson_drive_backup_214';
      final metadata = jsonEncode({
        'name': kDriveBackupFileName,
        'parents': ['appDataFolder'],
        'mimeType': 'application/json',
      });
      final body = '--$boundary\r\n'
          'Content-Type: application/json; charset=UTF-8\r\n\r\n'
          '$metadata\r\n'
          '--$boundary\r\n'
          'Content-Type: application/json; charset=UTF-8\r\n\r\n'
          '$payload\r\n'
          '--$boundary--';
      res = await _client
          .post(
            Uri.parse(kDriveUploadUrl).replace(queryParameters: {'uploadType': 'multipart'}),
            headers: {..._auth(token), 'Content-Type': 'multipart/related; boundary=$boundary'},
            body: utf8.encode(body),
          )
          .timeout(const Duration(seconds: 30));
    }
    if (res.statusCode == 401 || res.statusCode == 403) throw const _DriveAuthException();
    if (res.statusCode < 200 || res.statusCode >= 300) throw StateError('upload ${res.statusCode}');
  }

  DriveSyncResult _mapError(Object e) {
    if (e is _DriveAuthException) {
      return const DriveSyncResult(DriveSyncStatus.unauthorized, message: 'Google 계정 연결이 만료됐어요. 다시 연결해 주세요.');
    }
    if (e is BackupFormatException) {
      return const DriveSyncResult(DriveSyncStatus.invalidBackup, message: '올바른 로고스온 백업이 아니에요.');
    }
    return const DriveSyncResult(DriveSyncStatus.failed, message: 'Google 드라이브와 통신하지 못했어요. 잠시 후 다시 시도해 주세요.');
  }

  static const DriveSyncResult _notConfigured = DriveSyncResult(
    DriveSyncStatus.notConfigured,
    message: kDriveNotConfiguredMessage,
  );

  /// Uploads [localBackupJson] (sanitized). When [merge] is true and a remote
  /// backup exists, the two are merged before upload.
  Future<DriveSyncResult> backupNow(String localBackupJson, {bool merge = true}) async {
    final token = await _token();
    if (token == null) return _notConfigured;
    try {
      var payload = sanitizeBackupForDrive(localBackupJson);
      final id = await _findFileId(token);
      var merged = false;
      if (merge && id != null) {
        final remote = await _download(token, id);
        if (remote != null && remote.trim().isNotEmpty) {
          try {
            payload = mergeBackupJson(payload, remote);
            merged = true;
          } on BackupFormatException {
            // Remote copy is unreadable; replace it with this device's backup.
          }
        }
      }
      await _upload(token, payload, id);
      await _saveLastBackup(DateTime.now());
      return DriveSyncResult(DriveSyncStatus.ok, message: 'Google 드라이브에 백업했어요.', payload: payload, mergedWithLocal: merged);
    } catch (e) {
      return _mapError(e);
    }
  }

  /// Downloads the Drive backup. When [localBackupJson] is given and [merge] is
  /// true, the result is merged with local data (local settings win).
  Future<DriveSyncResult> restoreFromDrive({String? localBackupJson, bool merge = false}) async {
    final token = await _token();
    if (token == null) return _notConfigured;
    try {
      final id = await _findFileId(token);
      final remote = id == null ? null : await _download(token, id);
      if (remote == null || remote.trim().isEmpty) {
        return const DriveSyncResult(DriveSyncStatus.noBackup, message: 'Google 드라이브에 저장된 백업이 없어요.');
      }
      var payload = sanitizeBackupForDrive(remote);
      var merged = false;
      if (merge && localBackupJson != null) {
        payload = mergeBackupJson(localBackupJson, payload);
        merged = true;
      }
      return DriveSyncResult(DriveSyncStatus.ok, payload: payload, mergedWithLocal: merged);
    } catch (e) {
      return _mapError(e);
    }
  }

  Future<void> _saveLastBackup(DateTime at) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(kDriveLastBackupPrefKey, at.toIso8601String());
  }

  static Future<DateTime?> lastBackupAt() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(kDriveLastBackupPrefKey);
    return raw == null ? null : DateTime.tryParse(raw);
  }

  static Future<bool> autoSyncEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(kDriveAutoSyncPrefKey) ?? false;
  }

  static Future<void> setAutoSyncEnabled(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kDriveAutoSyncPrefKey, value);
  }
}

class _DriveAuthException implements Exception {
  const _DriveAuthException();
}
