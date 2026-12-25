import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show StandardMessageCodec;
import 'package:material_ui/material_ui.dart';

import '../data/bible_college_api.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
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

  int _initialIndex() {
    final i = _videos.indexWhere((v) => v.videoId == widget.initialVideo.videoId);
    return i < 0 ? 0 : i;
  }

  BibleCollegeVideo get _current =>
      _index >= 0 && _index < _videos.length ? _videos[_index] : widget.initialVideo;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_pausedChurchPlayback) return;
    _pausedChurchPlayback = true;
    // Never play two audio tracks at once: pause church audio/video first.
    final playback = AppStateScope.maybeOf(context)?.playback;
    if (playback != null && playback.isPlaying) {
      unawaited(playback.togglePlayPause());
    }
  }

  void _select(int index) {
    if (index < 0 || index >= _videos.length || index == _index) return;
    setState(() => _index = index);
  }

  Future<void> _openYoutube() async {
    final opener = widget.openUrl ?? openBibleCollegeUrl;
    final ok = await opener(Uri.parse(_current.watchUrl));
    if (!ok && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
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
    final current = _current;
    final number = _index + 1;
    return Scaffold(
      key: const ValueKey('bible-college-player'),
      backgroundColor: c.canvas,
      appBar: AppBar(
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
              ColoredBox(
                color: Colors.black,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: AspectRatio(
                      aspectRatio: 16 / 9,
                      child: _embed(current),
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
                        _Badge(text: '유튜브 공식 플레이어', color: c.tertiary, bg: c.surfaceMuted),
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
              Divider(height: 1, color: c.separator),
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
        style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: color),
      ),
    );
  }
}
