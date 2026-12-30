import '../widgets/tab_swipe_navigation.dart';
import 'local_short_stt_sheet.dart';
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../services/sermon_ai.dart';
import '../services/stt_models.dart';
import '../services/stt_service.dart';
import '../services/stt_progress_notice.dart';
import '../services/stt_transcript_store.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'sermon_review_screen.dart';
import 'stt_settings_screen.dart';

/// 5.26.189: Runs AI STT for a saved recording and displays/shares the transcript.
class SttTranscriptScreen extends StatefulWidget {
  const SttTranscriptScreen({
    super.key,
    required this.recordingUri,
    required this.recordingTitle,
    required this.recordedAtSeconds,
    this.store,
    this.sttService,
    this.autoStart = false,
  });

  final String recordingUri;
  final String recordingTitle;
  final int recordedAtSeconds;
  final SttTranscriptStore? store;
  final SttService? sttService;
  final bool autoStart;

  @override
  State<SttTranscriptScreen> createState() => _SttTranscriptScreenState();
}

class _SttTranscriptScreenState extends State<SttTranscriptScreen> {
  SttTranscriptStore? _store;
  SttService? _ownedService;
  SttSettings _settings = const SttSettings();
  SttTranscript? _transcript;
  SttProgress? _progress;
  SttCancelToken? _cancelToken;
  String? _error;
  bool _initialized = false;
  bool _loading = true;
  bool _transcribing = false;
  bool _hasApiKey = false;
  bool _edited = false;

  final TextEditingController _textController = TextEditingController();

  SttService _service() {
    if (widget.sttService != null) return widget.sttService!;
    return _ownedService ??= SttService(
      native: NativeBridgeSttAdapter(AppStateScope.of(context).nativeBridge),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _init();
    }
  }

  // 5.26.202: mirror progress to the Android notification shade.
  static const _notice = SttProgressNotice();
  Timer? _noticeTicker;
  DateTime? _noticeStarted;
  SttProgress? _noticeLast;
  bool _noticeActive = false;

  void _noticeUpdate(SttProgress p) {
    if (!_noticeActive) return;
    _noticeLast = p;
    final started = _noticeStarted ?? DateTime.now();
    unawaited(_notice.show(p, elapsed: DateTime.now().difference(started)));
  }

  void _noticeStart() {
    _noticeActive = true;
    _noticeStarted = DateTime.now();
    _noticeTicker?.cancel();
    // Keep the indeterminate notification moving with elapsed time.
    _noticeTicker = Timer.periodic(const Duration(seconds: 5), (_) {
      final last = _noticeLast;
      if (_noticeActive && last != null) _noticeUpdate(last);
    });
  }

  void _noticeFinish({bool? success, String message = ''}) {
    if (!_noticeActive) return;
    _noticeActive = false;
    _noticeTicker?.cancel();
    _noticeTicker = null;
    _noticeLast = null;
    if (success == null) {
      unawaited(_notice.cancel());
    } else {
      unawaited(_notice.complete(success: success, message: message));
    }
  }

  @override
  void dispose() {
    _noticeFinish();
    _cancelToken?.cancel();
    _ownedService?.dispose();
    _textController.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    final bridge = AppStateScope.of(context).nativeBridge;
    final store = widget.store ?? await SttTranscriptStore.open();
    final settings = store.loadSettings();
    final cached = store.getTranscript(widget.recordingUri);
    final statuses = await bridge.sttStatus([settings.providerId.wireId]);
    if (!mounted) return;
    final hasKey = statuses[settings.providerId.wireId]?.hasKey ?? false;
    setState(() {
      _store = store;
      _settings = settings;
      _transcript = cached;
      _hasApiKey = hasKey;
      _loading = false;
      if (cached != null) {
        _textController.text = cached.text;
        _edited = false;
      }
    });
    if (widget.autoStart && cached == null && hasKey) {
      unawaited(_startTranscription());
    }
  }

