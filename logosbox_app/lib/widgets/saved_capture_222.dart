import 'dart:async';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../screens/library_screen.dart';
import '../screens/local_saved_media.dart';
import '../screens/stt_transcript_screen.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import 'logos_motion.dart';

/// 5.26.222: MediaStore can return the same item as external or external_primary.
bool sameSavedMediaUri(String a, String b) {
  if (a.isEmpty || b.isEmpty) return false;
  if (a == b) return true;
  String norm(String v) => v.replaceFirst(RegExp(r'^content://media/external(?:_primary)?/'), 'content://media/external/');
  return norm(a) == norm(b);
}

/// Switches the app shell to 보관함. Registered by MainShell.
void Function()? openSavedLibraryTab222;

const _channel = MethodChannel('com.church.logosbox/native_engine');

enum SavedCaptureAction { play, library, transcribe }

Future<void> openSavedCapture(
  BuildContext context, {
  required LiveAudioSource source,
  required String kind,
  required SavedCaptureAction action,
  String savedUri = '',
}) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  void tell(String text) {
    messenger
      ?..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(text)));
  }
  try {
    var wanted = savedUri;
    if (wanted.isEmpty) {
      final rows = await _channel.invokeMapMethod<String, dynamic>(
        'liveCaptureStatuses', {'source': source.name},
      );
      final status = rows?[kind];
      if (status is Map) wanted = status['savedUri']?.toString() ?? '';
    }
    final list = await _channel.invokeListMethod<Map<Object?, Object?>>('listRecordings');
    if (!context.mounted) return;
    Map<Object?, Object?>? match;
    for (final row in list ?? const <Map<Object?, Object?>>[]) {
      if (row['kind'] == kind && sameSavedMediaUri(row['uri']?.toString() ?? '', wanted)) {
        match = row;
        break;
      }
    }
    if (match == null) {
      tell('저장된 파일을 찾지 못했어요. 보관함에서 확인해 주세요.');
      return;
    }
    final found = match;
    final rawUri = found['uri'].toString();
    final name = found['name']?.toString() ?? '저장 파일';
    switch (action) {
      case SavedCaptureAction.play:
        final uri = Uri.tryParse(rawUri);
        if (uri == null) return;
        final state = AppStateScope.maybeOf(context);
        if (state != null) await state.playback.stop();
        if (!context.mounted) return;
        messenger?.clearSnackBars();
        unawaited(Navigator.of(context, rootNavigator: true).push<void>(
          LogosSheetRoute<void>(
            builder: (_) => LocalSavedMedia(uri: uri, title: name, video: kind == 'video'),
          ),
        ));
      case SavedCaptureAction.library:
        LibraryShortcut218.showSaved(rawUri);
        final openTab = openSavedLibraryTab222;
        if (openTab != null) {
          openTab();
        } else {
          unawaited(Navigator.of(context).push<void>(
            MaterialPageRoute<void>(builder: (_) => const Scaffold(body: SafeArea(child: LibraryScreen()))),
          ));
        }
      case SavedCaptureAction.transcribe:
        messenger?.clearSnackBars();
        unawaited(Navigator.of(context, rootNavigator: true).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => SttTranscriptScreen(
              recordingUri: rawUri,
              recordingTitle: name,
              recordedAtSeconds: (found['dateSeconds'] as num?)?.toInt() ?? 0,
              autoStart: true,
            ),
          ),
        ));
    }
  } on PlatformException {
    if (context.mounted) tell('저장된 파일을 열지 못했어요.');
  } on MissingPluginException {
    if (context.mounted) tell('저장된 파일을 열지 못했어요.');
  }
}

class SavedCaptureCard222 extends StatelessWidget {
  const SavedCaptureCard222({
    super.key,
    required this.source,
    required this.kind,
    required this.savedUri,
    this.showKind = false,
  });

  final LiveAudioSource source;
  final String kind;
  final String savedUri;
  final bool showKind;

  @override
  Widget build(BuildContext context) {
    final video = kind == 'video';
    final c = context.logos;
    Widget action(SavedCaptureAction a, IconData icon, String label) => TextButton.icon(
      key: ValueKey('saved-capture-$kind-${a.name}'),
      style: TextButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const EdgeInsets.symmetric(horizontal: 6),
      ),
      onPressed: () => unawaited(openSavedCapture(
        context, source: source, kind: kind, action: a, savedUri: savedUri,
      )),
      icon: Icon(icon, size: 18),
      label: Text(label, maxLines: 1),
    );
    return Container(
      key: ValueKey('saved-capture-$kind'),
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.fromLTRB(10, 6, 6, 2),
      decoration: BoxDecoration(
        color: c.accent.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              showKind ? '✓ 저장 완료 · ${video ? '녹화' : '녹음'}' : '✓ 저장 완료',
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.ink),
            ),
          ),
          Wrap(
            spacing: 2,
            children: [
              action(SavedCaptureAction.play, video ? Icons.play_arrow_rounded : Icons.headphones_rounded,
                  video ? '바로 보기' : '바로 듣기'),
              action(SavedCaptureAction.library, Icons.video_library_outlined, '보관함'),
              action(SavedCaptureAction.transcribe, Icons.article_outlined, '글로 바꾸기'),
            ],
          ),
        ],
      ),
    );
  }
}
