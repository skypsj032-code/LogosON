import 'phone_features.dart';
import 'media_tools.dart';
import 'package:material_ui/material_ui.dart';
import 'package:video_player/video_player.dart';

import '../widgets/sanctuary_widgets.dart';

class LocalSavedMedia extends StatefulWidget {
  const LocalSavedMedia({
    super.key,
    required this.uri,
    required this.title,
    required this.video,
  });

  final Uri uri;
  final String title;
  final bool video;

  @override
  State<LocalSavedMedia> createState() => _LocalSavedMediaState();
}

class _LocalSavedMediaState extends State<LocalSavedMedia> {
  late final VideoPlayerController _player = VideoPlayerController.contentUri(
    widget.uri,
  );
  late final Future<void> _initialize = _load();
  Future<void> _load() async {
    await _player.initialize();
    if (mounted) await _player.play();
  }

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Column(
        children: [
          SanctuaryHeader(
            title: widget.title,
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(
            child: FutureBuilder<void>(
              future: _initialize,
              builder: (_, loading) {
                if (loading.hasError) {
                  return const Center(child: Text('저장 파일을 재생하지 못했어요.'));
                }
                if (loading.connectionState != ConnectionState.done) {
                  return const Center(child: CircularProgressIndicator());
                }
                return ValueListenableBuilder<VideoPlayerValue>(
                  valueListenable: _player,
                  builder: (_, value, _) {
                    final end = value.duration.inMilliseconds;
                    final pos = value.position.inMilliseconds.clamp(0, end);
                    return ListView(
                      padding: const EdgeInsets.all(16),
                      children: [
                        if (widget.video)
                          AspectRatio(
                            aspectRatio: value.aspectRatio > 0
                                ? value.aspectRatio
                                : 16 / 9,
                            child: VideoPlayer(_player),
                          )
                        else
                          const Icon(Icons.headphones, size: 60),
                        OutlinedButton.icon(
                          icon: const Icon(Icons.more_horiz),
                          label: const Text('이름 변경·공유·다른 앱으로 열기'),
                          onPressed: () async {
                            await _player.pause();
                            if (context.mounted) await phonePage(context, 'saved', uri: widget.uri, title: widget.title);
                          },
                        ),
                        if (!widget.video && end > 0)
                          OutlinedButton.icon(
                            icon: const Icon(Icons.content_cut),
                            label: const Text('파형·구간 편집'),
                            onPressed: () async {
                              await _player.pause();
                              if (!context.mounted) return;
                              await Navigator.of(context).push<void>(MaterialPageRoute(
                                builder: (_) => AudioEditor(uri: widget.uri, title: widget.title, duration: end)));
                            },
                          ),
                        if (end > 0)
                          Slider(
                            value: pos.toDouble(),
                            max: end.toDouble(),
                            onChanged: (ms) => _player.seekTo(
                              Duration(milliseconds: ms.round()),
                            ),
                          ),
                        IconButton(
                          tooltip: value.isPlaying ? '일시정지' : '재생',
                          icon: Icon(
                            value.isPlaying ? Icons.pause : Icons.play_arrow,
                          ),
                          onPressed: () => value.isPlaying
                              ? _player.pause()
                              : _player.play(),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    ),
  );
}