  Future<void> _openSettings() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => SttSettingsScreen(store: _store)),
    );
    if (!mounted) return;
    final bridge = AppStateScope.of(context).nativeBridge;
    final store = _store ?? await SttTranscriptStore.open();
    final settings = store.loadSettings();
    final statuses = await bridge.sttStatus([settings.providerId.wireId]);
    if (!mounted) return;
    setState(() {
      _settings = settings;
      _hasApiKey = statuses[settings.providerId.wireId]?.hasKey ?? false;
      _error = null;
    });
  }

  Future<void> _startTranscription() async {
    if (_transcribing) return;
    final token = SttCancelToken();
    setState(() {
      _transcribing = true;
      _error = null;
      _cancelToken = token;
      _noticeStart();
      _progress = SttProgress(
        stage: SttStage.preparing,
        currentChunk: 0,
        totalChunks: 1,
        message: widget.recordingUri.startsWith('http')
            ? '온라인 설교 음성을 받아 준비하는 중…'
            : '오디오 파일을 준비하는 중…',
      );
    });
    try {
      // 5.26.207: persist per-chunk progress so long transcriptions resume.
      final chunkProgressStore = await SttChunkProgressStore.open();
      final result = await _service().transcribeRecording(
        chunkProgressStore: chunkProgressStore,
        recordingUri: widget.recordingUri,
        recordingTitle: widget.recordingTitle,
        recordedAtSeconds: widget.recordedAtSeconds,
        settings: _settings,
        cacheStore: _store,
        cancelToken: token,
        onProgress: (p) {
          _noticeUpdate(p);
          if (mounted) setState(() => _progress = p);
        },
      );
      _noticeFinish(success: true, message: widget.recordingTitle);
      if (!mounted) return;
      setState(() {
        _transcript = result;
        _textController.text = result.text;
        _edited = false;
        _transcribing = false;
        _cancelToken = null;
      });
    } on SttCancelledException {
      _noticeFinish();
      if (!mounted) return;
      setState(() {
        _transcribing = false;
        _cancelToken = null;
        _progress = null;
      });
      _snack('음성 변환을 취소했어요.');
    } on SttException catch (e) {
      _noticeFinish(success: false, message: e.message);
      if (!mounted) return;
      setState(() {
        _transcribing = false;
        _cancelToken = null;
        _error = e.message;
      });
    } on FormatException catch (e) {
      _noticeFinish(success: false, message: e.message);
      if (!mounted) return;
      setState(() {
        _transcribing = false;
        _cancelToken = null;
        _error = e.message;
      });
    } catch (_) {
      _noticeFinish(
        success: false,
        message: '음성 변환 중 오류가 발생했어요. 네트워크와 API 설정을 확인해 주세요.',
      );
      if (!mounted) return;
      setState(() {
        _transcribing = false;
        _cancelToken = null;
        _error = '음성 변환 중 오류가 발생했어요. 네트워크와 API 설정을 확인해 주세요.';
      });
    }
  }

  void _cancelTranscription() {
    _cancelToken?.cancel();
  }

  Future<bool> _persistEditsSilently() async {
    final current = _currentTranscript();
    if (current == null || !_edited) return true;
    await _store?.saveTranscript(current);
    if (!mounted) return false;
    setState(() {
      _transcript = current;
      _edited = false;
    });
    return true;
  }

  Future<void> _confirmAndPop() async {
    if (_transcribing) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('음성 변환이 진행 중이에요'),
          content: const Text('이 화면을 벗어나면 진행 중인 변환이 취소돼요. 나갈까요?'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, false),
              child: const Text('계속 변환'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, true),
              child: const Text('나가기'),
            ),
          ],
        ),
      );
      if (leave != true || !mounted) return;
      _cancelToken?.cancel();
      Navigator.of(context).pop();
      return;
    }

    if (_edited) {
      final action = await showDialog<String>(
        context: context,
        builder: (dialog) => AlertDialog(
          title: const Text('저장하지 않은 수정 내용이 있어요'),
          content: const Text('저장하지 않고 나가면 수정한 받아쓰기 내용이 사라져요.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'stay'),
              child: const Text('계속 편집'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'discard'),
              child: const Text('버리고 나가기'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialog, 'save'),
              child: const Text('저장하고 나가기'),
            ),
          ],
        ),
      );
      if (!mounted || action == null || action == 'stay') return;
      if (action == 'save') {
        await _persistEditsSilently();
        if (!mounted) return;
      }
      Navigator.of(context).pop();
      return;
    }

    Navigator.of(context).pop();
  }

  Future<void> _confirmRetranscribe() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: const Text('다시 변환할까요?'),
        content: const Text('현재 받아쓰기와 수정한 내용이 새 변환 결과로 바뀌어요.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialog, false),
            child: const Text('취소'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialog, true),
            child: const Text('다시 변환'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) {
      await _startTranscription();
    }
  }

  SttTranscript? _currentTranscript() {
    final base = _transcript;
    if (base == null) return null;
    final editedText = _textController.text;
    return editedText == base.text ? base : base.copyWith(text: editedText);
  }

  Future<void> _saveEdits() async {
    final current = _currentTranscript();
    if (current == null) return;
    await _store?.saveTranscript(current);
    if (!mounted) return;
    setState(() {
      _transcript = current;
      _edited = false;
    });
    _snack('수정한 받아쓰기를 저장했어요.');
  }

  Future<void> _copyText() async {
    final current = _currentTranscript();
    if (current == null) return;
    await Clipboard.setData(ClipboardData(text: current.text));
    if (mounted) _snack('텍스트를 복사했어요.');
  }

  Future<void> _exportFile({required bool markdown}) async {
    await _persistEditsSilently();
    if (!mounted) return;
    final current = _currentTranscript();
    if (current == null) return;
    final bridge = AppStateScope.of(context).nativeBridge;
    final status = await bridge.saveTextFile(
      name: current.safeExportFileName(markdown ? 'md' : 'txt'),
      mimeType: markdown ? 'text/markdown' : 'text/plain',
      content: markdown ? current.toMarkdown() : current.toPlainText(),
    );
    if (!mounted) return;
    if (status == 'saved') {
      _snack(markdown ? '.md 파일로 저장했어요.' : '.txt 파일로 저장했어요.');
    } else if (status != 'cancelled') {
      _snack('파일 저장 시트를 열지 못했어요.');
    }
  }

  Future<void> _shareToNoteApp() async {
    await _persistEditsSilently();
    if (!mounted) return;
    final current = _currentTranscript();
    if (current == null) return;
    final bridge = AppStateScope.of(context).nativeBridge;
    final ok = await bridge.shareText(
      subject: current.recordingTitle,
      text: current.toPlainText(),
    );
    if (!ok && mounted) _snack('공유 시트를 열지 못했어요.');
  }

  Future<void> _shareAsFile({required bool markdown}) async {
    await _persistEditsSilently();
    if (!mounted) return;
    final current = _currentTranscript();
    if (current == null) return;
    final bridge = AppStateScope.of(context).nativeBridge;
    final ok = await bridge.shareTextFile(
      fileName: current.safeExportFileName(markdown ? 'md' : 'txt'),
      mimeType: markdown ? 'text/markdown' : 'text/plain',
      content: markdown ? current.toMarkdown() : current.toPlainText(),
      subject: current.recordingTitle,
    );
    if (!ok && mounted) _snack('파일 공유 시트를 열지 못했어요.');
  }

  Future<void> _openReviewNote() async {
    await _persistEditsSilently();
    if (!mounted) return;
    final current = _currentTranscript();
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => SermonReviewScreen(
          recordingUri: widget.recordingUri,
          recordingTitle: widget.recordingTitle,
          transcriptText: current?.text,
          durationSeconds:
              current != null && current.durationMs > 0 ? current.durationMs ~/ 1000 : null,
          dateText: current?.formattedDate() ?? '',
        ),
      ),
    );
  }

  void _snack(String msg) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final current = _currentTranscript();

    return SwipeBackRegion(
      child: PopScope(
      canPop: !_transcribing && !_edited,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          unawaited(_confirmAndPop());
        }
      },
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: '음성 받아쓰기 · 설교 요약',
            onBack: () => Navigator.of(context).maybePop(),
            trailing: IconButton(
              tooltip: '받아쓰기 설정',
              icon: const Icon(Icons.tune_rounded),
              onPressed: _transcribing ? null : _openSettings,
            ),
          ),
          Expanded(
            child: _loading
          ? const SanctuaryTextSkeleton()
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        // Recording metadata card
                        SanctuaryCard(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.recordingTitle,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                  color: c.ink,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                [
                                  if (current != null) '녹음일: ${current.formattedDate()}',
                                  '현재 AI: ${_settings.preset.shortName} (${_settings.effectiveModel})',
                                  if (current != null) '${current.charCount}자',
                                ].join(' · '),
                                style: TextStyle(fontSize: 12.5, color: c.secondary),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        // 5.26.208: free on-device short dictation (no API key).
                        OutlinedButton.icon(
                          key: const ValueKey('stt-local-short-entry'),
                          onPressed: _transcribing ? null : () => showLocalShortSttSheet(context),
                          icon: const Icon(Icons.mic_none_rounded),
                          label: const Text('짧은 기도·메모 받아쓰기 (무료·기기 내장)'),
                        ),
                        const SizedBox(height: 14),

                        if (_transcribing) ...[
                          SanctuaryCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  _progress?.message ?? '음성을 변환하는 중…',
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    color: c.ink,
                                  ),
                                ),
                                const SizedBox(height: 10),
                                LinearProgressIndicator(value: _progress?.fraction),
                                const SizedBox(height: 8),
                                Text(
                                  '이 화면을 벗어나면 변환이 취소돼요.',
                                  style: TextStyle(fontSize: 12.5, color: c.secondary),
                                ),
                                const SizedBox(height: 10),
                                Align(
                                  alignment: Alignment.centerRight,
                                  child: OutlinedButton(
                                    key: const ValueKey('stt-cancel-btn'),
                                    onPressed: _cancelTranscription,
                                    child: const Text('변환 취소'),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ] else if (current == null) ...[
                          SanctuaryCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  _hasApiKey
                                      ? '${_settings.preset.shortName}로 이 녹음 파일을 텍스트로 변환할 준비가 되었어요.'
                                      : '${_settings.preset.shortName} API 키가 아직 등록되지 않았어요.',
                                  style: TextStyle(fontSize: 14, color: c.ink),
                                ),
                                if (_error != null) ...[
                                  const SizedBox(height: 10),
                                  Text(
                                    _error!,
                                    style: TextStyle(fontSize: 13, color: c.liveDot),
                                  ),
                                ],
                                const SizedBox(height: 14),
                                if (_hasApiKey)
                                  FilledButton.icon(
                                    key: const ValueKey('stt-start-btn'),
                                    onPressed: _startTranscription,
                                    icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                                    label: const Text('AI 텍스트 변환 시작'),
                                  )
                                else
                                  FilledButton.icon(
                                    key: const ValueKey('stt-open-settings-btn'),
                                    onPressed: _openSettings,
                                    icon: const Icon(Icons.key_rounded, size: 18),
                                    label: const Text('받아쓰기 설정에서 키 연결하기'),
                                  ),
                              ],
                            ),
                          ),
                        ] else ...[
                          // 5.26.215 (P1-8): Primary 설교 복습 노트 + Secondary 공유 + ⋯ export menu
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              FilledButton.icon(
                                key: const ValueKey('stt-review-note-btn'),
                                onPressed: _openReviewNote,
                                icon: const Icon(Icons.menu_book_rounded, size: 18),
                                label: const Text('설교 복습 노트'),
                              ),
                              OutlinedButton.icon(
                                key: const ValueKey('stt-share-note-btn'),
                                onPressed: _shareToNoteApp,
                                icon: const Icon(Icons.share_rounded, size: 18),
                                label: const Text('공유'),
                              ),
                              PopupMenuButton<String>(
                                key: const ValueKey('stt-more-export-menu'),
                                tooltip: '복사 및 파일 저장',
                                icon: const Icon(Icons.more_horiz_rounded),
                                onSelected: (v) {
                                  switch (v) {
                                    case 'copy':
                                      _copyText();
                                    case 'md':
                                      _exportFile(markdown: true);
                                    case 'txt':
                                      _exportFile(markdown: false);
                                    case 'share_md':
                                      _shareAsFile(markdown: true);
                                  }
                                },
                                itemBuilder: (_) => const [
                                  PopupMenuItem(
                                    key: ValueKey('stt-copy-btn'),
                                    value: 'copy',
                                    child: Text('복사'),
                                  ),
                                  PopupMenuItem(
                                    key: ValueKey('stt-export-md-btn'),
                                    value: 'md',
                                    child: Text('.md 저장'),
                                  ),
                                  PopupMenuItem(
                                    key: ValueKey('stt-export-txt-btn'),
                                    value: 'txt',
                                    child: Text('.txt 저장'),
                                  ),
                                  PopupMenuItem(
                                    key: ValueKey('stt-share-file-btn'),
                                    value: 'share_md',
                                    child: Text('.md 파일 공유'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),

                          if (_error != null) ...[
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Text(
                                _error!,
                                style: TextStyle(fontSize: 13, color: c.liveDot),
                              ),
                            ),
                          ],

                          // Editable & selectable transcript viewer
                          SanctuaryCard(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        '변환된 텍스트 (${current.providerLabel} · ${current.model})',
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w700,
                                          color: c.secondary,
                                        ),
                                      ),
                                    ),
                                    if (_edited)
                                      TextButton(
                                        key: const ValueKey('stt-save-edit-btn'),
                                        onPressed: _saveEdits,
                                        child: const Text('수정 저장'),
                                      ),
                                    TextButton(
                                      key: const ValueKey('stt-retranscribe-btn'),
                                      onPressed: _hasApiKey ? _confirmRetranscribe : _openSettings,
                                      child: const Text('다시 변환'),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                TextField(
                                  key: const ValueKey('stt-transcript-editor'),
                                  controller: _textController,
                                  maxLines: null,
                                  minLines: 10,
                                  style: TextStyle(
                                    fontSize: 15,
                                    height: 1.6,
                                    color: c.ink,
                                  ),
                                  decoration: const InputDecoration(
                                    border: OutlineInputBorder(),
                                    hintText: '변환된 텍스트가 여기에 표시됩니다.',
                                  ),
                                  onChanged: (v) {
                                    final dirty = v != _transcript?.text;
                                    if (dirty != _edited) {
                                      setState(() => _edited = dirty);
                                    }
                                  },
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
      ),
    ),
    );
  }
}
