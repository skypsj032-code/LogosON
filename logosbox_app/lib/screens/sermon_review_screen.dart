import '../widgets/mini_player_dock.dart';
import '../widgets/tab_swipe_navigation.dart';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models.dart';
import '../services/app_state.dart';
import '../services/sermon_ai.dart';
import '../services/stt_transcript_store.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';
import 'local_saved_media.dart';
import 'playback_launcher.dart';
import 'stt_transcript_screen.dart';

/// 5.26.207: opens a saved recording (보관함) or online sermon VOD at [seconds].
Future<void> openSavedRecordingAt(
  BuildContext context, {
  required String uri,
  required String title,
  int seconds = 0,
}) async {
  final parsed = Uri.tryParse(uri);
  if (parsed == null || uri.isEmpty) return;
  final targetMs = seconds > 0 ? seconds * 1000 : 0;
  if (parsed.scheme == 'http' || parsed.scheme == 'https') {
    final state = AppStateScope.maybeOf(context);
    if (state != null) {
      final playback = state.playback;
      if (playback.currentVideo?.url == uri && !playback.isLive) {
        await playback.seekTo(Duration(milliseconds: targetMs));
        if (!context.mounted) return;
        await openCurrentPlayerScreen(context);
        return;
      }
      await openPlaybackScreen(
        context,
        VideoItem(title: title, date: '', url: uri),
        startAtMs: targetMs,
        ignoreResume: true,
      );
      return;
    }
  }
  final lower = '$uri $title'.toLowerCase();
  final video = lower.contains('.mp4') || lower.contains('.webm') || lower.contains('.mkv');
  await Navigator.of(context, rootNavigator: true).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => LocalSavedMedia(
        uri: parsed,
        title: title,
        video: video,
        initialPositionMs: targetMs,
      ),
    ),
  );
}

