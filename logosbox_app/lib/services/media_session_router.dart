import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

typedef MediaSessionCommandHandler = Future<void> Function(
  String command,
  Map<Object?, Object?> args,
);

/// Routes `logoson/media-session` commands to the matching owner (`main` or
/// `saved`) so opening/closing a saved-file player never overwrites or removes
/// the main player's lockscreen/Bluetooth/becomingNoisy handler.
class MediaSessionRouter {
  MediaSessionRouter._();

  static const MethodChannel channel = MethodChannel('logoson/media-session');
  static final Map<String, MediaSessionCommandHandler> _handlers =
      <String, MediaSessionCommandHandler>{};
  static bool _bound = false;

  static void register(String owner, MediaSessionCommandHandler handler) {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _handlers[owner] = handler;
    if (!_bound) {
      _bound = true;
      channel.setMethodCallHandler(_dispatch);
    }
  }

  static void unregister(String owner, MediaSessionCommandHandler handler) {
    if (identical(_handlers[owner], handler)) {
      _handlers.remove(owner);
    }
    if (_handlers.isEmpty && _bound) {
      _bound = false;
      channel.setMethodCallHandler(null);
    }
  }

  static Future<Object?> _dispatch(MethodCall call) async {
    if (call.method != 'command') return null;
    final args = call.arguments;
    if (args is! Map) return null;
    final owner = args['owner']?.toString();
    final cmd = args['command']?.toString();
    if (owner == null || cmd == null) return null;
    final handler = _handlers[owner];
    if (handler == null) return null;
    await handler(cmd, Map<Object?, Object?>.from(args));
    return null;
  }
}
