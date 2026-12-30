import 'dart:convert';

import 'package:http/http.dart' as http;

/// 5.26.196: 성경대학 — NOKEAD (@jeesfather) YouTube channel, organized by playlist.
///
/// Only public playlist/video *metadata* (ids, titles, durations, thumbnails) is
/// read. Playback always opens the normal YouTube watch/playlist page through
/// url_launcher; no media streams are extracted.
class BibleCollegePlaylist {
  const BibleCollegePlaylist({
    required this.id,
    required this.title,
    required this.videoCountText,
    required this.thumbnailUrl,
  });

  final String id;
  final String title;
  final String videoCountText;
  final String thumbnailUrl;

  String get playlistUrl => 'https://www.youtube.com/playlist?list=$id';
}

class BibleCollegeVideo {
  const BibleCollegeVideo({
    required this.videoId,
    required this.title,
    required this.playlistId,
    required this.thumbnailUrl,
    this.durationText = '',
    this.publishedText = '',
  });

  final String videoId;
  final String title;
  final String playlistId;
  final String thumbnailUrl;
  final String durationText;
  final String publishedText;

  String get watchUrl => playlistId.isEmpty
      ? Uri.https('www.youtube.com', '/watch', {'v': videoId}).toString()
      :
      'https://www.youtube.com/watch?v=$videoId&list=$playlistId';
}

class BibleCollegeApi {
  BibleCollegeApi({http.Client? client})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

  final http.Client _client;
  final bool _ownsClient;

  static const String channelName = 'NOKEAD';
  static const String channelHandle = '@jeesfather';
  static const String channelId = 'UCS3zxT-FhgkhWq8VqPaLrnQ';
  static const String channelUrl = 'https://www.youtube.com/@jeesfather';
  static const String playlistsUrl =
      'https://www.youtube.com/@jeesfather/playlists';

