import 'models.dart';

class _TopicSpec {
  const _TopicSpec(this.label, this.code, this.words);
  final String label;
  final String code;
  final List<String> words;
}

abstract final class SermonTopics {
  static const List<_TopicSpec> _topics = [
    _TopicSpec('기도', '3025', ['기도', '간구', '중보']),
    _TopicSpec('믿음', '3030', ['믿음', '믿는', '믿으', '신앙']),
    _TopicSpec('회개', '3085', ['회개', '죄사함', '죄 사함', '회심']),
    _TopicSpec('성령', '3050', ['성령', '성신', '방언']),
    _TopicSpec('영적생활', '3055', ['영적', '신앙생활', '신앙 생활', '영혼']),
    _TopicSpec('가정', '3005', ['가정', '가족', '부부', '결혼', '자녀']),
    _TopicSpec('고난·부활', '3015', ['고난', '부활', '수난', '십자가']),
    _TopicSpec('관계', '3020', ['관계', '이웃', '화목', '용서']),
    _TopicSpec('말세', '3035', ['말세', '재림', '심판', '종말']),
    _TopicSpec('문제해결·질병치료', '3040', ['문제 해결', '문제해결', '질병', '치료', '치유', '병 고침', '병고침']),
    _TopicSpec('비전', '3045', ['비전', '소망', '꿈']),
    _TopicSpec('예수', '3060', ['예수', '그리스도', '보혈']),
    _TopicSpec('은혜', '3063', ['은혜', '은총']),
    _TopicSpec('예물', '3065', ['예물', '헌금', '십일조']),
    _TopicSpec('전도', '3070', ['전도', '복음 전파', '복음전파', '영혼 구원', '영혼구원']),
    _TopicSpec('직분', '3075', ['직분', '직임', '사명']),
    _TopicSpec('축복', '3080', ['축복', '복받', '복 받', '복된', '복을']),
    _TopicSpec('회복', '3090', ['회복', '되찾']),
    _TopicSpec('강해설교', '3010', ['강해']),
  ];

  static const String _publisherBase =
      'https://www.yonseibooks.com/shop/list.php?ca_id=';

  static final RegExp _prayer = RegExp(
    r'(?:^|[^가-힣A-Za-z0-9])기도|(?:금요|새벽|철야|중보|통성|합심|주일)기도',
  );
  static final RegExp _praiseSection = RegExp(
    r'(?:[?&])cd=(?:BS111|BS20[0-4]|BS601)(?:&|$)',
    caseSensitive: false,
  );
  static final RegExp _sun5Url = RegExp(
    r'(?:^|[-_/])sun5(?:[._/-]|$)',
    caseSensitive: false,
  );
  static final RegExp _fifthServiceText = RegExp(
    r'(?:주일\s*5\s*부|5\s*부\s*예배|감사\s*찬양\s*기도|BS111)',
    caseSensitive: false,
  );
  static final RegExp _praiseTitle = RegExp(
    r'^\s*[\[(]\s*(?:주(?:일)?\s*5(?:부)?\s*예배|주(?:일)?\s*[1-5](?:부)?\s*예배\s*찬양|금요\s*찬양|찬양|예배\s*찬양|찬양대|찬송|특송|성가대)\s*[\])]',
  );

  static final List<String> labels =
      List<String>.unmodifiable(_topics.map((e) => e.label));

  static bool matches(String? topic, String? title) {
    if (topic == null || topic.isEmpty) return true;
    if (title == null || title.isEmpty) return false;
    final lower = title.toLowerCase();
    for (final spec in _topics) {
      if (spec.label == topic) {
        for (final word in spec.words) {
          if (spec.label == '기도' && word == '기도') {
            if (_prayer.hasMatch(lower)) return true;
          } else if (lower.contains(word)) {
            return true;
          }
        }
        return false;
      }
    }
    return false;
  }

  static bool isPraise(VideoItem entry) {
    final compact = entry.category.replaceAll(' ', '');
    if (compact == '주일5부감사찬양기도' ||
        compact == '금요찬양모임' ||
        compact == '찬양대' ||
        compact == '예배찬양' ||
        compact == '예배특송·찬양' ||
        compact == '예배특송·연주' ||
        compact == '찬양·워십댄스') {
      return true;
    }
    if (_sun5Url.hasMatch(entry.url) ||
        _fifthServiceText.hasMatch(entry.category) ||
        _fifthServiceText.hasMatch(entry.title)) {
      return true;
    }
    return _praiseSection.hasMatch(entry.detailUrl) ||
        _praiseTitle.hasMatch(entry.title);
  }

  static String publisherUrl(String topic) {
    for (final spec in _topics) {
      if (spec.label == topic) return '$_publisherBase${spec.code}';
    }
    return '${_publisherBase}30';
  }
}
