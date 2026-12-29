import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData, StandardMessageCodec;
import 'package:material_ui/material_ui.dart';

import '../data/bible_college_api.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import 'bible_college_quiz_screen.dart';
import 'bible_college_screen.dart' show openBibleCollegeUrl;

/// Strict YouTube video id check (same rule as native YouTubeEmbedView).
final RegExp _youtubeVideoId = RegExp(r'^[A-Za-z0-9_-]{6,20}$');

bool isValidYoutubeVideoId(String id) => _youtubeVideoId.hasMatch(id);

/// 5.26.198: 성경대학 lecture player — plays the official YouTube embed
/// (`https://www.youtube.com/embed/<videoId>`) inside LogosON via the native
/// Android WebView PlatformView `logoson/youtube_embed`. No streams extracted.
class BibleCollegePlayerScreen extends StatefulWidget {
  const BibleCollegePlayerScreen({
    super.key,
    required this.initialVideo,
    required this.playlistTitle,
    required this.playlistVideos,
    this.openUrl,
    this.embedBuilder,
  });

  final BibleCollegeVideo initialVideo;
  final String playlistTitle;
  final List<BibleCollegeVideo> playlistVideos;
  final Future<bool> Function(Uri uri)? openUrl;

  /// Test hook: replaces the native Android embed view.
  final Widget Function(String videoId)? embedBuilder;

  @override
  State<BibleCollegePlayerScreen> createState() => _BibleCollegePlayerScreenState();
}

class _BibleCollegePlayerScreenState extends State<BibleCollegePlayerScreen> {
  late final List<BibleCollegeVideo> _videos = widget.playlistVideos.isEmpty
      ? <BibleCollegeVideo>[widget.initialVideo]
      : widget.playlistVideos;
  late int _index = _initialIndex();
  bool _pausedChurchPlayback = false;

  // 5.26.201: `강의 목록` | `내 필기` tabs and per-lecture auto-saved notes.
  bool _showNotes = false;
  final TextEditingController _noteCtrl = TextEditingController();
  Timer? _noteSaveTimer;
  String _noteVideoId = '';
  String _noteSavedText = '';
  bool _noteDirty = false;

  int _initialIndex() {
    final i = _videos.indexWhere((v) => v.videoId == widget.initialVideo.videoId);
    return i < 0 ? 0 : i;
  }

  BibleCollegeVideo get _current =>
      _index >= 0 && _index < _videos.length ? _videos[_index] : widget.initialVideo;

  @override
  void initState() {
    super.initState();
    _noteVideoId = _current.videoId;
  }

