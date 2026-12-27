import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/app.dart';
import 'package:logosbox_app/data/bible_college_api.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/screens/bible_college_screen.dart';
import 'package:logosbox_app/screens/bible_college_player_screen.dart';
import 'package:logosbox_app/services/app_state.dart';
import 'package:logosbox_app/services/local_store.dart';
import 'package:logosbox_app/services/playback_controller.dart';
import 'package:logosbox_app/widgets/modern_search_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _page(Object data) =>
    '<html><script nonce="x">var ytInitialData = ${jsonEncode(data)};</script></html>';

Map<String, Object?> _playlistLockup(String id, String title, String count, String type) => {
      'lockupViewModel': {
        'contentId': id,
        'contentType': type,
        'contentImage': {
          'collectionThumbnailViewModel': {
            'primaryThumbnail': {
              'thumbnailViewModel': {
                'image': {
                  'sources': [
                    {'url': 'https://i.ytimg.com/vi/abc12345678/hqdefault.jpg?sqp=x', 'width': 480},
                  ],
                },
                'overlays': [
                  {
                    'thumbnailOverlayBadgeViewModel': {
                      'thumbnailBadges': [
                        {
                          'thumbnailBadgeViewModel': {'text': count},
                        },
                      ],
                    },
                  },
                ],
              },
            },
          },
        },
        'metadata': {
          'lockupMetadataViewModel': {
            'title': {'content': title},
          },
        },
      },
    };

Map<String, Object?> _videoLockup(String id, String title, String duration, String published) => {
      'lockupViewModel': {
        'contentId': id,
        'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
        'contentImage': {
          'thumbnailViewModel': {
            'overlays': [
              {
                'thumbnailBottomOverlayViewModel': {
                  'badges': [
                    {
                      'thumbnailBadgeViewModel': {'text': duration},
                    },
                  ],
                },
              },
            ],
          },
        },
        'metadata': {
          'lockupMetadataViewModel': {
            'title': {'content': title},
            'metadata': {
              'contentMetadataViewModel': {
                'metadataRows': [
                  {
                    'metadataParts': [
                      {
                        'text': {'content': 'NOKEAD'},
                      },
                    ],
                  },
                  {
                    'metadataParts': [
                      {
                        'text': {'content': '1.5천'},
                      },
                      {
                        'text': {'content': published},
                      },
                    ],
                  },
                ],
              },
            },
          },
        },
      },
    };

const _rss = '''<?xml version="1.0" encoding="UTF-8"?>
<feed xmlns:yt="http://www.youtube.com/xml/schemas/2015" xmlns:media="http://search.yahoo.com/mrss/" xmlns="http://www.w3.org/2005/Atom">
 <title>2027 복음의 이해(마가복음 통독)</title>
 <entry>
  <yt:videoId>7N3-SYp2O88</yt:videoId>
  <title>복음의 이해 &amp; 서론</title>
  <published>2026-12-08T09:55:08+00:00</published>
 </entry>
 <entry>
  <yt:videoId>6w5bG1hYjRg</yt:videoId>
  <title>복음의 이해 (마가복음 1장)</title>
  <published>2026-12-08T10:00:17+00:00</published>
 </entry>
</feed>''';

final _playlistsHtml = _page({
  'contents': [
    _playlistLockup('PLNXuorg4gUD8', '2027 복음의 이해(마가복음 통독)', '동영상 17개', 'LOCKUP_CONTENT_TYPE_PLAYLIST'),
    _playlistLockup('PLKL8yXIYqFXwd_Os5IRPihi9R8i20TkAe', '2025 연세성경학교(봄) 주제편1', '에피소드 12개', 'LOCKUP_CONTENT_TYPE_PODCAST'),
    _playlistLockup('PLNXuorg4gUD8', '중복', '동영상 1개', 'LOCKUP_CONTENT_TYPE_PLAYLIST'),
    {
      'lockupViewModel': {
        'contentId': '7N3-SYp2O88',
        'contentType': 'LOCKUP_CONTENT_TYPE_VIDEO',
        'metadata': {
          'lockupMetadataViewModel': {
            'title': {'content': '단일 영상'},
          },
        },
      },
    },
  ],
});

