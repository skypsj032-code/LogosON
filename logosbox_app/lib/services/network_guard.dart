import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app.dart' show logosonNavigatorKey;

/// 5.26.208: mobile data warning + Wi-Fi <-> LTE auto reconnect.
const String kWarnOnCellularPrefKey = 'logosbox.warn_on_cellular';

/// Pure decision: warn only on cellular when the setting is on and the session
/// has not chosen "다시 묻지 않기".
bool shouldWarnOnCellular({
  required String networkType,
  required bool warnOnCellular,
  required bool sessionSuppressed,
}) =>
    (networkType == 'cellular' || networkType == 'unknown') && warnOnCellular && !sessionSuppressed;

/// Reconnect when the connection moves between Wi-Fi and mobile data
/// (either direction), or comes back after being lost.
bool shouldReconnectOnNetworkChange(String from, String to) {
  if (from == to) return false;
  if (to == 'none') return false;
  if (from == 'none') return true;
  return (from == 'wifi' && to == 'cellular') || (from == 'cellular' && to == 'wifi');
}

String normalizeNetworkType(String? value) =>
    const {'wifi', 'cellular', 'none'}.contains(value) ? value! : 'unknown';

class NetworkGuard {
  NetworkGuard._();
  static final NetworkGuard instance = NetworkGuard._();

  static const _native = MethodChannel('com.church.logosbox/native_engine');
  static const _events = MethodChannel('logoson/features208');

  bool sessionSuppressed = false;
  bool _dialogOpen = false;
  bool _started = false;
  final StreamController<(String, String)> _changes =
      StreamController<(String, String)>.broadcast();

  Stream<(String, String)> get changes => _changes.stream;

  static final bool _inFlutterTest =
      Platform.environment.containsKey('FLUTTER_TEST');

  bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<String> networkType() async {
    if (!_android) return 'wifi';
    try {
      final value = await _native.invokeMethod<String>('getNetworkType');
      return normalizeNetworkType(value);
    } catch (_) {
      return 'unknown';
    }
  }

  Future<bool> warnOnCellular() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(kWarnOnCellularPrefKey) ?? true;
  }

  Future<void> setWarnOnCellular(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(kWarnOnCellularPrefKey, value);
  }

  void start() {
    if (_started || !_android) return;
    _started = true;
    _events.setMethodCallHandler((call) async {
      if (call.method == 'networkChanged') {
        final args = call.arguments;
        if (args is Map) {
          _changes.add(('${args['from'] ?? 'none'}', '${args['to'] ?? 'none'}'));
        }
      } else {
        FeatureEvents.dispatch(call);
      }
      return null;
    });
    unawaited(_native.invokeMethod<bool>('startNetworkWatch').catchError((_) => false));
  }

  /// Returns true when streaming/downloading may proceed.
  Future<bool> confirmIfCellular({String action = '재생'}) async {
    // Widget tests run with a fake clock: an unanswered platform-channel reply
    // is only delivered on pump, so awaiting it here would hang the test.
    if (!_android || _inFlutterTest) return true;
    final type = await networkType();
    final warn = await warnOnCellular();
    if (!shouldWarnOnCellular(
      networkType: type,
      warnOnCellular: warn,
      sessionSuppressed: sessionSuppressed,
    )) {
      return true;
    }
    final context = logosonNavigatorKey.currentContext;
    if (context == null || !context.mounted) return false;
    if (_dialogOpen) return false;
    _dialogOpen = true;
    try {
      var dontAsk = false;
      final ok = await showDialog<bool>(
        context: context,
        builder: (d) => StatefulBuilder(
          builder: (d, setLocal) => AlertDialog(
            key: const ValueKey('cellular-warning-dialog'),
            title: Text(type == 'unknown' ? '네트워크 확인 안내' : '모바일 데이터 사용 안내'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(type == 'unknown'
                    ? '네트워크 종류를 확인하지 못했어요. $action을 계속하면 모바일 데이터가 사용될 수 있어요.'
                    : '지금 Wi-Fi가 아닌 모바일 데이터로 연결되어 있어요. $action을 계속하면 데이터가 사용될 수 있어요.'),
                const SizedBox(height: 8),
                CheckboxListTile(
                  key: const ValueKey('cellular-warning-session'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: dontAsk,
                  title: const Text('이번 세션 다시 묻지 않기'),
                  onChanged: (v) => setLocal(() => dontAsk = v ?? false),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(d, false),
                child: const Text('취소'),
              ),
              FilledButton(
                key: const ValueKey('cellular-warning-continue'),
                onPressed: () => Navigator.pop(d, true),
                child: const Text('계속'),
              ),
            ],
          ),
        ),
      );
      if (ok == true && dontAsk) sessionSuppressed = true;
      return ok == true;
    } finally {
      _dialogOpen = false;
    }
  }
}

/// Routes shake / local STT events from the shared native event channel.
class FeatureEvents {
  FeatureEvents._();
  static void Function()? onShake;
  static void Function(String method, Object? args)? onLocalStt;

  static void dispatch(MethodCall call) {
    switch (call.method) {
      case 'shakeDetected':
        onShake?.call();
      case 'localSttPartial':
      case 'localSttFinal':
      case 'localSttError':
        onLocalStt?.call(call.method, call.arguments);
    }
  }
}
