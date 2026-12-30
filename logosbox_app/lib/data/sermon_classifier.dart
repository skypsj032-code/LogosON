import 'models.dart';

enum SermonMediaKind { sermon, praise, sign, chinese, other }

/// 5.26.220: B139 mixes sermon, praise, sign-language and Chinese videos.
/// The stream file name (seYYYYMMDD-suffix.mp4/index.m3u8) distinguishes them.
abstract final class SermonClassifier {
  static final RegExp _file = RegExp(
    r'(?:^|/)se\d{8}(?:_\d+)?-([^/?#]+)\.mp4(?=$|[/?#])',
    caseSensitive: false,
  );

  // Praise hub sections: BS202 예배 찬양, BS203/BS204 예물찬양·특송,
  // BS201 찬양대, BS111/BS200 찬양기도·집회.
  static final RegExp _praiseSection = RegExp(
    r'(?:[?&])cd=(?:BS111|BS20[0-4])(?:&|#|$)',
    caseSensitive: false,
  );
  static const Set<String> _praiseCategories = {
    '예배찬양',
    '예물찬양',
    '특송',
    '예물찬양·특송',
    '예배특송·찬양',
    '예배특송·연주',
    '찬양대',
    '찬양기도',
    '찬양기도·집회',
    '주일5부감사찬양기도',
    '금요찬양모임',
    '집회',
  };
  static final RegExp _soUrl = RegExp(r'/so\d+', caseSensitive: false);
  static final RegExp _praiseTitle = RegExp(
    r'예배\s*찬양|예물\s*찬양|특송|찬양대|찬양\s*기도|'
    r'^\s*(?:[\[(【]\s*)?집회\s*(?:[\])】]|[:|\-–]|$)|'
    r'^\s*[\[(【]\s*(?:찬양|찬송|성가대)\s*[\])】]',
  );

  static SermonMediaKind classifyUrl(String url) {
    final m = _file.firstMatch(url);
    switch (m?.group(1)?.toLowerCase()) {
      case 'sun4':
        return SermonMediaKind.sermon;
      case 'sun5':
        return SermonMediaKind.praise;
      case 'sign':
        return SermonMediaKind.sign;
      case 'chn':
        return SermonMediaKind.chinese;
      default:
        return SermonMediaKind.other;
    }
  }

  static bool isSun5(VideoItem v) =>
      classifyUrl(v.url) == SermonMediaKind.praise;

  /// Items belonging to one of the app's praise hub categories.
  static bool isPraiseHubVideo(VideoItem v) {
    final category = v.category.replaceAll(RegExp(r'\s+'), '');
    return isSun5(v) ||
        _praiseCategories.contains(category) ||
        _praiseSection.hasMatch(v.detailUrl) ||
        _praiseSection.hasMatch(v.url) ||
        _soUrl.hasMatch(v.url) ||
        _praiseTitle.hasMatch(v.title);
  }

  /// General sermon lists keep sun4 and unknown formats.
  static bool isGeneralSermon(VideoItem v) {
    final kind = classifyUrl(v.url);
    if (kind == SermonMediaKind.praise ||
        kind == SermonMediaKind.sign ||
        kind == SermonMediaKind.chinese) {
      return false;
    }
    return !isPraiseHubVideo(v);
  }

  static List<VideoItem> sermons(Iterable<VideoItem> items) =>
      items.where(isGeneralSermon).toList(growable: false);

  /// Whether [next] may follow [current] automatically. Used only to skip
  /// non-sermon videos after a general sermon; praise and dedicated
  /// Chinese/sign-language playback are left unchanged.
  static bool canFollow(VideoItem? current, VideoItem next) {
    if (current == null) return true;
    final category = current.category.replaceAll(' ', '');
    final isSermon =
        classifyUrl(current.url) == SermonMediaKind.sermon ||
        ((category == '설교' || category == '예배' || category == '설교다시보기') &&
            classifyUrl(current.url) == SermonMediaKind.other);
    if (!isSermon || !isGeneralSermon(current)) return true;
    return isGeneralSermon(next);
  }

  /// Merge B139 sun5 praise into the praise list, deduplicated by URL or seq.
  static List<VideoItem> mergePraise(
    List<VideoItem> praise,
    Iterable<VideoItem> sermonFeed, {
    bool sort = true,
  }) {
    final urls = praise.map((v) => v.url).toSet();
    final seqs = <String>{
      for (final v in praise)
        if (v.seq.isNotEmpty) v.seq,
    };
    final added = <VideoItem>[];
    for (final v in sermonFeed) {
      if (!isSun5(v)) continue;
      if (urls.contains(v.url)) continue;
      if (v.seq.isNotEmpty && seqs.contains(v.seq)) continue;
      urls.add(v.url);
      if (v.seq.isNotEmpty) seqs.add(v.seq);
      added.add(v.copyWith(category: '찬양'));
    }
    if (added.isEmpty) return praise;
    final merged = [...praise, ...added];
    if (!sort) return merged;
    final indexed = merged.asMap().entries.toList();
    indexed.sort((a, b) {
      final byDate = b.value.date.compareTo(a.value.date);
      return byDate != 0 ? byDate : a.key.compareTo(b.key);
    });
    return [for (final e in indexed) e.value];
  }
}
