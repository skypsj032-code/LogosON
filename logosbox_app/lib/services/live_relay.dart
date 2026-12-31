import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;

const String kLiveRelayEndpoint =
    'https://logoson-live.search-trends.workers.dev/v1/live';

enum LiveRelayUnlockResult { unlocked, wrong, failed }

/// 5.26.223: password lives in the existing Android KeyStore-backed storage.
/// Stream URLs and lockout state are kept in memory only.
class LiveRelay {
  LiveRelay._();

  static const _channel = MethodChannel('com.church.logosbox/native_engine');
  static const timeout = Duration(seconds: 4);
  static final Set<String> _hosts = <String>{};
  static final Set<String> _encoded = <String>{};
  static final Expando<bool> _hiddenVideos = Expando<bool>();
  static final ValueNotifier<int> tabChanges = ValueNotifier<int>(0);
  static final ValueNotifier<int> lockChanges = ValueNotifier<int>(0);
  static bool _revoked = false;
  static String? _password;
  static int _wrong = 0;
  static DateTime? _blockedUntil;
  static bool _unlocking = false;
  static int generation = 0;

  @visibleForTesting
  static DateTime Function() now = DateTime.now;

  static bool get _android =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static DateTime clock() => now();

  static bool get blocked {
    final until = _blockedUntil;
    if (until == null) return false;
    if (now().isBefore(until)) return true;
    _blockedUntil = null;
    _wrong = 0;
    return false;
  }

  static Duration get blockRemaining {
    if (!blocked) return Duration.zero;
    return _blockedUntil!.difference(now());
  }

  static Future<String?> loadPassword() async {
    if (_password != null) return _password;
    if (_revoked) return null;
    if (!_android) return null;
    final gen = generation;
    try {
      final value = await _channel.invokeMethod<String>('liveRelayGetPassword');
      if (gen != generation) return _password;
      if (value != null && value.isNotEmpty) _password = value;
    } catch (_) {}
    return _password;
  }

  static String? decodeConfig(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is! Map || decoded['v'] != 1 || decoded['s'] is! String) {
        return null;
      }
      final encoded = decoded['s'] as String;
      final url = utf8.decode(base64.decode(encoded));
      if (!url.startsWith('https://') ||
          !url.endsWith('.m3u8') ||
          url.contains(RegExp(r'[\s\\]'))) {
        return null;
      }
      final uri = Uri.tryParse(url);
      if (uri == null ||
          uri.scheme != 'https' ||
          uri.host.isEmpty ||
          uri.userInfo.isNotEmpty ||
          uri.hasQuery ||
          uri.hasFragment) {
        return null;
      }
      _encoded.add(encoded);
      unawaited(_sendNative('hideLiveHost', {'text': encoded}));
      remember(url);
      return url;
    } catch (_) {
      return null;
    }
  }

  static Future<void> _sendNative(String method, Map<String, Object> args) async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>(method, args);
    } catch (_) {}
  }

  static Future<http.Response> _post(http.Client client, String password) async {
    final request = http.Request('POST', Uri.parse(kLiveRelayEndpoint))
      ..followRedirects = false
      ..headers['Content-Type'] = 'application/json'
      ..body = jsonEncode({'p': password});
    return client
        .send(request)
        .then(http.Response.fromStream)
        .timeout(timeout);
  }

  static Future<LiveRelayUnlockResult> unlock(
    http.Client client,
    String password,
  ) async {
    if (blocked) return LiveRelayUnlockResult.wrong;
    if (_unlocking) return LiveRelayUnlockResult.failed;
    if (password.isEmpty) return _recordWrong();
    _unlocking = true;
    try {
      final res = await _post(client, password);
      if (res.statusCode == 403) return _recordWrong();
      if (res.statusCode != 200) return LiveRelayUnlockResult.failed;
      final url = decodeConfig(utf8.decode(res.bodyBytes));
      if (url == null) return LiveRelayUnlockResult.failed;
      if (!_android) return LiveRelayUnlockResult.failed;
      final saved = await _channel.invokeMethod<bool>(
        'liveRelaySavePassword',
        {'password': password},
      );
      if (saved != true) return LiveRelayUnlockResult.failed;
      generation++;
      _revoked = false;
      _password = password;
      _wrong = 0;
      _blockedUntil = null;
      return LiveRelayUnlockResult.unlocked;
    } catch (_) {
      return LiveRelayUnlockResult.failed;
    } finally {
      _unlocking = false;
    }
  }

  static LiveRelayUnlockResult _recordWrong() {
    _wrong++;
    if (_wrong >= 5) {
      _blockedUntil = now().add(const Duration(minutes: 1));
    }
    return LiveRelayUnlockResult.wrong;
  }

  static Future<bool> lock({bool force = false}) async {
    var ok = true;
    try {
      if (_android) {
        ok = await _channel.invokeMethod<bool>('liveRelayDeletePassword') == true;
      }
    } catch (_) {
      ok = false;
    }
    if (!ok && !force) return false;
    generation++;
    _password = null;
    _revoked = !ok;
    lockChanges.value++;
    return ok;
  }

  static Future<String?> fetchUrl(http.Client client) async {
    final gen = generation;
    try {
      final password = await loadPassword();
      if (password == null || password.isEmpty) return null;
      final res = await _post(client, password);
      if (gen != generation) return null;
      if (res.statusCode == 403) {
        // Password changed on the Worker. Network errors and 5xx keep it.
        await lock(force: true);
        return null;
      }
      if (res.statusCode != 200) return null;
      return decodeConfig(utf8.decode(res.bodyBytes));
    } catch (_) {
      return null;
    }
  }

  static void remember(String url) {
    final host = Uri.tryParse(url)?.host.toLowerCase() ?? '';
    if (host.isEmpty) return;
    if (_hosts.add(host)) {
      unawaited(_sendNative('hideLiveHost', {'host': host}));
    }
  }

  static bool matches(String url) {
    if (_hosts.isEmpty || url.isEmpty) return false;
    return _hosts.contains(Uri.tryParse(url)?.host.toLowerCase() ?? '');
  }

  static void markVideo(Object video) => _hiddenVideos[video] = true;

  static bool isHiddenVideo(Object? video) =>
      video != null && _hiddenVideos[video] == true;

  static String? captureUrl(Object? video, String? url) =>
      isHiddenVideo(video) && _password != null ? url : null;

  static String redact(String input) {
    if (input.isEmpty) return input;
    var out = input;
    for (final encoded in _encoded) {
      out = out.replaceAll(encoded, '[삭제]');
    }
    for (final host in _hosts) {
      final h = RegExp.escape(host);
      out = out.replaceAll(
        RegExp(
          r'(?:https?(?:://|%3A%2F%2F))[^\s"<>]*?' +
              h +
              r'[^\s"<>]*|' +
              h +
              r'(?:[:/?#][^\s"<>]*)?',
          caseSensitive: false,
        ),
        '[삭제]',
      );
    }
    final password = _password;
    if (password != null && password.isNotEmpty) {
      out = out.replaceAll(password, '[삭제]');
    }
    return out;
  }

  static String shareLink(String link) => matches(link) ? '' : redact(link);

  static String shareText(String title, String link) {
    final safe = shareLink(link);
    return safe.isEmpty && link.isNotEmpty ? title : '$title\n$safe';
  }

  @visibleForTesting
  static void resetForTest() {
    _hosts.clear();
    _encoded.clear();
    _password = null;
    _revoked = false;
    _wrong = 0;
    _blockedUntil = null;
    _unlocking = false;
    generation++;
    now = DateTime.now;
  }
}
