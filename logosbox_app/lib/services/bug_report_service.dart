import 'dart:collection';
import 'dart:convert';

import 'package:material_ui/material_ui.dart' show InheritedWidget, BuildContext;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'live_relay.dart';
import 'worker_config_214.dart';

/// 5.26.208: anonymous in-app bug report / shake-to-report.
/// No personal email address is collected, stored, or sent anywhere.
const String kBugReportIssuesUrl =
    'https://github.com/skypsj032-code/logoson-bug-reports/issues/new';
const String kShakeReportPrefKey = 'logosbox.shake_report_enabled';
const String kBugReportEndpointPrefKey = 'logosbox.bug_report_endpoint';

/// Removes API keys and email addresses from free text before it leaves the device.
String redactSensitive(String input) {
  var out = LiveRelay.redact(input);
  // Email addresses first (so key patterns inside them are covered too).
  out = out.replaceAll(
    RegExp(r'[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}'),
    '[이메일 삭제]',
  );
  out = out.replaceAll(RegExp(r'logoson_key:[^\s]+', caseSensitive: false), 'logoson_key:[삭제]');
  out = out.replaceAll(RegExp(r'AIza[0-9A-Za-z_\-]{10,}'), '[API 키 삭제]');
  out = out.replaceAll(RegExp(r'gsk_[0-9A-Za-z_\-]{10,}'), '[API 키 삭제]');
  out = out.replaceAll(RegExp(r'\bsk-[0-9A-Za-z_\-]{10,}'), '[API 키 삭제]');
  out = out.replaceAll(
    RegExp(r'\b(key|api[_\-]?key|token)=([^&\s"]+)', caseSensitive: false),
    r'$1=[삭제]',
  );
  return out;
}

/// Recent sanitized errors (ring buffer, newest last).
class ErrorRingBuffer {
  ErrorRingBuffer._();
  static final ErrorRingBuffer instance = ErrorRingBuffer._();
  static const int capacity = 20;
  final ListQueue<String> _items = ListQueue<String>();

  void add(String message) {
    final clean = redactSensitive(message).trim();
    if (clean.isEmpty) return;
    final stamp = DateTime.now().toIso8601String().substring(0, 19);
    _items.addLast('$stamp ${clean.length > 400 ? clean.substring(0, 400) : clean}');
    while (_items.length > capacity) {
      _items.removeFirst();
    }
  }

  List<String> snapshot() => List.unmodifiable(_items);

  @visibleForTesting
  void clear() => _items.clear();
}

/// Current screen label for diagnostics, updated by the route observer.
class CurrentScreenTracker {
  CurrentScreenTracker._();
  static String current = '홈';
  static int activeTab = 0;
  static const List<String> tabNames = ['홈', '라이브', '보관함', '더보기'];

  static void setTab(int index) {
    if (index < 0 || index >= tabNames.length) return;
    if (activeTab != index) LiveRelay.tabChanges.value++;
    activeTab = index;
    current = tabNames[index];
  }

  static void set(String? name) {
    final n = (name ?? '').trim();
    if (n.isNotEmpty) current = n;
  }
}

class BugReportService {
  BugReportService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  static const _channel = MethodChannel('com.church.logosbox/native_engine');
  static const events = MethodChannel('logoson/features208');

  Future<Map<String, dynamic>> deviceInfo() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return {'platform': kIsWeb ? 'web' : defaultTargetPlatform.name};
    }
    try {
      return await _channel.invokeMapMethod<String, dynamic>('getAppBuildInfo') ?? {};
    } catch (_) {
      return {};
    }
  }

  Future<Map<String, dynamic>> buildReport({
    String description = '',
    String? screen,
  }) async {
    final info = await deviceInfo();
    final report = <String, dynamic>{
      'app': 'LogosON',
      'versionName': info['versionName'] ?? '',
      'versionCode': info['versionCode'] ?? 0,
      'distribution': info['distribution'] ?? '',
      'platform': info['platform'] ?? 'android',
      'androidSdk': info['sdkInt'] ?? 0,
      'androidRelease': info['androidRelease'] ?? '',
      'device': '${info['manufacturer'] ?? ''} ${info['model'] ?? ''}'.trim(),
      'screen': screen ?? CurrentScreenTracker.current,
      'description': description.trim(),
      'recentErrors': ErrorRingBuffer.instance.snapshot(),
      'createdAt': DateTime.now().toIso8601String(),
    };
    // Redact nested strings before serializing so JSON escapes cannot hide them.
    Object? clean(Object? value) {
      if (value is String) return LiveRelay.redact(value);
      if (value is List) return value.map(clean).toList();
      if (value is Map) {
        return value.map((key, item) => MapEntry(key, clean(item)));
      }
      return value;
    }

    // Redact the serialized form so every nested string is covered.
    return jsonDecode(redactSensitive(jsonEncode(clean(report)))) as Map<String, dynamic>;
  }

  String pretty(Map<String, dynamic> report) =>
      const JsonEncoder.withIndent('  ').convert(report);

  Future<String> endpoint() async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getString(kBugReportEndpointPrefKey) ?? '').trim();
  }

  /// POSTs to the configured Cloudflare Worker. Returns false when not configured or failed.
  Future<bool> submit(Map<String, dynamic> report) async {
    var url = await endpoint();
    if (url.isEmpty) {
      // 5.26.214: optional Worker (WORKER_BASE_URL). Empty -> unchanged behavior.
      url = workerEndpoint('/api/bug-report')?.toString() ?? '';
    }
    if (url.isEmpty || !url.startsWith('https://')) return false;
    try {
      final res = await _client
          .post(
            Uri.parse(url),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode(report),
          )
          .timeout(const Duration(seconds: 15));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }

  /// GitHub new-issue URL prefilled with the sanitized report (no email involved).
  Uri issueUrl(Map<String, dynamic> report) {
    final body = '${report['description'] ?? ''}\n\n```json\n${pretty(report)}\n```';
    return Uri.parse(kBugReportIssuesUrl).replace(queryParameters: {
      'title': '[제보] LogosON ${report['versionName'] ?? ''}',
      'body': body.length > 6000 ? body.substring(0, 6000) : body,
    });
  }

  static Future<bool> shakeEnabled() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(kShakeReportPrefKey) ?? false;
  }

  static Future<void> setShakeEnabled(bool enabled) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kShakeReportPrefKey, enabled);
    await applyShakeSetting(enabled);
  }

  static Future<void> applyShakeSetting(bool enabled) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      await _channel.invokeMethod<bool>('setShakeReportEnabled', {'enabled': enabled});
    } catch (_) {}
  }
}

/// 5.26.208: marks which bottom tab a subtree belongs to, so hidden (kept-alive)
/// tabs do not overwrite the current screen name.
class ScreenTabScope extends InheritedWidget {
  const ScreenTabScope({super.key, required this.index, required super.child});
  final int index;

  static int? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ScreenTabScope>()?.index;

  @override
  bool updateShouldNotify(ScreenTabScope oldWidget) => oldWidget.index != index;
}
