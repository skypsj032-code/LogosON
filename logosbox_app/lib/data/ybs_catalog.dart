import 'models.dart';

abstract final class YbsCatalog {
  static const String baseUrl = 'https://www.ybstv.com';

  static const List<YbsGroup> groups = [
    YbsGroup(
      key: 'B139',
      title: '예배',
      description: '주일·삼일·금요철야·특별예배',
      sections: [
        YbsSection('주일 1부 예배', 'BS100'),
        YbsSection('주일 2부 예배', 'BS101'),
        YbsSection('주일 2부 전체실황', 'BS102'),
        YbsSection('주일 3부 청년연합예배', 'BS103'),
        YbsSection('주일 4부 주일밤예배', 'BS104'),
        YbsSection('삼일예배', 'BS105'),
        YbsSection('금요철야예배', 'BS106'),
        YbsSection('수어예배', 'BS107'),
        YbsSection('외국어예배', 'BS108'),
        YbsSection('성회 · 세미나', 'BS109'),
        YbsSection('특별예배 · 새벽예배', 'BS110'),
      ],
    ),
    YbsGroup(
      key: 'B140',
      title: '찬양',
      description: '주일 5부·금요찬양·찬양대·예배찬양·특송',
      sections: [
        YbsSection('주일 5부 감사찬양기도', 'BS111'),
        YbsSection('금요찬양모임', 'BS200'),
        YbsSection('찬양대', 'BS201'),
        YbsSection('예배찬양', 'BS202'),
        YbsSection('예배특송 · 찬양', 'BS203'),
        YbsSection('예배특송 · 연주', 'BS204'),
      ],
    ),
    YbsGroup(
      key: 'B141',
      title: '뉴스',
      description: 'YBS 뉴스·선교·홍보영상',
      sections: [
        YbsSection('YBS 뉴스', 'BS300'),
        YbsSection('테마영상', 'BS301'),
        YbsSection('선교영상', 'BS302'),
        YbsSection('홍보영상', 'BS303'),
      ],
    ),
    YbsGroup(
      key: 'B142',
      title: '문화 · 행사',
      description: '뮤지컬·콘서트·교회 행사',
      sections: [
        YbsSection('뮤지컬 · 성극', 'BS400'),
        YbsSection('음악회 · 콘서트', 'BS401'),
        YbsSection('워십 · CCD', 'BS402'),
        YbsSection('교회설립기념문화축제', 'BS403'),
        YbsSection('절기행사', 'BS404'),
        YbsSection('기관행사', 'BS405'),
        YbsSection('지난행사', 'BS406'),
      ],
    ),
    YbsGroup(
      key: 'B143',
      title: '기획 · 특집',
      description: '다큐멘터리·간증·방송 프로그램',
      sections: [
        YbsSection('사랑하는 성도여', 'BS500'),
        YbsSection('날마다 주님과 함께 (2017)', 'BS506'),
        YbsSection('예수가 오시는 대로', 'BS502'),
        YbsSection('하나님을 만난 그 사람들', 'BS503'),
        YbsSection('YBS 다큐', 'BS504'),
        YbsSection('성서의 땅을 가다', 'BS505'),
        YbsSection('날마다 주님과 함께 (2009)', 'BS501'),
      ],
    ),
    YbsGroup(
      key: 'B144',
      title: '어린이',
      description: '인형극·어린이 찬양·영어 영상',
      sections: [
        YbsSection('인형극', 'BS600'),
        YbsSection('영어인형극', 'BS603'),
        YbsSection('찬양 · 워십댄스', 'BS601'),
        YbsSection('달란트대회', 'BS604'),
        YbsSection('연세 잉글리시 키즈', 'BS605'),
      ],
    ),
  ];

