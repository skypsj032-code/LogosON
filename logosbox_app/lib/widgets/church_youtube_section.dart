import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../data/bible_college_api.dart';
import '../data/models.dart';
import '../screens/bible_college_player_screen.dart';
import '../theme/logos_tokens.dart';
import '../widgets/logos_motion.dart';
import '../widgets/sanctuary_widgets.dart';

enum ChurchYoutubeKind {
  sermon('설교'),
  praise('찬양'),
  other('기타');

  const ChurchYoutubeKind(this.label);
  final String label;
}

class ChurchYoutubeVideo {
  const ChurchYoutubeVideo({
    required this.video,
    required this.kind,
    required this.date,
    required this.cleanTitle,
  });

  final BibleCollegeVideo video;
  final ChurchYoutubeKind kind;
  final String date;
  final String cleanTitle;
}

/// 5.26.220: public RSS of 연세중앙교회 @yonsei1986 (no API key).
abstract final class ChurchYoutubeFeed {
  static const String channelId = 'UCxpCUGw1ESBlYWrI57RqoGg';
  static const String url =
      'https://www.youtube.com/feeds/videos.xml?channel_id=$channelId';

  static String _unescape(String s) => s
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&');

  static ChurchYoutubeKind classify(String title) {
    final tags = RegExp(r'\[([^\]]+)\]')
        .allMatches(title)
        .map((m) => m[1]!)
        .join(' ');
    if (RegExp(r'설교|말씀').hasMatch(tags) &&
        !RegExp(r'찬양|특송|찬양대').hasMatch(tags)) {
      return ChurchYoutubeKind.sermon;
    }
    if (RegExp(r'찬양|특송|찬양대|성가|연주|찬송|워십|주일\s*5\s*부').hasMatch(tags)) {
      return ChurchYoutubeKind.praise;
    }
    if (tags.contains('절기행사') || tags.contains('성탄절')) {
      return RegExp(r'찬양|찬송|성가').hasMatch(title)
          ? ChurchYoutubeKind.praise
          : ChurchYoutubeKind.other;
    }
    if (RegExp(r'뉴스|News', caseSensitive: false).hasMatch(tags)) {
      return ChurchYoutubeKind.other;
    }
    if (title.contains('설교')) return ChurchYoutubeKind.sermon;
    if (RegExp(r'찬양|특송|찬양대|찬송').hasMatch(title)) {
      return ChurchYoutubeKind.praise;
    }
    if (RegExp(r'예배|삼일|금요철야|성회').hasMatch(tags)) {
      return ChurchYoutubeKind.sermon;
    }
    return ChurchYoutubeKind.other;
  }

  static List<ChurchYoutubeVideo> parse(String xml) {
    final out = <ChurchYoutubeVideo>[];
    final seen = <String>{};
    for (final e in RegExp(r'<entry>([\s\S]*?)</entry>').allMatches(xml)) {
      final body = e[1]!;
      final id = RegExp(r'<yt:videoId>([^<]+)</yt:videoId>').firstMatch(body)?[1];
      if (id == null ||
          !RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id) ||
          !seen.add(id)) {
        continue;
      }
      final title = _unescape(
        RegExp(r'<title>([\s\S]*?)</title>').firstMatch(body)?[1] ?? '',
      ).trim();
      if (title.isEmpty) continue;
      final published =
          RegExp(r'<published>([^<]+)</published>').firstMatch(body)?[1] ?? '';
      final titleDate =
          RegExp(r'\d{4}-\d{2}-\d{2}').allMatches(title).lastOrNull?[0];
      final date = titleDate ??
          (published.length >= 10 ? published.substring(0, 10) : '');
      final clean = title
          .replaceAll(RegExp(r'\[[^\]]*\]'), ' ')
          .replaceAll(RegExp(r'\d{4}-\d{2}-\d{2}'), ' ')
          .replaceAll(RegExp(r'\s+'), ' ')
          .trim();
      out.add(ChurchYoutubeVideo(
        video: BibleCollegeVideo(
          videoId: id,
          title: title,
          playlistId: '',
          thumbnailUrl: BibleCollegeApi.thumbnailFor(id),
          publishedText: date,
        ),
        kind: classify(title),
        date: date,
        cleanTitle: clean,
      ));
      if (out.length >= 15) break;
    }
    return out;
  }

  static String _norm(String s) =>
      s.toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]', unicode: true), '');

  /// Hides a YouTube video when the church server already shows the same
  /// date and title on home. Also removes duplicates within the feed.
  static List<ChurchYoutubeVideo> dedupe(
    List<ChurchYoutubeVideo> videos,
    Iterable<VideoItem> churchVideos,
  ) {
    final existing = <String>{
      for (final v in churchVideos) '${v.date}|${_norm(v.title)}',
    };
    final seen = <String>{};
    return videos.where((v) {
      final key = '${v.date}|${_norm(v.cleanTitle)}';
      if (existing.contains(key)) return false;
      return seen.add(key);
    }).toList(growable: false);
  }

  static Future<List<ChurchYoutubeVideo>> fetch({http.Client? client}) async {
    final c = client ?? http.Client();
    try {
      final res = await c
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) {
        throw http.ClientException('YouTube RSS HTTP ${res.statusCode}');
      }
      return parse(utf8.decode(res.bodyBytes, allowMalformed: true));
    } finally {
      if (client == null) c.close();
    }
  }
}