final _videosHtml = _page({
  'contents': [
    _videoLockup('7N3-SYp2O88', '복음의 이해 (마가복음 서론)', '53:35', '2주 전'),
    _videoLockup('6w5bG1hYjRg', '복음의 이해 (마가복음 1장)', '1:03:43', '2주 전'),
    _videoLockup('Ubv7bflodHo', '로마서 소개 강의', '54:40', '3주 전'),
  ],
});

const _legacyVideosHtml = '''<script>var ytInitialData = {"a":[{"playlistVideoRenderer":{"videoId":"7N3-SYp2O88","title":{"runs":[{"text":"옛 형식 "},{"text":"강의"}]},"lengthText":{"simpleText":"12:34"}}}]};</script>''';

const _legacyPlaylistsHtml = '''<script>var ytInitialData = {"a":[{"gridPlaylistRenderer":{"playlistId":"PLaxEQMN_PFOk","title":{"simpleText":"2026 신앙의 이해"},"videoCountText":{"runs":[{"text":"6"}]},"thumbnail":{"thumbnails":[{"url":"https://i.ytimg.com/vi/WOXjn5bCwvE/hqdefault.jpg"}]}}}]};</script>''';

/// Offline client: serves fixtures; [failVideos] simulates offline video loads.
MockClient _client({bool failPlaylists = false, bool failPage = false, bool failRss = false}) {
  return MockClient((req) async {
    final url = req.url.toString();
    if (url.contains('/playlists')) {
      if (failPlaylists) return http.Response('blocked', 503);
      return http.Response.bytes(utf8.encode(_playlistsHtml), 200);
    }
    if (url.contains('/playlist?list=')) {
      if (failPage) return http.Response('blocked', 503);
      return http.Response.bytes(utf8.encode(_videosHtml), 200);
    }
    if (url.contains('feeds/videos.xml')) {
      if (failRss) return http.Response('blocked', 503);
      return http.Response.bytes(utf8.encode(_rss), 200);
    }
    return http.Response('[]', 200);
  });
}

Future<AppState> _state() async {
  SharedPreferences.setMockInitialValues({'logoson.phone_options_imported_v1': true});
  final store = await LocalStore.open();
  final client = MockClient((req) async => http.Response('[]', 200));
  return AppState(
    store: store,
    api: ChurchApi(client: client),
    guideApi: ChurchGuideApi(client: client),
    playback: PlaybackController(store: store, enableVideoPlugin: false),
  );
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 60));
  }
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(412 * 3, 915 * 3);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void _expectTabsVisible() {
  expect(find.byType(NavigationBar), findsOneWidget);
  for (final label in ['홈', '라이브', '보관함', '더보기']) {
    expect(find.descendant(of: find.byType(NavigationBar), matching: find.text(label)), findsOneWidget);
  }
}