  static const Map<String, String> _headers = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124 Safari/537.36',
    'Accept-Language': 'ko-KR,ko;q=0.9',
  };

  static const Duration _timeout = Duration(seconds: 15);

  /// Built-in catalog verified on 2026-12-25 (25 public playlists, channel order).
  static const List<BibleCollegePlaylist> fallbackPlaylists = [
    BibleCollegePlaylist(id: 'PLNXuorg4gUD8', title: '2027 복음의 이해(마가복음 통독)', videoCountText: '동영상 17개', thumbnailUrl: 'https://i.ytimg.com/vi/7N3-SYp2O88/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLaxEQMN_PFOk', title: '2026 신앙의 이해', videoCountText: '동영상 6개', thumbnailUrl: 'https://i.ytimg.com/vi/WOXjn5bCwvE/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLbOYtxKGBLcI', title: '2026 (8월 로마서 통독) 구원의 이해', videoCountText: '동영상 6개', thumbnailUrl: 'https://i.ytimg.com/vi/AOOlOum2ex8/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXxGYsR8T43NYanfPuDoME1I', title: '생명수 침례교회 (마가복음 세미나)', videoCountText: '동영상 6개', thumbnailUrl: 'https://i.ytimg.com/vi/It0agnRXuyo/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXy5rZ0NcrT3Kf1s6QWxlq-V', title: '2025 연세성경학교(가을) 주제편2', videoCountText: '동영상 11개', thumbnailUrl: 'https://i.ytimg.com/vi/i6uP1F1XLUQ/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXyjAfnhZxWbWAnHahnz6Tz2', title: '2025 신앙의 이해 (갈라디아서, 야고보서, 히브리서 통독)', videoCountText: '동영상 5개', thumbnailUrl: 'https://i.ytimg.com/vi/YVKiQDFtI2I/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXyLsOoTU1lc6kpy2o_60XdE', title: '2025 (7월) 로마서 통독', videoCountText: '동영상 6개', thumbnailUrl: 'https://i.ytimg.com/vi/PPlEMeQUdXw/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXwd_Os5IRPihi9R8i20TkAe', title: '2025 연세성경학교(봄) 주제편1', videoCountText: '에피소드 12개', thumbnailUrl: 'https://i.ytimg.com/vi/ekUFsl1SDl4/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXyF0pd2RXXplwTzWNULlM4U', title: '2025 구원의 이해 (로마서 통독)', videoCountText: '동영상 5개', thumbnailUrl: 'https://i.ytimg.com/vi/LBCnini5aj0/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXwm82krtMGhK5E9XAIJsMw-', title: '2025 복음의 이해 (마가복음 통독)', videoCountText: '동영상 6개', thumbnailUrl: 'https://i.ytimg.com/vi/xeRWxg-9nb8/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXw-tNFU9SSSVqShC2oV6-5x', title: '2024 연세성경학교(가을) 신약2', videoCountText: '동영상 12개', thumbnailUrl: 'https://i.ytimg.com/vi/fkE4KaTXkI4/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXy9tFABJ70zzg4f5iUxjvDx', title: '2024 연세성경학교(봄) 신약1', videoCountText: '에피소드 12개', thumbnailUrl: 'https://i.ytimg.com/vi/IyW-CF3AReY/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXxf6RLhZK4mZE2Npu7ArOxo', title: '2024 겨울 계절학기 (로마서)', videoCountText: '동영상 6개', thumbnailUrl: 'https://i.ytimg.com/vi/X-Qtjpw92-I/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXza8p9wOYRv04dOlKtCrlIb', title: '2024 겨울 계절학기 (마가복음)', videoCountText: '에피소드 10개', thumbnailUrl: 'https://i.ytimg.com/vi/Fmc2eOknAWA/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXwcFkOioWSJ_xNv_-DpnHxZ', title: '2024년 마가복음 세미나(for 대청 새내기)', videoCountText: '동영상 7개', thumbnailUrl: 'https://i.ytimg.com/vi/lSba6eaMRzU/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXxpCt7Sl_HKvRHvAg3KdN2-', title: '2023 가울 연세성경학교  가을학기 구약II 지혜서/선지서', videoCountText: '에피소드 11개', thumbnailUrl: 'https://i.ytimg.com/vi/8CWUVYh6kaU/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXzf7zZZUbOXBJo-xrQwO7h3', title: '2023 로마서 세미나(청년 직분자)', videoCountText: '동영상 12개', thumbnailUrl: 'https://i.ytimg.com/vi/-uf_rbK_K5E/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXyj_4cskPzeKNHY5EtETsQD', title: '2023 연세성경학교 봄학기 구약I 역사서', videoCountText: '동영상 13개', thumbnailUrl: 'https://i.ytimg.com/vi/D47-kzHH3JE/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXzfd3xOMTRXwWKZJf3e5dU7', title: '마가복음 (2022 장년 직분자)여름성경학교', videoCountText: '동영상 8개', thumbnailUrl: 'https://i.ytimg.com/vi/pyN3W3jjotI/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXz1PJaGOJ9sGy32u0Z1G_HR', title: '2021 가을 (신약2)', videoCountText: '동영상 10개', thumbnailUrl: 'https://i.ytimg.com/vi/2N0d29WjlV4/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXzePSfntF_s3rXODrNhOM2N', title: '2021 봄 (신약1)', videoCountText: '동영상 12개', thumbnailUrl: 'https://i.ytimg.com/vi/92t0hNGMKPI/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXy-KEZ_JYt9CTq_c8824gAi', title: '선지서(2020)', videoCountText: '동영상 20개', thumbnailUrl: 'https://i.ytimg.com/vi/g0is-yZuGfg/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXwV-3SJ79b8G3J87w_t9ufz', title: '지혜서(2020)', videoCountText: '동영상 6개', thumbnailUrl: 'https://i.ytimg.com/vi/Up6YwxZXReQ/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXzNsToJv1Qk2jS0Xb7sasx5', title: '구약의 역사서 17권(창세기~에스더)', videoCountText: '동영상 40개', thumbnailUrl: 'https://i.ytimg.com/vi/jc0mbpKJStw/hqdefault.jpg'),
    BibleCollegePlaylist(id: 'PLKL8yXIYqFXwjF_QKyUyt6X1XaX3QN7Zs', title: '365 평신도성경대학(구약편)', videoCountText: '동영상 86개', thumbnailUrl: 'https://i.ytimg.com/vi/dCAkSVGhzvM/hqdefault.jpg'),
  ];

  void close() {
    if (_ownsClient) _client.close();
  }

  Future<String?> _get(Uri uri) async {
    try {
      final res = await _client.get(uri, headers: _headers).timeout(_timeout);
      if (res.statusCode != 200) return null;
      return utf8.decode(res.bodyBytes, allowMalformed: true);
    } catch (_) {
      return null;
    }
  }

  /// Live playlist list; falls back to [fallbackPlaylists] when offline/blocked.
  Future<List<BibleCollegePlaylist>> fetchPlaylists() async {
    final html = await _get(Uri.parse(playlistsUrl));
    if (html != null) {
      final parsed = parsePlaylistsHtml(html);
      if (parsed.isNotEmpty) return parsed;
    }
    return fallbackPlaylists;
  }

  /// Live videos of one playlist (page first, RSS fallback). Throws when both fail.
  Future<List<BibleCollegeVideo>> fetchPlaylistVideos(String playlistId) async {
    final html = await _get(
      Uri.parse('https://www.youtube.com/playlist?list=$playlistId'),
    );
    if (html != null) {
      final parsed = parsePlaylistVideosHtml(html, playlistId);
      if (parsed.isNotEmpty) return parsed;
    }
    final xml = await _get(
      Uri.parse(
        'https://www.youtube.com/feeds/videos.xml?playlist_id=$playlistId',
      ),
    );
    if (xml != null) {
      final parsed = parsePlaylistRss(xml, playlistId);
      if (parsed.isNotEmpty) return parsed;
    }
    throw const BibleCollegeLoadException('성경대학 강의를 불러오지 못했어요.');
  }

  /// Extracts the ytInitialData JSON object from a YouTube page.
  static Object? extractInitialData(String html) {
    final marker = html.indexOf('ytInitialData');
    if (marker < 0) return null;
    final start = html.indexOf('{', marker);
    if (start < 0) return null;
    var depth = 0;
    var inString = false;
    var escaped = false;
    for (var i = start; i < html.length; i++) {
      final ch = html.codeUnitAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == 0x5c) {
          escaped = true;
        } else if (ch == 0x22) {
          inString = false;
        }
        continue;
      }
      if (ch == 0x22) {
        inString = true;
      } else if (ch == 0x7b) {
        depth++;
      } else if (ch == 0x7d) {
        depth--;
        if (depth == 0) {
          try {
            return jsonDecode(html.substring(start, i + 1));
          } catch (_) {
            return null;
          }
        }
      }
    }
    return null;
  }

  static void _collect(
    Object? node,
    String key,
    List<Map<String, dynamic>> out,
  ) {
    if (node is Map) {
      final hit = node[key];
      if (hit is Map) out.add(Map<String, dynamic>.from(hit));
      for (final v in node.values) {
        _collect(v, key, out);
      }
    } else if (node is List) {
      for (final v in node) {
        _collect(v, key, out);
      }
    }
  }

  static void _collectParts(Object? node, List<Map<String, dynamic>> out) {
    if (node is Map) {
      final parts = node['metadataParts'];
      if (parts is List) {
        for (final p in parts) {
          if (p is Map) out.add(Map<String, dynamic>.from(p));
        }
      }
      for (final v in node.values) {
        _collectParts(v, out);
      }
    } else if (node is List) {
      for (final v in node) {
        _collectParts(v, out);
      }
    }
  }

  static String _text(Object? node) {
    if (node is! Map) return '';
    final simple = node['simpleText'];
    if (simple is String) return simple;
    final content = node['content'];
    if (content is String) return content;
    final runs = node['runs'];
    if (runs is List) {
      return runs
          .whereType<Map<dynamic, dynamic>>()
          .map((r) => r['text'])
          .whereType<String>()
          .join();
    }
    return '';
  }

  static List<String> _badgeTexts(Object? node) {
    final badges = <Map<String, dynamic>>[];
    _collect(node, 'thumbnailBadgeViewModel', badges);
    final out = <String>[];
    for (final b in badges) {
      final t = b['text'];
      if (t is String && t.isNotEmpty) out.add(t);
    }
    return out;
  }

  static String _firstImageUrl(Object? node) {
    if (node is Map) {
      final sources = node['sources'];
      if (sources is List) {
        for (final s in sources) {
          if (s is Map && s['url'] is String) return s['url'] as String;
        }
      }
      final thumbs = node['thumbnails'];
      if (thumbs is List && thumbs.isNotEmpty) {
        final last = thumbs.last;
        if (last is Map && last['url'] is String) return last['url'] as String;
      }
      for (final v in node.values) {
        final found = _firstImageUrl(v);
        if (found.isNotEmpty) return found;
      }
    } else if (node is List) {
      for (final v in node) {
        final found = _firstImageUrl(v);
        if (found.isNotEmpty) return found;
      }
    }
    return '';
  }

  static String thumbnailFor(String videoId) =>
      'https://i.ytimg.com/vi/$videoId/hqdefault.jpg';

  static final RegExp _playlistId = RegExp(r'^[A-Za-z0-9_-]{2,}$');
  static final RegExp _videoId = RegExp(r'^[A-Za-z0-9_-]{11}$');
  static final RegExp _duration = RegExp(r'^\d{1,2}(:\d{2}){1,2}$');

  /// Parses the channel playlists page (lockupViewModel, or older
  /// gridPlaylistRenderer / playlistRenderer layouts).
  static List<BibleCollegePlaylist> parsePlaylistsHtml(String html) {
    final data = extractInitialData(html);
    if (data == null) return const [];
    final out = <BibleCollegePlaylist>[];
    final seen = <String>{};

    final lockups = <Map<String, dynamic>>[];
    _collect(data, 'lockupViewModel', lockups);
    for (final l in lockups) {
      final type = l['contentType'];
      if (type != 'LOCKUP_CONTENT_TYPE_PLAYLIST' &&
          type != 'LOCKUP_CONTENT_TYPE_PODCAST') {
        continue;
      }
      final id = l['contentId'];
      if (id is! String || !_playlistId.hasMatch(id) || !seen.add(id)) continue;
      final meta = l['metadata'];
      final lockupMeta = meta is Map ? meta['lockupMetadataViewModel'] : null;
      final title = lockupMeta is Map ? _text(lockupMeta['title']).trim() : '';
      if (title.isEmpty) continue;
      final badges = _badgeTexts(l['contentImage']);
      final count = badges.firstWhere(
        (b) => b.contains('개'),
        orElse: () => '',
      );
      out.add(BibleCollegePlaylist(
        id: id,
        title: title,
        videoCountText: count,
        thumbnailUrl: _firstImageUrl(l['contentImage']),
      ));
    }

    for (final key in const ['gridPlaylistRenderer', 'playlistRenderer']) {
      final grids = <Map<String, dynamic>>[];
      _collect(data, key, grids);
      for (final g in grids) {
        final id = g['playlistId'];
        if (id is! String || !_playlistId.hasMatch(id) || !seen.add(id)) {
          continue;
        }
        final title = _text(g['title']).trim();
        if (title.isEmpty) continue;
        final countText = _text(g['videoCountText']).trim();
        final short = _text(g['videoCountShortText']).trim();
        final thumb = _firstImageUrl(g['thumbnailRenderer'] ?? g['thumbnail']);
        out.add(BibleCollegePlaylist(
          id: id,
          title: title,
          videoCountText: countText.isNotEmpty
              ? '동영상 $countText개'
              : (short.isNotEmpty ? '동영상 $short개' : ''),
          thumbnailUrl: thumb,
        ));
      }
    }
    return out;
  }

  /// Parses a playlist page (playlistVideoRenderer, or newer lockupViewModel).
  static List<BibleCollegeVideo> parsePlaylistVideosHtml(
    String html,
    String playlistId,
  ) {
    final data = extractInitialData(html);
    if (data == null) return const [];
    final out = <BibleCollegeVideo>[];
    final seen = <String>{};

    final legacy = <Map<String, dynamic>>[];
    _collect(data, 'playlistVideoRenderer', legacy);
    for (final v in legacy) {
      final id = v['videoId'];
      if (id is! String || !_videoId.hasMatch(id) || !seen.add(id)) continue;
      final title = _text(v['title']).trim();
      if (title.isEmpty) continue;
      out.add(BibleCollegeVideo(
        videoId: id,
        title: title,
        playlistId: playlistId,
        thumbnailUrl: thumbnailFor(id),
        durationText: _text(v['lengthText']).trim(),
      ));
    }

    final lockups = <Map<String, dynamic>>[];
    _collect(data, 'lockupViewModel', lockups);
    for (final l in lockups) {
      if (l['contentType'] != 'LOCKUP_CONTENT_TYPE_VIDEO') continue;
      final id = l['contentId'];
      if (id is! String || !_videoId.hasMatch(id) || !seen.add(id)) continue;
      final meta = l['metadata'];
      final lockupMeta = meta is Map ? meta['lockupMetadataViewModel'] : null;
      final title = lockupMeta is Map ? _text(lockupMeta['title']).trim() : '';
      if (title.isEmpty) continue;
      final duration = _badgeTexts(l['contentImage']).firstWhere(
        (b) => _duration.hasMatch(b),
        orElse: () => '',
      );
      var published = '';
      if (lockupMeta is Map) {
        final parts = <Map<String, dynamic>>[];
        _collectParts(lockupMeta['metadata'], parts);
        for (final part in parts) {
          final t = _text(part['text']).trim();
          if (t.endsWith('전')) published = t;
        }
      }
      out.add(BibleCollegeVideo(
        videoId: id,
        title: title,
        playlistId: playlistId,
        thumbnailUrl: thumbnailFor(id),
        durationText: duration,
        publishedText: published,
      ));
    }
    return out;
  }

  static String _unescapeXml(String s) => s
      .replaceAllMapped(
        RegExp(r'&#x([0-9a-fA-F]+);'),
        (m) => String.fromCharCode(int.parse(m[1]!, radix: 16)),
      )
      .replaceAllMapped(
        RegExp(r'&#(\d+);'),
        (m) => String.fromCharCode(int.parse(m[1]!)),
      )
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');

  /// Parses the public YouTube playlist RSS feed (max 15 entries, no duration).
  static List<BibleCollegeVideo> parsePlaylistRss(
    String xml,
    String playlistId,
  ) {
    final out = <BibleCollegeVideo>[];
    final seen = <String>{};
    final entries = RegExp(r'<entry>([\s\S]*?)</entry>').allMatches(xml);
    for (final e in entries) {
      final body = e[1]!;
      final id =
          RegExp(r'<yt:videoId>([^<]+)</yt:videoId>').firstMatch(body)?[1];
      if (id == null || !_videoId.hasMatch(id) || !seen.add(id)) continue;
      final rawTitle =
          RegExp(r'<title>([\s\S]*?)</title>').firstMatch(body)?[1] ?? '';
      final title = _unescapeXml(rawTitle).trim();
      if (title.isEmpty) continue;
      final published =
          RegExp(r'<published>([^<]+)</published>').firstMatch(body)?[1] ?? '';
      final date = published.length >= 10 ? published.substring(0, 10) : '';
      out.add(BibleCollegeVideo(
        videoId: id,
        title: title,
        playlistId: playlistId,
        thumbnailUrl: thumbnailFor(id),
        publishedText: date,
      ));
    }
    return out;
  }
}

class BibleCollegeLoadException implements Exception {
  const BibleCollegeLoadException(this.message);
  final String message;

  @override
  String toString() => message;
}
