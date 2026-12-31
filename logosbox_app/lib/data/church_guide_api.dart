import 'dart:collection';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';
import 'video_search_utils.dart';
import 'ybs_catalog.dart';

class ChurchGuideApi {
  ChurchGuideApi({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;
  final LinkedHashMap<String, String> _htmlCache = LinkedHashMap();

  static const String _church = 'https://app.yonsei.or.kr';
  static const String _website = 'https://www.yonsei.or.kr';
  static const String _bulletins = '$_church/page/subp.html?cd=YN002';
  static const String _worship = '$_church/worship/worship_list.html';
  static const String newsBase = '$_website/mc/page/subp.html?cd=YNO02';
  static const int _htmlLimit = 1024 * 1024;
  static const int _htmlCacheMax = 60;

  static final RegExp _bulletinLink = RegExp(
    r'''<div\b[^>]*\bonclick\s*=\s*"location\.href='/page/subp\.html\?cd=YN002(?:&amp;|&)mo=_view(?:&amp;|&)seq=([0-9]+)[^']*'[^>]*>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _year =
      RegExp(r'<h5\b[^>]*>(.*?)</h5>', caseSensitive: false, dotAll: true);
  static final RegExp _bulletinTitleDate =
      RegExp(r'^(\d{4}년\s*\d{1,2}월\s*\d{1,2}일)\s*교회\s*주보$');
  static final RegExp _titleTag = _tagged('p', 'text-overflo');
  static final RegExp _dateTag = _tagged('p', 'list-date');
  static final RegExp _pageLink = RegExp(
    r'''href\s*=\s*['"]\?pno=([0-9]{1,6})(?:&amp;|&)cd=YN002\b''',
    caseSensitive: false,
  );
  static final RegExp _newsLink = RegExp(
    r'''href\s*=\s*['"](/mc/page/subp\.html\?cd=YNO02(?:&amp;|&)mo=_view(?:&amp;|&)seq=([0-9]{1,12})(?:&amp;|&)pno=[0-9]{1,6})['"][^>]*>(.*?)</a>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _newsDate = RegExp(r'\b[0-9]{4}-[0-9]{2}-[0-9]{2}\b');
  static final RegExp _newsPageLink = RegExp(
    r'''href\s*=\s*['"]\?pno=([0-9]{1,6})(?:&amp;|&)cd=YNO02\b''',
    caseSensitive: false,
  );
  static final RegExp _article =
      RegExp(r'<article\b[^>]*>(.*?)</article>', caseSensitive: false, dotAll: true);
  static final RegExp _articleLink = RegExp(
    r'''href\s*=\s*['"](?:\.\./page/|/mc/page/)subp\.html\?cd=([0-9]+r[0-9]+)(?:&amp;|&)mo=_view(?:&amp;|&)seq=([0-9]{1,12})['"]''',
    caseSensitive: false,
  );
  static final RegExp _articleTitle = _tagged('h5', 'news-tit');
  static final RegExp _articleDate = _tagged('p', 'date');
  static final RegExp _articleDateParts =
      RegExp(r'([0-9]{4})년\s*([0-9]{1,2})월\s*([0-9]{1,2})일');
  static final RegExp _articleBody = RegExp(
    r'''<div\b[^>]*\bid\s*=\s*['"]news-ct['"][^>]*>''',
    caseSensitive: false,
  );
  static final RegExp _bulletinBody = RegExp(
    r'''<div\b[^>]*\bid=['"]contents-a['"][^>]*>''',
    caseSensitive: false,
  );
  static final RegExp _newsBody = RegExp(
    r'''<div\b[^>]*\bclass\s*=\s*['"][^'"]*\bsub-content\b[^'"]*['"][^>]*>''',
    caseSensitive: false,
  );
  static final RegExp _div = RegExp(r'<(/?)div\b[^>]*>', caseSensitive: false);
  static final RegExp _articleImage = RegExp(
    r'''<img\b[^>]*\bsrc\s*=\s*['"]([^'"]+)['"][^>]*>''',
    caseSensitive: false,
  );
  static final RegExp _worshipSelector = RegExp(
    r'<select\b[^>]*\bmyListener\s*\([^>]*>(.*?)</select>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _option = RegExp(
    r'''<option\b[^>]*\bvalue\s*=\s*['"]([0-9]+)['"][^>]*>(.*?)</option>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _worshipSection = RegExp(
    r'''<section\b[^>]*\bid\s*=\s*['"]worship0?([0-9]+)['"][^>]*>(.*?)</section>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _worshipEvent = _tagged('div', 'worship_list');
  static final RegExp _worshipName = _tagged('p', 'worship-name');
  static final RegExp _worshipTime = _tagged('p', 'worship-time');
  static final RegExp _worshipPlace = _tagged('p', 'worship-place');
  static final RegExp _newsPreviewField = RegExp(
    r'^[ \t]*(빈소|발인|(?:예식[ \t]*)?일시|(?:예식[ \t]*)?장소)[ \t]*[:：][ \t]*([^\r\n]+)',
    multiLine: true,
  );

  static RegExp _tagged(String tag, String className) {
    return RegExp(
      '''<$tag\\b[^>]*\\bclass\\s*=\\s*['"][^'"]*\\b$className\\b[^'"]*['"][^>]*>(.*?)</$tag>''',
      caseSensitive: false,
      dotAll: true,
    );
  }

  Future<GuidePage> bulletins(int page) async {
    final html = await _readHtml('$_bulletins&pno=$page');
    final issues = <GuideEntry>[];
    final matches = _bulletinLink.allMatches(html).toList(growable: false);
    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      final id = m.group(1) ?? '';
      final start = m.end;
      final end = i + 1 < matches.length
          ? matches[i + 1].start
          : (start + 3500).clamp(start, html.length);
      final card = html.substring(start, end);
      var title = _field(_titleTag, card);
      if (title.isNotEmpty) {
        final year = _field(_year, card);
        if (year.isNotEmpty && !title.startsWith(year)) {
          title = '$year $title';
        }
        issues.add(
          GuideEntry(
            id: id,
            title: title,
            date: _field(_dateTag, card),
            url: _issueUrl(id),
          ),
        );
      }
    }
    if (issues.isEmpty && page == 1) {
      throw const ApiException('주보 목록을 불러오지 못했어요');
    }
    return GuidePage(entries: issues, hasMore: _hasNextPage(_pageLink, html, page));
  }

  Future<GuidePage> news(int page) async {
    final html = await _readHtml('$newsBase&pno=$page');
    final entries = <GuideEntry>[];
    final matches = _newsLink.allMatches(html).toList(growable: false);
    for (var i = 0; i < matches.length; i++) {
      final m = matches[i];
      final path = (m.group(1) ?? '').replaceAll('&amp;', '&');
      final id = m.group(2) ?? '';
      final title = plainText(m.group(3) ?? '').trim();
      final start = m.end;
      final end = i + 1 < matches.length ? matches[i + 1].start : html.length;
      final windowEnd = (start + 400).clamp(start, end);
      final date = _newsDate.firstMatch(html.substring(start, windowEnd))?.group(0) ?? '';
      if (title.isNotEmpty) {
        entries.add(
          GuideEntry(
            id: id,
            title: title,
            date: date,
            url: '$_website$path',
          ),
        );
      }
    }
    if (entries.isEmpty &&
        page == 1 &&
        !html.contains('등록된 게시물이 없습니다')) {
      throw const ApiException('교우소식 목록을 불러오지 못했어요');
    }
    return GuidePage(
      entries: entries,
      hasMore: _hasNextPage(_newsPageLink, html, page),
    );
  }

  Future<GuidePage> newspaper(NewspaperSection section, int page) async {
    final html = await _readHtml('${section.url}&pno=$page');
    final entries = <GuideEntry>[];
    for (final article in _article.allMatches(html)) {
      final row = article.group(1) ?? '';
      final link = _articleLink.firstMatch(row);
      if (link == null || link.group(1) != section.code) continue;
      final title = _field(_articleTitle, row);
      if (title.isEmpty) continue;
      final dateMatch = _articleDateParts.firstMatch(_field(_articleDate, row));
      final published = dateMatch == null
          ? ''
          : '${dateMatch.group(1)}-${dateMatch.group(2)!.padLeft(2, '0')}-${dateMatch.group(3)!.padLeft(2, '0')}';
      final id = link.group(2) ?? '';
      entries.add(
        GuideEntry(
          id: id,
          title: title,
          date: published,
          url: '${section.url}&mo=_view&seq=$id',
        ),
      );
    }
    if (entries.isEmpty && !html.contains('등록된 게시물이 없습니다')) {
      throw const ApiException('연세뉴스 목록을 불러오지 못했어요');
    }
    final pagesPattern = RegExp(
      '''href\\s*=\\s*['"]\\?pno=([0-9]{1,6})(?:&amp;|&)cd=${RegExp.escape(section.code)}\\b''',
      caseSensitive: false,
    );
    return GuidePage(
      entries: entries,
      hasMore: _hasNextPage(pagesPattern, html, page),
    );
  }

  Future<List<GuideEntry>> recentNewspaper(int limit) async {
    final articles = <GuideEntry>[];
    Object? lastError;
    for (final section in NewspaperSection.values) {
      try {
        final page = await newspaper(section, 1);
        articles.addAll(page.entries);
      } catch (e) {
        lastError = e;
      }
    }
    if (articles.isEmpty && lastError != null) {
      throw lastError;
    }
    articles.sort((a, b) {
      final cmp = b.date.compareTo(a.date);
      if (cmp != 0) return cmp;
      final idA = int.tryParse(a.id) ?? 0;
      final idB = int.tryParse(b.id) ?? 0;
      return idB.compareTo(idA);
    });
    final latest = <GuideEntry>[];
    final seenIds = <String>{};
    for (final entry in articles) {
      if (latest.length >= limit) break;
      if (seenIds.add(entry.id)) latest.add(entry);
    }
    return latest;
  }

  Future<String> issue(String id) async {
    return _bodyText(await _readHtml(_issueUrl(id)), _bulletinBody);
  }

  Future<List<ArticlePiece>> newsPieces(String id) async {
    if (!RegExp(r'^[0-9]{1,12}$').hasMatch(id)) {
      throw const FormatException('잘못된 교우소식 번호');
    }
    return _articlePieces(await _readHtml('$newsBase&mo=_view&seq=$id'), _newsBody);
  }

  Future<String> newsBody(String id) async {
    if (!RegExp(r'^[0-9]{1,12}$').hasMatch(id)) {
      throw const FormatException('잘못된 교우소식 번호');
    }
    return newsDisplayBody(
      _bodyText(await _readHtml('$newsBase&mo=_view&seq=$id'), _newsBody),
    );
  }

  Future<List<ArticlePiece>> newspaperPieces(String url) async {
    if (!url.startsWith('https://news.yonsei.or.kr/')) {
      throw const FormatException('잘못된 연세뉴스 주소');
    }
    return _articlePieces(await _readHtml(url), _articleBody);
  }

  Future<String> newspaperExcerpt(GuideEntry article) async {
    final html = await _readHtml(article.url);
    final body = _bodyText(html, _articleBody).replaceAll('\uFFFC', '').trim();
    final prose = body.replaceFirst(
      RegExp(r'^<\s*사진\s*설명\s*>[^\r\n]*(?:\r?\n\s*)?'),
      '',
    );
    return newsExcerpt(article.title, prose.isEmpty ? body : prose);
  }

  Future<List<WorshipGroup>> worship() async {
    final html = await _readHtml(_worship);
    final selector = _worshipSelector.firstMatch(html);
    if (selector == null) {
      throw const ApiException('예배 안내 분류를 찾을 수 없어요');
    }
    final groups = <WorshipGroup>[];
    final sections = _worshipSection.allMatches(html).toList(growable: false);
    for (final choice in _option.allMatches(selector.group(1) ?? '')) {
      final sectionId = choice.group(1) ?? '';
      for (final sec in sections) {
        if (sec.group(1) != sectionId) continue;
        final events = <WorshipEvent>[];
        for (final row in _worshipEvent.allMatches(sec.group(2) ?? '')) {
          final rowHtml = row.group(1) ?? '';
          final name = _field(_worshipName, rowHtml);
          final time = _field(_worshipTime, rowHtml);
          final place = _field(_worshipPlace, rowHtml);
          if (time.isNotEmpty || place.isNotEmpty) {
            events.add(WorshipEvent(name: name, time: time, place: place));
          }
        }
        if (events.isNotEmpty) {
          groups.add(
            WorshipGroup(
              title: plainText(choice.group(2) ?? '').trim(),
              events: events,
            ),
          );
        }
        break;
      }
    }
    if (groups.isEmpty) {
      throw const ApiException('예배 시간표를 불러오지 못했어요');
    }
    return groups;
  }

  static String bulletinIssueDate(String title) {
    final m =
        _bulletinTitleDate.firstMatch(title.replaceAll('\u00a0', ' ').trim());
    if (m == null) return '';
    return (m.group(1) ?? '').replaceAll(RegExp(r'\s+'), ' ');
  }

  static String bulletinHeading(String title) {
    final date = bulletinIssueDate(title);
    return date.isEmpty ? title : date;
  }

  static final RegExp _bulletinUploadedIso =
      RegExp(r'^(\d{4})-(\d{1,2})-(\d{1,2})$');
  static final RegExp _bulletinSentenceEnd = RegExp(
    r'(?:(?:다|요|서)\.|[?!」]|\)\.|(?:다|요)\([^)]+\))\s*$',
  );
  static final RegExp _hangulChar = RegExp(r'[가-힣ㄱ-ㅎㅏ-ㅣ]');
  static final RegExp _tokenOrSpace = RegExp(r'\s+|\S+');

  /// 5.26.223: format bulletin upload date `YYYY-MM-DD` as `M월 D일 올림`.
  static String bulletinUploadedLabel(String rawDate) {
    final trimmed = rawDate.trim();
    final m = _bulletinUploadedIso.firstMatch(trimmed);
    if (m == null) return trimmed;
    final month = int.tryParse(m.group(2) ?? '');
    final day = int.tryParse(m.group(3) ?? '');
    if (month == null || day == null) return trimmed;
    return '$month월 $day일 올림';
  }

  /// 5.26.223 (정정안): preserve original line breaks from church bulletin HTML,
  /// starting a new paragraph after blank lines or sentence-ending lines
  /// (`다.` `요.` `?` `!` `」` ` ).`).
  static List<String> bulletinParagraphs(String body) {
    final normalized = body.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    final paragraphs = <String>[];
    final current = <String>[];
    void flush() {
      if (current.isEmpty) return;
      paragraphs.add(current.join('\n'));
      current.clear();
    }
    for (final rawLine in normalized.split('\n')) {
      final line = rawLine.trimRight();
      if (line.trim().isEmpty) {
        flush();
        continue;
      }
      current.add(line);
      if (_bulletinSentenceEnd.hasMatch(line)) {
        flush();
      }
    }
    flush();
    return paragraphs;
  }

  /// 5.26.223: insert U+2060 word joiners inside Hangul words so Flutter wraps
  /// at spaces instead of breaking Korean words mid-word.
  static String insertWordJoiners(String text) {
    if (text.isEmpty) return text;
    final out = StringBuffer();
    for (final m in _tokenOrSpace.allMatches(text)) {
      final token = m.group(0)!;
      if (token.trim().isEmpty || !_hangulChar.hasMatch(token)) {
        out.write(token);
        continue;
      }
      final chars = token.runes
          .map((r) => String.fromCharCode(r))
          .toList(growable: false);
      if (chars.length <= 1) {
        out.write(token);
      } else {
        out.write(chars.join('\u2060'));
      }
    }
    return out.toString();
  }

  static String stripWordJoiners(String text) => text.replaceAll('\u2060', '');

  /// 5.26.206: drop the repeated list prefix `94. [결혼 장례]` from 교우소식 titles.
  static String newsDisplayTitle(String title) {
    var out = VideoSearchUtils.clean(title);
    out = out.replaceFirst(RegExp(r'^[0-9]{1,6}\s*\.\s*'), '');
    out = out.replaceFirst(RegExp(r'^\[\s*(?:결혼\s*장례|장례|부고|소천|결혼|출산|경조사|교우소식)\s*\]\s*'), '');
    out = out.replaceFirst(RegExp(r'^[0-9]{1,6}\s*\.\s*'), '');
    return out.trim();
  }

  /// 5.26.206: classify a 교우소식 list row (title only, prefix removed).
  static NewsTopic newsListTopic(String title) {
    final clean = newsDisplayTitle(title);
    final base = newsTopic(clean, '');
    if (base != NewsTopic.other && base != NewsTopic.business) return base;
    if (RegExp(r'군\s*과\s*.+양|양\s*과\s*.+군|화촉').hasMatch(clean)) {
      return NewsTopic.wedding;
    }
    if (RegExp(r'친부|친모|시부|시모|남편|아내|부인|장모|장인|빙부|빙모|조모|조부|별세|소천|천국환송').hasMatch(clean)) {
      return NewsTopic.condolence;
    }
    return NewsTopic.other;
  }

  static String newsTopicLabel(NewsTopic topic) => switch (topic) {
        NewsTopic.condolence => '장례',
        NewsTopic.wedding => '결혼',
        NewsTopic.birth => '출산',
        _ => '기타',
      };

  static String newsDisplayBody(String body) =>
      body.replaceAllMapped(RegExp(r'\*\*([^*\r\n]+)\*\*'), (m) => m.group(1) ?? '');

  static NewsTopic newsTopic(String title, String body) {
    final patterns = <(NewsTopic, RegExp)>[
      (NewsTopic.condolence, RegExp(r'조의|부고|소천|별세|장례|빈소\s*[:：]|발인\s*[:：]|고인\s*[:：]')),
      (NewsTopic.wedding, RegExp(r'결혼|혼례|혼인|웨딩|혼주\s*[:：]')),
      (NewsTopic.birth, RegExp(r'출산|득남|득녀|순산')),
      (NewsTopic.business, RegExp(r'개업|창업|개점|이전\s*감사\s*예배')),
    ];
    for (final (topic, reg) in patterns) {
      if (reg.hasMatch(title)) return topic;
    }
    final opening = body.length > 320 ? body.substring(0, 320) : body;
    for (final (topic, reg) in patterns) {
      if (reg.hasMatch(opening)) return topic;
    }
    return NewsTopic.other;
  }

  static String homeNewsExcerpt(String title, String body, NewsTopic topic) {
    final condolence = topic == NewsTopic.condolence;
    if (!condolence && topic != NewsTopic.wedding) {
      return newsExcerpt(title, body);
    }
    var first = '';
    var second = '';
    for (final m in _newsPreviewField.allMatches(newsDisplayBody(body))) {
      final label = m.group(1) ?? '';
      final value = (m.group(2) ?? '').trim();
      if (value.isEmpty) continue;
      if (first.isEmpty && (condolence ? label == '빈소' : label.endsWith('일시'))) {
        first = '$label $value';
      }
      if (second.isEmpty &&
          (condolence ? label == '발인' : label.endsWith('장소'))) {
        second = '$label $value';
      }
      if (first.isNotEmpty && second.isNotEmpty) break;
    }
    if (first.isEmpty && second.isEmpty) return newsExcerpt(title, body);
    if (first.isEmpty) return second;
    if (second.isEmpty) return first;
    return '$first\n$second';
  }

  static String newsExcerpt(String title, String body) {
    final lines = body.split('\n');
    final first = newsDisplayTitle(lines.first);
    final cleanTitle = newsDisplayTitle(title);
    final heading = cleanTitle.replaceFirst(RegExp(r'^\d+\.\s*'), '');
    var targetBody = body;
    if (first == cleanTitle || first == heading) {
      targetBody = lines.length > 1 ? lines.sublist(1).join('\n') : '';
    }
    final excerpt = newsDisplayTitle(newsDisplayBody(targetBody));
    final runes = excerpt.runes.toList(growable: false);
    if (runes.length <= 120) return excerpt;
    return '${String.fromCharCodes(runes.take(120)).trim()}…';
  }

  bool _hasNextPage(RegExp pattern, String html, int page) {
    for (final m in pattern.allMatches(html)) {
      final num = int.tryParse(m.group(1) ?? '') ?? 0;
      if (num > page) return true;
    }
    return false;
  }

  String _issueUrl(String id) {
    if (!RegExp(r'^[0-9]{1,12}$').hasMatch(id)) {
      throw const FormatException('잘못된 주보 번호');
    }
    return '$_bulletins&mo=_view&seq=$id';
  }

  List<ArticlePiece> _articlePieces(String html, RegExp container) {
    final raw = _innerHtml(html, container);
    final pieces = <ArticlePiece>[];
    var cursor = 0;
    for (final img in _articleImage.allMatches(raw)) {
      _addArticleText(pieces, raw.substring(cursor, img.start));
      final url = _churchImage(img.group(1) ?? '');
      if (url.isNotEmpty) pieces.add(ArticlePiece(imageUrl: url));
      cursor = img.end;
    }
    _addArticleText(pieces, raw.substring(cursor));
    return pieces;
  }

  void _addArticleText(List<ArticlePiece> pieces, String html) {
    var text = plainText(html)
        .replaceAll('\u00a0', ' ')
        .replaceAll(RegExp(r'^[ \t]+$', multiLine: true), '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
    text = newsDisplayBody(text).replaceAll('\uFFFC', '').trim();
    if (text.isNotEmpty) pieces.add(ArticlePiece(text: text));
  }

  String _churchImage(String src) {
    final url = PosterUrls.absolute(src);
    if (url.isEmpty) return '';
    final uri = Uri.tryParse(url);
    if (uri == null || !uri.host.toLowerCase().endsWith('yonsei.or.kr')) {
      return '';
    }
    final lower = url.toLowerCase();
    if (!lower.contains('.jpg') &&
        !lower.contains('.jpeg') &&
        !lower.contains('.png') &&
        !lower.contains('.webp')) {
      return '';
    }
    return url;
  }

  String _bodyText(String html, RegExp container) {
    return plainText(_innerHtml(html, container))
        .replaceAll('\u00a0', ' ')
        .replaceAll(RegExp(r'^[ \t]+$', multiLine: true), '')
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  String _innerHtml(String html, RegExp container) {
    final start = container.firstMatch(html);
    if (start == null) return '';
    var depth = 1;
    for (final tag in _div.allMatches(html, start.end)) {
      final isClosing = (tag.group(1) ?? '').isNotEmpty;
      depth += isClosing ? -1 : 1;
      if (depth == 0) {
        return html.substring(start.end, tag.start);
      }
    }
    return '';
  }

  String _field(RegExp pattern, String html) {
    final match = pattern.firstMatch(html);
    if (match == null) return '';
    return plainText(match.group(1) ?? '')
        .replaceAll(RegExp(r'[\s\u00a0]+'), ' ')
        .trim();
  }

  static String plainText(String html) {
    var out = html
        .replaceAll(RegExp(r'<(script|style)\b[^>]*>.*?</\1>', caseSensitive: false, dotAll: true), '')
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</(p|div|h[1-6]|li|tr|section)>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'<[^>]*>', dotAll: true), '');
    out = YbsCatalog.decodeEntities(out);
    out = out.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    out = out.replaceAll(RegExp(r'[ \t]+\n'), '\n');
    return out;
  }

  Future<String> _readHtml(String address) async {
    final cached = _htmlCache.remove(address);
    if (cached != null) {
      _htmlCache[address] = cached;
      return cached;
    }
    final raw = await _fetchWithRedirects(address);
    final cleaned = raw.replaceAll(RegExp(r'<!--.*?-->', dotAll: true), '');
    _htmlCache[address] = cleaned;
    if (_htmlCache.length > _htmlCacheMax) {
      _htmlCache.remove(_htmlCache.keys.first);
    }
    return cleaned;
  }

  Future<String> _fetchWithRedirects(String address) async {
    var current = Uri.parse(address);
    for (var hop = 0; hop < 4; hop++) {
      final request = http.Request('GET', current)
        ..followRedirects = false
        ..headers['User-Agent'] = 'YonseiChurchMobile/1.0 Flutter'
        ..headers['Accept'] = 'text/html,application/xhtml+xml';
      final streamed = await _client
          .send(request)
          .timeout(const Duration(seconds: 10));
      final status = streamed.statusCode;
      if (status == 301 ||
          status == 302 ||
          status == 303 ||
          status == 307 ||
          status == 308) {
        final loc = streamed.headers['location'];
        if (loc == null || loc.isEmpty) {
          throw ApiException('서버 응답 HTTP $status');
        }
        final next = current.resolve(loc);
        final host = next.host.toLowerCase();
        if (next.scheme.toLowerCase() != 'https' ||
            !host.endsWith('yonsei.or.kr')) {
          throw ApiException('허용되지 않은 리다이렉트 HTTP $status');
        }
        current = next;
        continue;
      }
      if (status != 200) {
        throw ApiException('서버 HTTP $status');
      }
      final bytes = await streamed.stream.toBytes();
      if (bytes.length > _htmlLimit) {
        throw const ApiException('문서 크기가 너무 큽니다');
      }
      return utf8.decode(bytes, allowMalformed: true);
    }
    throw const ApiException('리다이렉트 횟수가 너무 많습니다');
  }
}
