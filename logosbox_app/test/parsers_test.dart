import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:logosbox_app/data/church_api.dart';
import 'package:logosbox_app/data/church_guide_api.dart';
import 'package:logosbox_app/data/models.dart';
import 'package:logosbox_app/data/sermon_topics.dart';
import 'package:logosbox_app/data/video_search_utils.dart';
import 'package:logosbox_app/data/ybs_catalog.dart';

void main() {
  group('VideoSearchUtils & SermonTopics', () {
    test('fold, anchor, and history helpers work cleanly', () {
      expect(VideoSearchUtils.matches('주일 2부 예배 설교', '주일2부예배'), isTrue);
      expect(VideoSearchUtils.anchor('기도 응답'), '도');

      var history = <String>[];
      for (var i = 1; i <= 15; i++) {
        history = VideoSearchUtils.remember(history, '검색어 $i');
      }
      expect(history.length, 12);
      expect(history.first, '검색어 15');

      history = VideoSearchUtils.remember(history, '검색어 10');
      expect(history.first, '검색어 10');
      expect(history.length, 12);
    });

    test('SermonTopics enforces boundary on 기도 and classifies praise', () {
      expect(SermonTopics.labels.length, 19);
      expect(SermonTopics.matches('기도', '금요철야 기도회 설교'), isTrue);
      expect(SermonTopics.matches('기도', '선교하기도 하고'), isFalse);
      expect(SermonTopics.matches('믿음', '믿음으로 승리하자'), isTrue);
      expect(
        SermonTopics.isPraise(
          const VideoItem(
            title: '[주일 2부 예배 찬양] 할렐루야',
            date: '2026-12-01',
            url: 'https://app.yonsei.or.kr/1.mp4',
          ),
        ),
        isTrue,
      );
    });
  });

  group('YbsCatalog', () {
    test('validates official URLs, parses lists, and extracts HLS stream', () {
      expect(YbsCatalog.groups.length, 6);
      expect(YbsCatalog.isOfficialUrl('https://www.ybstv.com/page/subp.html?cd=BS100&mo=_view&seq=42'), isTrue);
      expect(YbsCatalog.isOfficialUrl('http://www.ybstv.com/page/subp.html'), isFalse);
      expect(YbsCatalog.isOfficialUrl('https://evil.example.com/page/subp.html'), isFalse);

      const listHtml = '''
      <html><body>
        <article class="post-tp-17">
          <h3><a href="/page/subp.html?cd=BS101&amp;mo=_view&amp;seq=9001">주일 2부 예배 &amp; 은혜</a></h3>
          <img src="/thumb/a.jpg">
          <span>2026-12-14</span>
        </article>
        <div class="page-nav">
          <a href="?cd=BS101&amp;pg=A&amp;pno=12"><i class="fa-angles-right"></i></a>
        </div>
      </body></html>
      ''';
      final videos = YbsCatalog.parseList(listHtml, 'BS101');
      expect(videos.length, 1);
      expect(videos.first.title, '주일 2부 예배 & 은혜');
      expect(videos.first.thumbnail, 'https://www.ybstv.com/thumb/a.jpg');
      expect(videos.first.date, '2026-12-14');
      expect(YbsCatalog.lastPage(listHtml, 'BS101'), 12);

      const hlsHtml = '''
      <audio></audio>
      <script>
        hls.loadSource('https://cdn.ybstv.com/live/master.m3u8');
        hls.attachMedia(audio);
      </script>
      ''';
      expect(
        YbsCatalog.streamUrl(hlsHtml),
        'https://cdn.ybstv.com/live/master.m3u8',
      );
    });
  });

  group('ChurchApi & ChurchGuideApi offline fixtures', () {
    http.Response jsonOk(Object body) => http.Response.bytes(
          utf8.encode(jsonEncode(body)),
          200,
          headers: const {'content-type': 'application/json; charset=utf-8'},
        );

    test('parses live, home feed, search with anchor fallback, and trends', () async {
      final client = MockClient((req) async {
        final path = req.url.path;
        if (path.endsWith('/liveurl.php')) {
          return jsonOk({
            'liveflag': 'Y',
            'url': 'https://cdn.yonsei.or.kr/live.m3u8',
            'livebr': '주일 예배 실황',
          });
        }
        if (path.endsWith('/tv_home.php')) {
          return jsonOk([
            {
              'key': 'B139',
              'category': '예배',
              'items': [
                {
                  'videos': [
                    {
                      'seq': 701,
                      'title': '주일 2부 예배 말씀',
                      'date': '2026-12-14',
                      'url': 'https://cdn.yonsei.or.kr/v701.mp4',
                      'thumbnail': '/img/701.jpg',
                    },
                  ],
                },
              ],
            },
          ]);
        }
        if (path.endsWith('/tv_list.php')) {
          final sw = req.url.queryParameters['sw'] ?? '';
          if (sw == '주일예배') {
            return http.Response('[]', 200);
          }
          return jsonOk([
            {
              'seq': 801,
              'title': '주일 예배 성령 충만',
              'date': '2026-12-07',
              'url': 'https://cdn.yonsei.or.kr/v801.mp4',
            },
          ]);
        }
        if (path == '/v1/trends') {
          return jsonOk({
            'terms': ['믿음', '기도', 'x', '1234', '회개'],
          });
        }
        return http.Response('Not found', 404);
      });

      final api = ChurchApi(client: client);
      final live = await api.fetchLiveStatus();
      expect(live.open, isTrue);
      expect(live.url, 'https://cdn.yonsei.or.kr/live.m3u8');

      final home = await api.fetchHomeFeed();
      expect(home.sections.length, 1);
      expect(
        home.sections.first.videos.first.thumbnail,
        'https://app.yonsei.or.kr/img/701.jpg',
      );

      final search = await api.searchVideos('주일예배');
      expect(search.length, 1);
      expect(search.first.seq, '801');

      final trends = await api.fetchSearchTrends();
      expect(trends, ['믿음', '기도', '회개']);
    });

    test('parses bulletins, worship schedule, and structured news excerpt', () async {
      final client = MockClient((req) async {
        final uri = req.url.toString();
        if (uri.contains('cd=YN002') && !uri.contains('mo=_view')) {
          return http.Response.bytes(
            utf8.encode('''
            <div onclick="location.href='/page/subp.html?cd=YN002&amp;mo=_view&amp;seq=550'">
              <h5>2026</h5>
              <p class="text-overflo">2026년 12월 13일 교회 주보</p>
              <p class="list-date">2026-12-13</p>
            </div>
            '''),
            200,
          );
        }
        if (uri.contains('worship_list.html')) {
          return http.Response.bytes(
            utf8.encode('''
            <select onchange="myListener(this.value)">
              <option value="1">주일예배</option>
            </select>
            <section id="worship01">
              <div class="worship_list">
                <p class="worship-name">주일 2부 예배</p>
                <p class="worship-time">주일 오전 11:00</p>
                <p class="worship-place">예루살렘성전</p>
              </div>
            </section>
            '''),
            200,
          );
        }
        return http.Response('Not found', 404);
      });

      final guide = ChurchGuideApi(client: client);
      final bulletins = await guide.bulletins(1);
      expect(bulletins.entries.length, 1);
      expect(
        ChurchGuideApi.bulletinHeading(bulletins.entries.first.title),
        '2026년 12월 13일',
      );

      final worship = await guide.worship();
      expect(worship.first.title, '주일예배');
      expect(worship.first.events.first.place, '예루살렘성전');

      const body = '소천 안내\n빈소: 연세장례식장 2호실\n발인: 12월 19일 오전 8시';
      final topic = ChurchGuideApi.newsTopic('부고 안내', body);
      expect(topic, NewsTopic.condolence);
      expect(
        ChurchGuideApi.homeNewsExcerpt('부고 안내', body, topic),
        '빈소 연세장례식장 2호실\n발인 12월 19일 오전 8시',
      );
    });

    test('creates B140 section instead of dropping moved praise when B140 is absent', () async {
      final client = MockClient((req) async {
        if (req.url.path.endsWith('/tv_home.php')) {
          return jsonOk([
            {
              'key': 'B139',
              'category': '예배',
              'items': [
                {
                  'videos': [
                    {
                      'seq': 801,
                      'title': '주일 2부 예배 설교',
                      'date': '2026-12-21',
                      'url': 'https://cdn.yonsei.or.kr/v801.mp4',
                    },
                    {
                      'seq': 802,
                      'title': '[주일 2부 예배 찬양] 할렐루야',
                      'date': '2026-12-21',
                      'url': 'https://cdn.yonsei.or.kr/v802.mp4',
                    },
                  ],
                },
              ],
            },
          ]);
        }
        return http.Response('Not found', 404);
      });

      final api = ChurchApi(client: client);
      final feed = await api.fetchHomeFeed();
      final b139 = feed.sections.singleWhere((s) => s.key == 'B139');
      final b140 = feed.sections.singleWhere((s) => s.key == 'B140');

      expect(b139.videos.map((v) => v.title), ['주일 2부 예배 설교']);
      expect(b140.title, '찬양');
      expect(b140.videos.map((v) => v.title), ['[주일 2부 예배 찬양] 할렐루야']);
    });
  });
}
