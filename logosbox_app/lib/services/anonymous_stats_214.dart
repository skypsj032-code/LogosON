import 'dart:convert';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import '../widgets/whats_new_dialog.dart' show kCurrentReleaseVersion;
import 'worker_config_214.dart';

/// 5.26.214: anonymous feature counters sent to the optional Worker.
///
/// Sends only the event name, app version and feature name. No IP handling,
/// email, or device id is added by the app. Does nothing when WORKER_BASE_URL
/// is empty (default) or when the user turned off anonymous usage stats.
class AnonymousStats214 {
  AnonymousStats214({http.Client? client, String baseUrl = kWorkerBaseUrl, this.skipInFlutterTest = true})
      : _client = client ?? http.Client(),
        // ignore: prefer_initializing_formals
        _baseUrl = baseUrl;

  final http.Client _client;
  final String _baseUrl;

  /// Widget tests never hit the network; unit tests pass false with a mock client.
  final bool skipInFlutterTest;

  static final RegExp _featureRe = RegExp(r'^[a-z][a-z0-9_]{0,39}$');

  bool get configured => normalizeWorkerBaseUrl(_baseUrl).isNotEmpty;

  Future<bool> send({
    required String event,
    String? feature,
    bool sharingEnabled = true,
    String version = kCurrentReleaseVersion,
  }) async {
    if (!sharingEnabled || !configured) return false;
    if (skipInFlutterTest && !kIsWeb && Platform.environment.containsKey('FLUTTER_TEST')) return false;
    if (event != 'app_open' && event != 'feature_use') return false;
    if (event == 'feature_use' && (feature == null || !_featureRe.hasMatch(feature))) return false;
    final uri = workerEndpoint('/api/stats/event', base: _baseUrl);
    if (uri == null) return false;
    try {
      final res = await _client
          .post(
            uri,
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({
              'event': event,
              'version': version,
              if (event == 'feature_use') 'feature': feature,
            }),
          )
          .timeout(const Duration(seconds: 6));
      return res.statusCode >= 200 && res.statusCode < 300;
    } catch (_) {
      return false;
    }
  }
}
