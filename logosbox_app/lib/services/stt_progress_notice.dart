import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'stt_models.dart';

/// 5.26.202: maps STT progress to the Android notification shade.
class SttNoticeProgress {
  const SttNoticeProgress({
    required this.stage,
    required this.percent,
    required this.indeterminate,
  });

  final String stage;
  final int percent;
  final bool indeterminate;
}

String sttStageLabel(SttStage stage) => switch (stage) {
      SttStage.preparing => '음성 받아쓰기 · 파일 준비 중…',
      SttStage.uploading => '음성 받아쓰기 · 파일 업로드 중…',
      SttStage.transcribing => '음성 받아쓰기 진행 중',
      SttStage.polling => '음성 받아쓰기 · 변환 결과 기다리는 중…',
      SttStage.stitching => '음성 받아쓰기 · 결과 정리 중…',
      SttStage.done => '음성 받아쓰기 완료',
    };

/// Percent is derived only from finished chunks, so it never reaches 100
/// before the transcript is actually done. A single chunk (or unknown count)
/// has no measurable progress and stays indeterminate.
SttNoticeProgress mapSttNoticeProgress(SttProgress p) {
  final label = sttStageLabel(p.stage);
  if (p.stage == SttStage.preparing || p.stage == SttStage.uploading) {
    return SttNoticeProgress(stage: label, percent: 0, indeterminate: true);
  }
  if (p.totalChunks <= 1) {
    return SttNoticeProgress(stage: label, percent: 0, indeterminate: true);
  }
  final done = p.currentChunk.clamp(0, p.totalChunks);
  final pct = ((done * 100) ~/ p.totalChunks).clamp(0, 99);
  return SttNoticeProgress(stage: label, percent: pct, indeterminate: false);
}

String sttElapsedLabel(Duration elapsed) {
  final m = elapsed.inMinutes;
  final s = elapsed.inSeconds % 60;
  return m > 0 ? '$m분 $s초 경과' : '$s초 경과';
}

class SttProgressNotice {
  const SttProgressNotice();

  static const _channel = MethodChannel('com.church.logosbox/native_engine');

  bool get _android => !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> _call(String method, [Map<String, Object?>? args]) async {
    if (!_android) return;
    try {
      await _channel.invokeMethod<void>(method, args);
    } on MissingPluginException {
      // Tests / unsupported platform.
    } on PlatformException {
      // Notification failures must never break transcription.
    }
  }

  Future<void> show(SttProgress progress, {Duration elapsed = Duration.zero}) {
    final mapped = mapSttNoticeProgress(progress);
    final stage = mapped.indeterminate && elapsed > Duration.zero
        ? '${mapped.stage} · ${sttElapsedLabel(elapsed)}'
        : mapped.stage;
    return _call('showSttProgress', {
      'title': '음성 받아쓰기 진행 중',
      'stage': stage,
      'progressPercent': mapped.percent,
      'indeterminate': mapped.indeterminate,
    });
  }

  Future<void> complete({required bool success, required String message}) =>
      _call('completeSttProgress', {'success': success, 'message': message});

  Future<void> cancel() => _call('cancelSttProgress');
}