void showLogosSnack(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

Future<bool> openExternalUrl(String url) async {
  final uri = Uri.parse(url);
  try {
    if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return true;
  } catch (_) {}
  try {
    return await launchUrl(uri, mode: LaunchMode.platformDefault);
  } catch (_) {
    return false;
  }
}

/// 5.26.207: 4단 설교 복습 노트 + 자동 목차 + 1탭 공유 + 은혜 말씀 카드 + Zero-Key.
class SermonReviewScreen extends StatefulWidget {
  const SermonReviewScreen({
    super.key,
    required this.recordingUri,
    required this.recordingTitle,
    this.transcriptText,
    this.durationSeconds,
    this.dateText = '',
  });

  final String recordingUri;
  final String recordingTitle;
  final String? transcriptText;
  final int? durationSeconds;
  final String dateText;

  @override
  State<SermonReviewScreen> createState() => _SermonReviewScreenState();
}

class _SermonReviewScreenState extends State<SermonReviewScreen> {
  final GlobalKey _cardKey = GlobalKey();
  final TextEditingController _pasteCtrl = TextEditingController();
  SermonReviewStore? _store;
  SermonReviewNote? _note;
  String _transcript = '';
  int? _duration;
  bool _loading = true;
  bool _initialized = false;
  bool _sharingCard = false;
  String? _loadError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_initialized) {
      _initialized = true;
      _init();
    }
  }

  @override
  void dispose() {
    _pasteCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final store = await SermonReviewStore.open();
      final stt = await SttTranscriptStore.open();
      final cached = stt.getTranscript(widget.recordingUri);
      final transcript = widget.transcriptText ?? cached?.text ?? '';
      int? duration = widget.durationSeconds;
      if ((duration == null || duration <= 0) && cached != null && cached.durationMs > 0) {
        duration = cached.durationMs ~/ 1000;
      }
      var note = store.get(widget.recordingUri);
      if (note != null && duration != null && duration > 0) {
        note = note.copyWith(
          chapters: validateChapters(note.chapters, durationSeconds: duration),
        );
      }
      if (!mounted) return;
      setState(() {
        _store = store;
        _note = note;
        _transcript = transcript;
        _duration = duration;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = '설교 복습 노트를 불러오지 못했어요. 다시 시도해 주세요.';
      });
    }
  }

  List<SermonChapter> get _chapters {
    final saved = _note?.chapters ?? const <SermonChapter>[];
    if (saved.isNotEmpty) return saved;
    return generateLocalChapters(_transcript, durationSeconds: _duration);
  }

  Future<void> _applyPasted({String? text}) async {
    final raw = (text ?? _pasteCtrl.text).trim();
    if (raw.isEmpty) {
      showLogosSnack(context, 'AI가 만든 복습 노트 내용을 붙여넣어 주세요.');
      return;
    }
    final note = parseSermonReviewNote(
      raw,
      recordingUri: widget.recordingUri,
      title: widget.recordingTitle,
      durationSeconds: _duration,
    );
    await _store?.save(note);
    if (!mounted) return;
    setState(() {
      _note = note;
      _pasteCtrl.clear();
    });
    showLogosSnack(
      context,
      note.structured ? '4단 복습 노트로 정리해 저장했어요.' : '형식을 찾지 못해 원문 그대로 저장했어요.',
    );
  }

  Future<void> _pasteFromClipboard() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    if (!mounted) return;
    await _applyPasted(text: data?.text ?? '');
  }

  Future<void> _shareNoteText() async {
    final note = _note;
    final text = note != null && !note.isEmpty
        ? note.toShareText()
        : '[설교 원고] ${widget.recordingTitle}\n\n${_transcript.trim()}';
    final bridge = AppStateScope.of(context).nativeBridge;
    final ok = await bridge.shareText(subject: widget.recordingTitle, text: text);
    if (!ok && mounted) {
      await Clipboard.setData(ClipboardData(text: text));
      if (mounted) showLogosSnack(context, '공유 시트를 열 수 없어 내용을 복사했어요.');
    }
  }

  Future<void> _shareGraceCard() async {
    if (_sharingCard) return;
    setState(() => _sharingCard = true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      final boundary = _cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('card');
      final image = await boundary.toImage(pixelRatio: 2.5);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (data == null) throw StateError('png');
      final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
      if (!mounted) return;
      final bridge = AppStateScope.of(context).nativeBridge;
      final ok = await bridge.shareBinaryFile(
        fileName: 'logoson_grace_card.png',
        mimeType: 'image/png',
        base64: base64Encode(bytes),
        subject: widget.recordingTitle,
      );
      if (!ok && mounted) showLogosSnack(context, '이미지 공유 시트를 열지 못했어요.');
    } catch (_) {
      if (mounted) showLogosSnack(context, '은혜 말씀 카드 이미지를 만들지 못했어요.');
    } finally {
      if (mounted) setState(() => _sharingCard = false);
    }
  }

  Future<void> _copyZeroKeyPrompt() async {
    final prompt = ZeroKeyPromptBuilder.build(
      title: widget.recordingTitle,
      transcript: _transcript.isNotEmpty ? _transcript : (_note?.fallbackText ?? ''),
      dateText: widget.dateText,
    );
    await Clipboard.setData(ClipboardData(text: prompt));
    if (mounted) showLogosSnack(context, '복습 노트 요청문을 복사했어요. AI 채팅창에 붙여넣어 주세요.');
  }

  Future<void> _jump(int seconds) => openSavedRecordingAt(
        context,
        uri: widget.recordingUri,
        title: widget.recordingTitle,
        seconds: seconds,
      );

  Widget _sectionTitle(LogosColors c, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Text(
          text,
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: c.accent),
        ),
      );

  Widget _numbered(LogosColors c, List<String> items) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                '${i + 1}. ${items[i]}',
                style: TextStyle(fontSize: 14.5, height: 1.5, color: c.ink),
              ),
            ),
        ],
      );

  Widget _timeChip(LogosColors c, int seconds, String keyName) => ActionChip(
        key: ValueKey(keyName),
        avatar: Icon(Icons.play_arrow_rounded, size: 18, color: c.accent),
        label: Text(formatTimestamp(seconds)),
        onPressed: () => _jump(seconds),
      );

  Widget _graceCard(LogosColors c) {
    final note = _note;
    final quote = note?.graceQuote ?? '';
    return RepaintBoundary(
      key: _cardKey,
      child: Container(
        key: const ValueKey('grace-card'),
        width: double.infinity,
        padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFFFBF6EC), Color(0xFFF1E6D2)],
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              '은혜 말씀',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 13,
                letterSpacing: 4,
                fontWeight: FontWeight.w700,
                color: Color(0xFF8A6A3B),
              ),
            ),
            const SizedBox(height: 14),
            Container(height: 1, color: const Color(0x338A6A3B)),
            const SizedBox(height: 18),
            Text(
              quote.isEmpty ? '복습 노트를 만들면 은혜 말씀이 여기에 담겨요.' : '“$quote”',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 19,
                height: 1.6,
                fontWeight: FontWeight.w600,
                color: Color(0xFF2E261C),
              ),
            ),
            const SizedBox(height: 18),
            Container(height: 1, color: const Color(0x338A6A3B)),
            const SizedBox(height: 12),
            Text(
              widget.recordingTitle,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: 'Pretendard',
                fontSize: 13,
                color: Color(0xFF6B5A43),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final note = _note;
    final chapters = _chapters;
    return SwipeBackRegion(
      child: Scaffold(
      backgroundColor: c.canvas,
      body: Column(
        children: [
          SanctuaryHeader(
            title: '설교 복습 노트',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: _loading
                ? const SanctuaryTextSkeleton()
                : _loadError != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _loadError!,
                                textAlign: TextAlign.center,
                                style: TextStyle(color: c.secondary),
                              ),
                              const SizedBox(height: 12),
                              OutlinedButton.icon(
                                key: const ValueKey('review-retry-btn'),
                                onPressed: _init,
                                icon: const Icon(Icons.refresh_rounded, size: 18),
                                label: const Text('다시 시도'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView(
                    padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MiniPlayerClearance.of(context)),
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 760),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                widget.recordingTitle,
                                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.ink),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  FilledButton.icon(
                                    key: const ValueKey('review-share-text-btn'),
                                    onPressed: _shareNoteText,
                                    icon: const Icon(Icons.share_rounded, size: 18),
                                    label: const Text('노트 공유'),
                                  ),
                                  OutlinedButton.icon(
                                    key: const ValueKey('review-share-card-btn'),
                                    onPressed: _sharingCard ? null : _shareGraceCard,
                                    icon: const Icon(Icons.image_rounded, size: 18),
                                    label: const Text('은혜 말씀 카드'),
                                  ),
                                  OutlinedButton.icon(
                                    key: const ValueKey('review-play-btn'),
                                    onPressed: () => _jump(0),
                                    icon: const Icon(Icons.play_circle_outline_rounded, size: 18),
                                    label: const Text('녹음 듣기'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 14),
                              if (note != null && note.structured) ...[
                                if (note.summary.isNotEmpty)
                                  SanctuaryCard(
                                    key: const ValueKey('review-section-summary'),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        _sectionTitle(c, '1) 핵심 메시지 3줄 요약'),
                                        _numbered(c, note.summary),
                                      ],
                                    ),
                                  ),
                                if (note.verses.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  SanctuaryCard(
                                    key: const ValueKey('review-section-verses'),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        _sectionTitle(c, '2) 인용 성경 구절'),
                                        for (var i = 0; i < note.verses.length; i++)
                                          Padding(
                                            padding: const EdgeInsets.only(bottom: 6),
                                            child: Row(
                                              crossAxisAlignment: CrossAxisAlignment.center,
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    note.verses[i].text,
                                                    style: TextStyle(fontSize: 14.5, height: 1.5, color: c.ink),
                                                  ),
                                                ),
                                                if (note.verses[i].seconds != null) ...[
                                                  const SizedBox(width: 8),
                                                  _timeChip(c, note.verses[i].seconds!, 'review-verse-time-$i'),
                                                ],
                                              ],
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ],
                                if (note.prayers.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  SanctuaryCard(
                                    key: const ValueKey('review-section-prayers'),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        _sectionTitle(c, '3) 이번 주 기도 제목'),
                                        _numbered(c, note.prayers),
                                      ],
                                    ),
                                  ),
                                ],
                                if (note.questions.isNotEmpty) ...[
                                  const SizedBox(height: 12),
                                  SanctuaryCard(
                                    key: const ValueKey('review-section-questions'),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        _sectionTitle(c, '4) 구역·가족 나눔 질문'),
                                        _numbered(c, note.questions),
                                      ],
                                    ),
                                  ),
                                ],
                              ] else if (note != null) ...[
                                SanctuaryCard(
                                  key: const ValueKey('review-fallback-text'),
                                  child: Text(
                                    note.fallbackText,
                                    style: TextStyle(fontSize: 14.5, height: 1.6, color: c.ink),
                                  ),
                                ),
                              ] else
                                SanctuaryCard(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      if (_transcript.isEmpty) ...[
                                        FilledButton.icon(
                                          key: const ValueKey('review-start-stt-btn'),
                                          onPressed: () async {
                                            await Navigator.of(context).push<void>(
                                              MaterialPageRoute<void>(
                                                builder: (_) => SttTranscriptScreen(
                                                  recordingUri: widget.recordingUri,
                                                  recordingTitle: widget.recordingTitle,
                                                  recordedAtSeconds: 0,
                                                  autoStart: true,
                                                ),
                                              ),
                                            );
                                            if (mounted) await _init();
                                          },
                                          icon: const Icon(Icons.auto_awesome_rounded, size: 18),
                                          label: const Text('음성 받아쓰기 시작 → 복습 노트 만들기'),
                                        ),
                                        const SizedBox(height: 10),
                                      ],
                                      Text(
                                        '아직 복습 노트가 없어요. ${_transcript.isEmpty ? '위 버튼으로 받아쓰기를 시작하거나 ' : ''}아래 Zero-Key 버튼으로 요청문을 복사해 AI에게 물어본 뒤, 받은 답을 붙여넣으면 4단 노트로 정리돼요.',
                                        style: TextStyle(fontSize: 14, height: 1.5, color: c.secondary),
                                      ),
                                    ],
                                  ),
                                ),
                              if (chapters.isNotEmpty) ...[
                                const SizedBox(height: 12),
                                SanctuaryCard(
                                  key: const ValueKey('review-section-chapters'),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      _sectionTitle(c, '설교 목차'),
                                      for (var i = 0; i < chapters.length; i++)
                                        ListTile(
                                          key: ValueKey('review-chapter-$i'),
                                          contentPadding: EdgeInsets.zero,
                                          dense: true,
                                          leading: Text(
                                            formatTimestamp(chapters[i].startSeconds),
                                            style: TextStyle(fontWeight: FontWeight.w700, color: c.accent),
                                          ),
                                          title: Text(chapters[i].title, style: TextStyle(color: c.ink)),
                                          trailing: const Icon(Icons.play_arrow_rounded),
                                          onTap: () => _jump(chapters[i].startSeconds),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                              _graceCard(c),
                              const SizedBox(height: 16),
                              SanctuarySectionHeader(title: 'Zero-Key · 키 없이 AI로 정리하기', compact: true),
                              SanctuaryCard(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      'API 키 없이 쓸 수 있어요. 요청문을 복사한 뒤 무료 AI 채팅창에 붙여넣고, 받은 답을 아래에 다시 붙여넣으세요.',
                                      style: TextStyle(fontSize: 13.5, height: 1.5, color: c.secondary),
                                    ),
                                    const SizedBox(height: 10),
                                    FilledButton.icon(
                                      key: const ValueKey('zero-key-copy-prompt-btn'),
                                      onPressed: _copyZeroKeyPrompt,
                                      icon: const Icon(Icons.copy_all_rounded, size: 18),
                                      label: const Text('복습 노트 요청문 복사'),
                                    ),
                                    const SizedBox(height: 8),
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: PopupMenuButton<String>(
                                        useRootNavigator: true,
                                        key: const ValueKey('zero-key-open-ai-menu'),
                                        onSelected: (v) {
                                          switch (v) {
                                            case 'gemini':
                                              openExternalUrl(ZeroKeyPromptBuilder.geminiUrl);
                                            case 'chatgpt':
                                              openExternalUrl(ZeroKeyPromptBuilder.chatGptUrl);
                                            case 'notebooklm':
                                              openExternalUrl(ZeroKeyPromptBuilder.notebookLmUrl);
                                          }
                                        },
                                        itemBuilder: (_) => const [
                                          PopupMenuItem(
                                            key: ValueKey('zero-key-open-gemini'),
                                            value: 'gemini',
                                            child: Text('Gemini 열기'),
                                          ),
                                          PopupMenuItem(
                                            key: ValueKey('zero-key-open-chatgpt'),
                                            value: 'chatgpt',
                                            child: Text('ChatGPT 열기'),
                                          ),
                                          PopupMenuItem(
                                            key: ValueKey('zero-key-open-notebooklm'),
                                            value: 'notebooklm',
                                            child: Text('NotebookLM 열기'),
                                          ),
                                        ],
                                        child: Container(
                                          constraints: const BoxConstraints(minHeight: 44),
                                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                          decoration: BoxDecoration(
                                            color: c.surfaceMuted,
                                            borderRadius: BorderRadius.circular(14),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(Icons.open_in_new_rounded, size: 17, color: c.ink),
                                              const SizedBox(width: 6),
                                              Text(
                                                'AI 앱 열기',
                                                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: c.ink),
                                              ),
                                              const SizedBox(width: 4),
                                              Icon(Icons.arrow_drop_down_rounded, size: 20, color: c.secondary),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ),
                                    const SizedBox(height: 12),
                                    TextField(
                                      key: const ValueKey('review-paste-field'),
                                      controller: _pasteCtrl,
                                      minLines: 3,
                                      maxLines: 8,
                                      decoration: const InputDecoration(
                                        border: OutlineInputBorder(),
                                        hintText: 'AI가 만든 복습 노트 답을 여기에 붙여넣으세요.',
                                      ),
                                    ),
                                    const SizedBox(height: 8),
                                    Wrap(
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        FilledButton(
                                          key: const ValueKey('review-apply-paste-btn'),
                                          onPressed: () => _applyPasted(),
                                          child: const Text('4단 노트로 정리'),
                                        ),
                                        TextButton(
                                          key: const ValueKey('review-paste-clipboard-btn'),
                                          onPressed: _pasteFromClipboard,
                                          child: const Text('클립보드에서 붙여넣기'),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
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
    );
  }
}
