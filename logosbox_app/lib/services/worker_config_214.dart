/// 5.26.214: optional Cloudflare Worker base URL.
///
/// Empty by default, so the app keeps its existing local / GitHub Pages behavior
/// until a Worker is deployed and the build passes
/// `--dart-define=WORKER_BASE_URL=https://<worker>`.
const String kWorkerBaseUrl = String.fromEnvironment('WORKER_BASE_URL', defaultValue: '');

/// Returns the normalized https Worker base URL, or '' when not configured/invalid.
String normalizeWorkerBaseUrl(String raw) {
  final v = raw.trim().replaceAll(RegExp(r'/+$'), '');
  if (v.isEmpty) return '';
  final uri = Uri.tryParse(v);
  if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) return '';
  return v;
}

String workerBaseUrl() => normalizeWorkerBaseUrl(kWorkerBaseUrl);

/// Worker endpoint for [path] (e.g. '/api/notice'), or null when no Worker is configured.
Uri? workerEndpoint(String path, {String base = kWorkerBaseUrl}) {
  final b = normalizeWorkerBaseUrl(base);
  if (b.isEmpty) return null;
  return Uri.parse('$b$path');
}