class ChurchYoutubeSection extends StatefulWidget {
  const ChurchYoutubeSection({
    super.key,
    this.churchVideos = const [],
    this.loader,
    this.embedBuilder,
  });

  final List<VideoItem> churchVideos;
  final Future<List<ChurchYoutubeVideo>> Function()? loader;
  final Widget Function(String videoId)? embedBuilder;

  @override
  State<ChurchYoutubeSection> createState() => _ChurchYoutubeSectionState();
}

class _ChurchYoutubeSectionState extends State<ChurchYoutubeSection> {
  List<ChurchYoutubeVideo> _videos = const [];
  bool _loading = true;
  bool _expanded = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  Future<void> _load() async {
    try {
      final videos =
          await (widget.loader ?? ChurchYoutubeFeed.fetch)();
      if (!mounted) return;
      setState(() {
        _videos = videos;
        _loading = false;
      });
    } catch (_) {
      // The church server lists remain available when YouTube is unreachable.
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _play(ChurchYoutubeVideo item, List<ChurchYoutubeVideo> visible) {
    Navigator.of(context, rootNavigator: true).push<void>(
      LogosSheetRoute<void>(
        builder: (_) => BibleCollegePlayerScreen(
          initialVideo: item.video,
          playlistTitle: '교회 유튜브 최신 영상',
          playlistVideos: [for (final v in visible) v.video],
          embedBuilder: widget.embedBuilder,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const SizedBox.shrink();
    final visible = ChurchYoutubeFeed.dedupe(_videos, widget.churchVideos);
    if (visible.isEmpty) return const SizedBox.shrink();
    final c = context.logos;
    final shown = _expanded ? visible : visible.take(5).toList();
    return Column(
      key: const ValueKey('home-church-youtube'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SanctuarySectionHeader(
          title: '교회 유튜브 최신 영상',
          actionLabel: visible.length > 5 ? (_expanded ? '접기' : '더보기') : null,
          onAction: visible.length > 5
              ? () => setState(() => _expanded = !_expanded)
              : null,
        ),
        for (final item in shown)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SanctuaryCard(
              key: ValueKey('home-youtube-${item.video.videoId}'),
              padding: const EdgeInsets.all(10),
              onTap: () => _play(item, visible),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: Image.network(
                      item.video.thumbnailUrl,
                      width: 100,
                      height: 64,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => SizedBox(
                        width: 100,
                        height: 64,
                        child: ColoredBox(
                          color: c.surfaceMuted,
                          child: Icon(Icons.play_circle_outline, color: c.secondary),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.cleanTitle.isEmpty
                              ? item.video.title
                              : item.cleanTitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: c.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${item.kind.label} · ${item.date} · YouTube',
                          style: TextStyle(fontSize: 12, color: c.secondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