Future<void> _pumpScreen(
  WidgetTester tester,
  BibleCollegeApi api,
  List<Uri> opened,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: BibleCollegeScreen(
          api: api,
          openUrl: (uri) async {
            opened.add(uri);
            return true;
          },
        ),
      ),
    ),
  );
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.196 성경대학 parsers', () {
    test('parses channel playlists (lockup playlist + podcast), dedupes, skips videos', () {
      final list = BibleCollegeApi.parsePlaylistsHtml(_playlistsHtml);
      expect(list.map((p) => p.id).toList(), ['PLNXuorg4gUD8', 'PLKL8yXIYqFXwd_Os5IRPihi9R8i20TkAe']);
      expect(list[0].title, '2027 복음의 이해(마가복음 통독)');
      expect(list[0].videoCountText, '동영상 17개');
      expect(list[1].videoCountText, '에피소드 12개');
      expect(list[0].thumbnailUrl, startsWith('https://i.ytimg.com/vi/'));
      expect(list[0].playlistUrl, 'https://www.youtube.com/playlist?list=PLNXuorg4gUD8');
    });

    test('parses legacy gridPlaylistRenderer playlists', () {
      final list = BibleCollegeApi.parsePlaylistsHtml(_legacyPlaylistsHtml);
      expect(list, hasLength(1));
      expect(list.single.title, '2026 신앙의 이해');
      expect(list.single.videoCountText, '동영상 6개');
    });

    test('parses playlist page lockup videos with duration and published text', () {
      final videos = BibleCollegeApi.parsePlaylistVideosHtml(_videosHtml, 'PLNXuorg4gUD8');
      expect(videos, hasLength(3));
      expect(videos[0].videoId, '7N3-SYp2O88');
      expect(videos[0].title, '복음의 이해 (마가복음 서론)');
      expect(videos[0].durationText, '53:35');
      expect(videos[0].publishedText, '2주 전');
      expect(videos[1].durationText, '1:03:43');
      expect(videos[0].thumbnailUrl, 'https://i.ytimg.com/vi/7N3-SYp2O88/hqdefault.jpg');
      expect(videos[0].watchUrl, 'https://www.youtube.com/watch?v=7N3-SYp2O88&list=PLNXuorg4gUD8');
    });

    test('parses legacy playlistVideoRenderer videos', () {
      final videos = BibleCollegeApi.parsePlaylistVideosHtml(_legacyVideosHtml, 'PLX');
      expect(videos, hasLength(1));
      expect(videos.single.title, '옛 형식 강의');
      expect(videos.single.durationText, '12:34');
    });

    test('parses RSS fallback and unescapes titles', () {
      final videos = BibleCollegeApi.parsePlaylistRss(_rss, 'PLNXuorg4gUD8');
      expect(videos, hasLength(2));
      expect(videos[0].title, '복음의 이해 & 서론');
      expect(videos[0].publishedText, '2026-12-08');
      expect(videos[1].videoId, '6w5bG1hYjRg');
    });

    test('garbage input parses to empty lists', () {
      expect(BibleCollegeApi.parsePlaylistsHtml('<html></html>'), isEmpty);
      expect(BibleCollegeApi.parsePlaylistVideosHtml('var ytInitialData = {bad', 'x'), isEmpty);
      expect(BibleCollegeApi.parsePlaylistRss('<feed/>', 'x'), isEmpty);
    });

    test('fetch falls back to built-in catalog and RSS when blocked', () async {
      final api = BibleCollegeApi(client: _client(failPlaylists: true, failPage: true));
      final playlists = await api.fetchPlaylists();
      expect(playlists, hasLength(BibleCollegeApi.fallbackPlaylists.length));
      expect(playlists.length, greaterThanOrEqualTo(21));
      expect(playlists.any((p) => p.title.contains('365 평신도성경대학')), isTrue);
      final videos = await api.fetchPlaylistVideos('PLNXuorg4gUD8');
      expect(videos, hasLength(2));
      expect(videos.first.videoId, '7N3-SYp2O88');
    });

    test('fetch throws when page and RSS both fail', () async {
      final api = BibleCollegeApi(client: _client(failPage: true, failRss: true));
      await expectLater(
        api.fetchPlaylistVideos('PLNXuorg4gUD8'),
        throwsA(isA<BibleCollegeLoadException>()),
      );
    });

    test('live fetch uses parsed playlists and page videos', () async {
      final api = BibleCollegeApi(client: _client());
      expect((await api.fetchPlaylists()).length, 2);
      expect((await api.fetchPlaylistVideos('PLNXuorg4gUD8')).length, 3);
    });
  });

  group('5.26.196 성경대학 screen', () {
    testWidgets('shows header, subtitle, 전체 + playlist chips and playlist cards', (tester) async {
      _phone(tester);
      final opened = <Uri>[];
      await _pumpScreen(tester, BibleCollegeApi(client: _client()), opened);
      expect(find.text('성경대학'), findsOneWidget);
      expect(find.text('성경 공부 · 강좌'), findsOneWidget);
      expect(find.byType(ModernSearchBar), findsOneWidget);
      expect(tester.getSize(find.byKey(const ValueKey('bible-college-chips'))).height, 48);
      expect(find.byKey(const ValueKey('bible-college-chip-all')), findsOneWidget);
      expect(find.text('전체'), findsOneWidget);
      expect(find.byKey(const ValueKey('bible-college-chip-PLNXuorg4gUD8')), findsOneWidget);
      expect(find.text('재생목록 2개'), findsOneWidget);
      expect(find.text('재생목록 보기'), findsNWidgets(2));
      expect(find.text('동영상 17개'), findsOneWidget);
    });

    testWidgets('selecting a playlist chip or card shows its lectures; tap opens YouTube watch URL', (tester) async {
      _phone(tester);
      final opened = <Uri>[];
      await _pumpScreen(tester, BibleCollegeApi(client: _client()), opened);

      await tester.tap(find.byKey(const ValueKey('bible-college-chip-PLNXuorg4gUD8')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('bible-college-playlists')), findsNothing);
      expect(find.text('복음의 이해 (마가복음 서론)'), findsOneWidget);
      expect(find.text('1강'), findsOneWidget);
      expect(find.text('53:35'), findsOneWidget);
      expect(find.text('2027 복음의 이해(마가복음 통독) · 3강'), findsOneWidget);

      await tester.tap(find.text('복음의 이해 (마가복음 1장)'));
      await _settle(tester);
      // 5.26.198: lecture tap plays inside LogosON instead of launching YouTube.
      expect(find.byType(BibleCollegePlayerScreen), findsOneWidget);
      expect(opened, isEmpty);
      await tester.binding.handlePopRoute();
      await _settle(tester);

      await tester.tap(find.byKey(const ValueKey('bible-college-open-playlist')));
      await _settle(tester);
      expect(opened.last.toString(), 'https://www.youtube.com/playlist?list=PLNXuorg4gUD8');

      // Search filters lectures inside the selected playlist.
      await tester.enterText(
        find.descendant(of: find.byType(ModernSearchBar), matching: find.byType(TextField)),
        '로마서',
      );
      await _settle(tester);
      expect(find.text('로마서 소개 강의'), findsOneWidget);
      expect(find.text('복음의 이해 (마가복음 서론)'), findsNothing);
      expect(find.text('3강'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('bible-college-chip-all')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('bible-college-playlists')), findsOneWidget);

      // Search filters playlists in 전체.
      await tester.enterText(
        find.descendant(of: find.byType(ModernSearchBar), matching: find.byType(TextField)),
        '연세성경학교',
      );
      await _settle(tester);
      expect(find.text('검색 결과 1건'), findsOneWidget);
      expect(find.text('2025 연세성경학교(봄) 주제편1'), findsWidgets);

      // Card tap opens that playlist in-screen.
      await tester.tap(find.text('재생목록 보기'));
      await _settle(tester);
      expect(find.byKey(const ValueKey('bible-college-videos-PLKL8yXIYqFXwd_Os5IRPihi9R8i20TkAe')), findsOneWidget);
    });

    testWidgets('video load failure shows retry', (tester) async {
      _phone(tester);
      final opened = <Uri>[];
      await _pumpScreen(tester, BibleCollegeApi(client: _client(failPage: true, failRss: true)), opened);
      await tester.tap(find.byKey(const ValueKey('bible-college-chip-PLNXuorg4gUD8')));
      await _settle(tester);
      expect(find.byKey(const ValueKey('bible-college-retry')), findsOneWidget);
      expect(find.text('다시 시도'), findsOneWidget);
    });
  });

  group('5.26.196 entry points separated from 예배', () {
    testWidgets('home quick menu and 더보기 include 성경대학; bottom 4 tabs stay', (tester) async {
      _phone(tester);
      final state = await _state();
      addTearDown(state.dispose);
      await tester.pumpWidget(LogosBoxApp(appState: state));
      await _settle(tester);
      _expectTabsVisible();

      final homeChip = find.text('성경대학');
      expect(homeChip, findsWidgets);
      await tester.ensureVisible(homeChip.first);
      await tester.tap(homeChip.first);
      await _settle(tester);
      expect(find.byType(BibleCollegeScreen), findsOneWidget);
      expect(find.text('성경 공부 · 강좌'), findsOneWidget);
      _expectTabsVisible();
      expect(find.byType(BibleCollegeScreen), findsOneWidget);

      await tester.binding.handlePopRoute();
      await _settle(tester);
      expect(find.byType(BibleCollegeScreen), findsNothing);
      _expectTabsVisible();

      await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('더보기')));
      await _settle(tester);
      await tester.tap(find.byKey(const ValueKey('more-video-categories')));
      await _settle(tester);
      final moreRow = find.descendant(
        of: find.byKey(const ValueKey('more-video-categories-sheet')),
        matching: find.text('성경대학'),
      );
      expect(moreRow, findsOneWidget);
      await tester.tap(moreRow);
      await _settle(tester);
      expect(find.byType(BibleCollegeScreen), findsOneWidget);
      _expectTabsVisible();
    });
  });
}