  static final RegExp _article = RegExp(
    r'<article\b([^>]*)>(.*?)</article\s*>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _heading = RegExp(
    r'<h3\b[^>]*>\s*<a\b([^>]*)>(.*?)</a\s*>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _pageNav = RegExp(
    r'''<div\b(?=[^>]*\bclass\s*=\s*['"][^'"]*\bpage-nav\b[^'"]*['"])[^>]*>(.*?)</div\s*>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _link = RegExp(
    r'<a\b([^>]*)>(.*?)</a\s*>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _img = RegExp(
    r'<img\b([^>]*)>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _date = RegExp(r'\b\d{4}-\d{2}-\d{2}\b');
  static final RegExp _media = RegExp(
    r'<(video|audio)\b([^>]*)>(.*?)</\1\s*>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _source = RegExp(
    r'<source\b([^>]*)>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _audioTag = RegExp(r'<audio\b', caseSensitive: false);
  static final RegExp _scriptTag = RegExp(
    r'<script\b[^>]*>(.*?)</script\s*>',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _audioAttach = RegExp(
    r'\.attachMedia\s*\(\s*audio\s*\)',
    caseSensitive: false,
  );
  static final RegExp _hlsSource = RegExp(
    r'''\.loadSource\s*\(\s*(["'])(.*?)\1\s*\)''',
    caseSensitive: false,
  );
  static final RegExp _entity = RegExp(
    r'&(#x[0-9a-fA-F]+|#[0-9]+|amp|quot|apos|lt|gt|nbsp);',
    caseSensitive: false,
  );

  static YbsGroup? group(String key) {
    for (final g in groups) {
      if (g.key == key) return g;
    }
    return null;
  }

  static YbsSection? section(String code) {
    for (final g in groups) {
      for (final s in g.sections) {
        if (s.code == code) return s;
      }
    }
    return null;
  }

  static String listUrl(YbsSection sec, int page) {
    if (page < 1) throw ArgumentError.value(page, 'page', 'must be >= 1');
    return '$baseUrl/page/subp.html?cd=${sec.code}&pg=A&sw=&pno=$page';
  }

  static String searchUrl(String query, int page) {
    final trimmed = query.trim();
    if (trimmed.isEmpty || page < 1) {
      throw ArgumentError('Invalid YBS search');
    }
    return '$baseUrl/page/subp.html?cd=ybssr&pg=A&sw=${Uri.encodeQueryComponent(trimmed)}&pno=$page';
  }

  static bool isOfficialUrl(String? value) {
    if (value == null || value.isEmpty) return false;
    final uri = Uri.tryParse(value);
    if (uri == null) return false;
    final host = uri.host.toLowerCase();
    final portOk = !uri.hasPort || uri.port == 443;
    return uri.scheme.toLowerCase() == 'https' &&
        uri.userInfo.isEmpty &&
        portOk &&
        (host == 'www.ybstv.com' || host == 'ybstv.com');
  }

  static String sequence(String? value) {
    if (!isOfficialUrl(value)) return '';
    final uri = Uri.tryParse(value!);
    final seq = uri?.queryParameters['seq'] ?? '';
    return RegExp(r'^[0-9]+$').hasMatch(seq) ? seq : '';
  }

  static YbsSection? sectionForUrl(String? value) {
    if (!isOfficialUrl(value)) return null;
    final code = Uri.tryParse(value!)?.queryParameters['cd'] ?? '';
    return code.isEmpty ? null : section(code);
  }

  static int lastPage(String? html, String category) {
    if (html == null || section(category) == null) return 0;
    for (final nav in _pageNav.allMatches(html)) {
      for (final link in _link.allMatches(nav.group(1) ?? '')) {
        final body = link.group(2) ?? '';
        if (!body.contains('fa-angles-right') &&
            !body.contains('fa-angle-double-right')) {
          continue;
        }
        final href = _attribute(link.group(1), 'href');
        final url = href != null && href.startsWith('?')
            ? '$baseUrl/page/subp.html$href'
            : _resolve(href);
        if (!isOfficialUrl(url)) continue;
        final uri = Uri.tryParse(url!);
        if (uri == null || uri.path != '/page/subp.html') continue;
        final code = uri.queryParameters['cd'] ?? '';
        final page = int.tryParse(uri.queryParameters['pno'] ?? '') ?? 0;
        if (code == category && page > 0 && page <= 10000) return page;
      }
    }
    return 0;
  }

  static List<YbsVideo> parseList(String? html, String? category) {
    if (html == null || (category != null && section(category) == null)) {
      return const [];
    }
    final result = <YbsVideo>[];
    final seen = <String>{};
    for (final article in _article.allMatches(html)) {
      final attrs = article.group(1) ?? '';
      final body = article.group(2) ?? '';
      final classes = _attribute(attrs, 'class');
      if (classes == null || !classes.split(RegExp(r'\s+')).contains('post-tp-17')) {
        continue;
      }
      final head = _heading.firstMatch(body);
      if (head == null) continue;
      final url = _resolve(_attribute(head.group(1), 'href'));
      if (url == null || !_isDetail(url, category) || !seen.add(url)) continue;
      final title = _cleanText(head.group(2) ?? '');
      if (title.isEmpty) continue;
      final img = _img.firstMatch(body);
      final thumbnail = img == null ? '' : (_resolve(_attribute(img.group(1), 'src')) ?? '');
      final date = _date.firstMatch(body)?.group(0) ?? '';
      result.add(
        YbsVideo(
          title: title,
          pageUrl: url,
          thumbnail: thumbnail,
          date: date,
        ),
      );
    }
    return result;
  }

  static String? streamUrl(String? html) {
    if (html == null) return null;
    for (final media in _media.allMatches(html)) {
      final direct = _resolve(_attribute(media.group(2), 'src'));
      if (direct != null) return direct;
      for (final source in _source.allMatches(media.group(3) ?? '')) {
        final src = _resolve(_attribute(source.group(1), 'src'));
        if (src != null) return src;
      }
    }
    if (_audioTag.hasMatch(html)) {
      for (final script in _scriptTag.allMatches(html)) {
        final body = script.group(1) ?? '';
        if (!_audioAttach.hasMatch(body)) continue;
        final source = _hlsSource.firstMatch(body);
        if (source != null) {
          final src = _resolve(decodeEntities(source.group(2) ?? ''));
          if (src != null) return src;
        }
      }
    }
    return null;
  }

  static bool _isDetail(String value, String? category) {
    if (!isOfficialUrl(value)) return false;
    final uri = Uri.tryParse(value);
    if (uri == null || uri.path != '/page/subp.html') return false;
    final code = uri.queryParameters['cd'] ?? '';
    final mode = uri.queryParameters['mo'] ?? '';
    final seq = uri.queryParameters['seq'] ?? '';
    final catOk = category == null
        ? RegExp(r'^BS[0-9]{3}$').hasMatch(code)
        : category == code;
    return catOk && mode == '_view' && RegExp(r'^[0-9]+$').hasMatch(seq);
  }

  static String? _attribute(String? attrs, String name) {
    if (attrs == null) return null;
    final m = RegExp(
      '(?:^|\\s)${RegExp.escape(name)}\\s*=\\s*(["\'])(.*?)\\1',
      caseSensitive: false,
      dotAll: true,
    ).firstMatch(attrs);
    if (m == null) return null;
    return decodeEntities((m.group(2) ?? '').trim());
  }

  static String? _resolve(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    final base = Uri.parse('$baseUrl/');
    final resolved = base.resolveUri(Uri.parse(raw));
    final scheme = resolved.scheme.toLowerCase();
    if (resolved.host.isEmpty ||
        (scheme != 'http' && scheme != 'https') ||
        resolved.userInfo.isNotEmpty) {
      return null;
    }
    return resolved.toString();
  }

  static String _cleanText(String text) {
    return decodeEntities(
      text.replaceAll(RegExp(r'<[^>]*>', dotAll: true), ' '),
    ).replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  static String decodeEntities(String input) {
    return input.replaceAllMapped(_entity, (match) {
      final entity = match.group(1) ?? '';
      try {
        if (entity.startsWith('#x') || entity.startsWith('#X')) {
          return String.fromCharCode(int.parse(entity.substring(2), radix: 16));
        }
        if (entity.startsWith('#')) {
          return String.fromCharCode(int.parse(entity.substring(1)));
        }
        switch (entity.toLowerCase()) {
          case 'amp':
            return '&';
          case 'quot':
            return '"';
          case 'apos':
            return "'";
          case 'lt':
            return '<';
          case 'gt':
            return '>';
          default:
            return ' ';
        }
      } catch (_) {
        return match.group(0) ?? '';
      }
    });
  }
}