  // 5.26.202: auto PiP while the lecture screen is open (same mechanism as
  // PlayerScreen: AppState reports `videoPlaying` to MainActivity).
  AppState? _pipState;
  final GlobalKey _embedSlotKey = GlobalKey();
  double _dismissDy = 0;
  double _headerDrag = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppStateScope.maybeOf(context);
    if (state != null && !identical(_pipState, state)) {
      // 5.26.206: if the inherited AppState instance changes, release the
      // previous owner so bibleCollegePipActive cannot stay stuck on.
      _pipState?.unregisterPipActionTarget(_onPipAction);
      _pipState?.setBibleCollegePip(false);
      _pipState = state;
      state.setBibleCollegePip(true);
      state.registerPipActionTarget(_onPipAction);
    }
    _pauseChurchPlaybackOnce();
  }

  /// 5.26.203: PiP RemoteActions. The YouTube embed exposes no play/pause API,
  /// so `toggle` is left to the embed; `listen` keeps the lecture as is (the
  /// native side closes the small window without pausing); `stop` closes it.
  Future<void> _onPipAction(String action) async {
    if (action == 'stop' && mounted) {
      Navigator.of(context).maybePop();
    }
  }

  @override
  void dispose() {
    _pipState?.unregisterPipActionTarget(_onPipAction);
    _pipState?.setBibleCollegePip(false);
    _pipState = null;
    _noteSaveTimer?.cancel();
    if (_noteDirty) {
      // Best effort: persist a pending edit when leaving the player.
      final state = _noteState;
      if (state != null) {
        final video = _videoById(_noteVideoId);
        unawaited(state.saveBibleCollegeNote(
          videoId: _noteVideoId,
          title: video?.title ?? '',
          url: video?.watchUrl ?? '',
          thumbnail: video?.thumbnailUrl ?? '',
          playlistTitle: widget.playlistTitle,
          text: _noteCtrl.text,
        ));
      }
    }
    _noteCtrl.dispose();
    super.dispose();
  }

  AppState? _noteState;

  BibleCollegeVideo? _videoById(String id) {
    for (final v in _videos) {
      if (v.videoId == id) return v;
    }
    return widget.initialVideo.videoId == id ? widget.initialVideo : null;
  }

  void _loadNoteFor(String videoId) {
    final state = _noteState;
    final text = state?.bibleCollegeNoteText(videoId) ?? '';
    _noteVideoId = videoId;
    _noteSavedText = text;
    _noteDirty = false;
    _noteCtrl.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }

  Future<void> _flushNote() async {
    _noteSaveTimer?.cancel();
    if (!_noteDirty) return;
    final state = _noteState;
    if (state == null) return;
    final id = _noteVideoId;
    final text = _noteCtrl.text;
    _noteDirty = false;
    _noteSavedText = text.trim();
    final video = _videoById(id);
    await state.saveBibleCollegeNote(
      videoId: id,
      title: video?.title ?? '',
      url: video?.watchUrl ?? '',
      thumbnail: video?.thumbnailUrl ?? '',
      playlistTitle: widget.playlistTitle,
      text: text,
    );
  }

  void _onNoteChanged(String _) {
    _noteDirty = _noteCtrl.text.trim() != _noteSavedText;
    _noteSaveTimer?.cancel();
    _noteSaveTimer = Timer(const Duration(milliseconds: 600), () {
      unawaited(_flushNote());
    });
    setState(() {});
  }

  Future<void> _copyNote() async {
    final text = _noteCtrl.text.trim();
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(content: Text('필기를 복사했어요.')));
  }

  void _pauseChurchPlaybackOnce() {
    if (_pausedChurchPlayback) return;
    _pausedChurchPlayback = true;
    // Never play two audio tracks at once: pause church audio/video first.
    final playback = AppStateScope.maybeOf(context)?.playback;
    if (playback != null && playback.isPlaying) {
      scheduleMicrotask(() {
        if (playback.isPlaying) {
          unawaited(playback.togglePlayPause());
        }
      });
    }
  }

  void _select(int index) {
    if (index < 0 || index >= _videos.length || index == _index) return;
    unawaited(_flushNote());
    setState(() {
      _index = index;
      _loadNoteFor(_current.videoId);
    });
  }

  Future<void> _openYoutube() async {
    final opener = widget.openUrl ?? openBibleCollegeUrl;
    final ok = await opener(Uri.parse(_current.watchUrl));
    if (!ok && mounted) {
      ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        const SnackBar(content: Text('YouTube를 열 수 없어요.')),
      );
    }
  }

  bool get _canUseNativeEmbed =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  Widget _embed(BibleCollegeVideo video) {
    final builder = widget.embedBuilder;
    if (builder != null) {
      return KeyedSubtree(
        key: ValueKey('bible-college-embed-${video.videoId}'),
        child: builder(video.videoId),
      );
    }
    if (!isValidYoutubeVideoId(video.videoId)) {
      return const ColoredBox(
        color: Colors.black,
        child: Center(
          child: Text(
            '이 강의는 앱에서 재생할 수 없어요.\n오른쪽 위 YouTube 버튼으로 열어 주세요.',
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.white70, fontSize: 13),
          ),
        ),
      );
    }
    if (!_canUseNativeEmbed) {
      return ColoredBox(
        key: ValueKey('bible-college-embed-${video.videoId}'),
        color: Colors.black,
        child: const Center(
          child: Icon(Icons.play_circle_outline_rounded, color: Colors.white54, size: 48),
        ),
      );
    }
    return AndroidView(
      key: ValueKey('bible-college-embed-${video.videoId}'),
      viewType: 'logoson/youtube_embed',
      layoutDirection: TextDirection.ltr,
      creationParams: <String, dynamic>{'videoId': video.videoId},
      creationParamsCodec: const StandardMessageCodec(),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    final state = AppStateScope.maybeOf(context);
    if (!identical(state, _noteState) || _noteState == null) {
      _noteState = state;
      if (!_noteDirty) _loadNoteFor(_current.videoId);
    }
    final current = _current;
    final inPip = (state?.inPip ?? false) && (state?.bibleCollegePipActive ?? false);
    if (inPip) {
      return Scaffold(
        key: const ValueKey('bible-college-player'),
        backgroundColor: Colors.black,
        body: SizedBox.expand(
          key: const ValueKey('bible-college-pip-video'),
          child: KeyedSubtree(key: _embedSlotKey, child: _embed(current)),
        ),
      );
    }
    final number = _index + 1;
    final hasNote = _noteCtrl.text.trim().isNotEmpty ||
        (state?.bibleCollegeNoteText(current.videoId).isNotEmpty ?? false);
    return Transform.translate(
      offset: Offset(0, _dismissDy),
      child: Scaffold(
      key: const ValueKey('bible-college-player'),
      backgroundColor: c.canvas,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: IconButton(
          key: const ValueKey('bible-college-back-button'),
          tooltip: '뒤로',
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          onPressed: () => Navigator.of(context).maybePop(),
          icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
        ),
        flexibleSpace: GestureDetector(
          key: const ValueKey('bible-college-header-drag'),
          behavior: HitTestBehavior.translucent,
          onVerticalDragUpdate: (d) {
            _headerDrag += d.delta.dy;
            final dy = _headerDrag.clamp(0.0, 240.0);
            if (dy != _dismissDy) setState(() => _dismissDy = dy);
          },
          onVerticalDragEnd: (d) {
            final close = _headerDrag >= 56 ||
                ((d.primaryVelocity ?? 0) >= 700 && _headerDrag > 12);
            _headerDrag = 0;
            if (close) {
              Navigator.of(context).maybePop();
            } else if (_dismissDy != 0) {
              setState(() => _dismissDy = 0);
            }
          },
        ),
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        elevation: 0,
        title: Text(
          widget.playlistTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            key: const ValueKey('bible-college-player-open-youtube'),
            tooltip: 'YouTube에서 보기',
            onPressed: _openYoutube,
            icon: const Icon(Icons.open_in_new_rounded, size: 20),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 860),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 5.26.202: let the lecture video shrink on short windows so the
              // controls below never overflow.
              Flexible(
                child: ColoredBox(
                  color: Colors.black,
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 720),
                      child: AspectRatio(
                        aspectRatio: 16 / 9,
                        child: KeyedSubtree(key: _embedSlotKey, child: _embed(current)),
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      current.title,
                      key: const ValueKey('bible-college-player-title'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        color: c.ink,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _Badge(text: '$number강 / ${_videos.length}강', color: c.accent, bg: c.surfaceMuted),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton.icon(
                            key: const ValueKey('bible-college-prev'),
                            onPressed: _index > 0 ? () => _select(_index - 1) : null,
                            icon: const Icon(Icons.skip_previous_rounded, size: 20),
                            label: const Text('이전 강의'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            key: const ValueKey('bible-college-next'),
                            onPressed: _index < _videos.length - 1
                                ? () => _select(_index + 1)
                                : null,
                            icon: const Icon(Icons.skip_next_rounded, size: 20),
                            label: const Text('다음 강의'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: _PlayerTab(
                        key: const ValueKey('bible-college-tab-list'),
                        label: '강의 목록',
                        selected: !_showNotes,
                        onTap: () => setState(() => _showNotes = false),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _PlayerTab(
                        key: const ValueKey('bible-college-tab-notes'),
                        label: hasNote ? '내 필기 · 작성됨' : '내 필기',
                        selected: _showNotes,
                        onTap: () => setState(() => _showNotes = true),
                      ),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: c.separator),
              if (_showNotes)
                Expanded(child: _buildNotesPanel(c, current))
              else
              Expanded(
                child: ListView.builder(
                  key: const ValueKey('bible-college-player-list'),
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
                  itemCount: _videos.length,
                  itemBuilder: (_, i) {
                    final v = _videos[i];
                    final active = i == _index;
                    return Material(
                      key: ValueKey('bible-college-player-item-${v.videoId}'),
                      color: active ? c.surfaceMuted : Colors.transparent,
                      borderRadius: BorderRadius.circular(12),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => _select(i),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 30,
                                child: active
                                    ? Icon(Icons.equalizer_rounded, size: 18, color: c.accent)
                                    : Text(
                                        '${i + 1}',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(fontSize: 13, color: c.tertiary),
                                      ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  v.title,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                                    color: active ? c.accent : c.ink,
                                  ),
                                ),
                              ),
                              if (v.durationText.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Text(
                                  v.durationText,
                                  style: TextStyle(fontSize: 12, color: c.tertiary),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      ),
    );
  }

  Widget _buildNotesPanel(LogosColors c, BibleCollegeVideo current) {
    final saved = !_noteDirty;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 10, 16, 12 + MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '이 강의 필기 · ${current.title}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: c.secondary),
                ),
              ),
              Text(
                saved ? '자동 저장됨' : '저장 중…',
                key: const ValueKey('bible-college-note-status'),
                style: TextStyle(fontSize: 12, color: c.tertiary),
              ),
              const SizedBox(width: 4),
              TextButton.icon(
                key: const ValueKey('bible-college-note-quiz'),
                onPressed: _noteCtrl.text.trim().isEmpty
                    ? null
                    : () async {
                        await _flushNote();
                        if (!mounted) return;
                        await Navigator.of(context).push<void>(
                          MaterialPageRoute<void>(
                            builder: (_) => BibleCollegeQuizScreen(
                              title: current.title,
                              sourceText: _noteCtrl.text,
                            ),
                          ),
                        );
                      },
                icon: const Icon(Icons.quiz_rounded, size: 17),
                label: const Text('요약 · 퀴즈'),
              ),
              TextButton.icon(
                key: const ValueKey('bible-college-note-copy'),
                onPressed: _noteCtrl.text.trim().isEmpty ? null : _copyNote,
                icon: const Icon(Icons.copy_rounded, size: 17),
                label: const Text('복사'),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: TextField(
              key: const ValueKey('bible-college-note-field'),
              controller: _noteCtrl,
              onChanged: _onNoteChanged,
              expands: true,
              maxLines: null,
              minLines: null,
              textAlignVertical: TextAlignVertical.top,
              keyboardType: TextInputType.multiline,
              decoration: InputDecoration(
                hintText: '강의를 보며 들은 말씀을 적어 보세요. 자동으로 저장돼요.',
                filled: true,
                fillColor: c.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide(color: c.cardBorder),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '필기는 보관함의 북마크에 함께 보관되고, 백업 파일에도 저장돼요.',
            style: TextStyle(fontSize: 12, color: c.tertiary),
          ),
        ],
      ),
    );
  }
}

class _PlayerTab extends StatelessWidget {
  const _PlayerTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.logos;
    return Material(
      color: selected ? c.softRed : c.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: selected ? c.accent.withValues(alpha: 0.45) : c.cardBorder),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              color: selected ? c.accent : c.ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _Badge extends StatelessWidget {
  const _Badge({required this.text, required this.color, required this.bg});

  final String text;
  final Color color;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(
        text,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: color),
      ),
    );
  }
}
