import 'models.dart';

/// 5.26.193: worship-service / language classification for 예배 다시보기.
///
/// The church tv_list.php B139 feed has no category or worship-type field and
/// sermon titles almost never name the service (e.g. 2022-12-28 삼일예배 whose
/// label only appears inside the thumbnail). The service is encoded in the
/// stream file name instead:
///   -sun1/-s1 주일 1부, -sun2 주일 2부, -sun3/-s3 주일 3부,
///   -sun4/s4-*/-4 주일 4부, -wed/..w-sign 삼일예배,
///   -fri/-f1/..f-eng 금요철야, -chn 중국어, -sun5 5부(찬양).
/// Title/category keywords and a weekday fallback are used only when the file
/// name carries no service code.
abstract final class SermonFilters {
  static const String earliestArchiveYear = '2001';

  static final RegExp _hangul = RegExp(r'[\uAC00-\uD7A3]');
  static final RegExp _han = RegExp(r'[\u4E00-\u9FFF]');
  static final RegExp _kana = RegExp(r'[\u3040-\u30FF]');
  static final RegExp _chnFile = RegExp(r'chn', caseSensitive: false);
  static final RegExp _chnTag = RegExp(
    r'(\[\s*(chn|중국어|中文)\s*\])|(\(\s*(chn|중국어|中文)\s*\))|중국어|中文|主日|礼拜|禮拜',
    caseSensitive: false,
  );

  /// Stream file name, e.g. se20221228-wed.mp4.
  static String streamFileName(String url) {
    var path = url;
    final q = path.indexOf('?');
    if (q >= 0) path = path.substring(0, q);
    final parts = path.split('/').where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '';
    if (parts.last.toLowerCase() == 'index.m3u8' && parts.length >= 2) {
      return parts[parts.length - 2].toLowerCase();
    }
    return parts.last.toLowerCase();
  }

  static bool isChineseSermon(VideoItem v) {
    if (_chnFile.hasMatch(streamFileName(v.url))) return true;
    final text = '${v.title} ${v.category}';
    if (_chnTag.hasMatch(text)) return true;
    // CJK-only title (no Hangul, no Japanese kana) => Chinese sermon.
    if (_han.hasMatch(v.title) && !_hangul.hasMatch(v.title) && !_kana.hasMatch(v.title)) {
      return true;
    }
    return false;
  }

  static final RegExp _signFile = RegExp(r'sign', caseSensitive: false);
  static final RegExp _signTag = RegExp(r'수어|수화통역|수화 ?예배|수화 ?설교|농아|농인');

  /// 5.26.199: sign-language (수어) sermon — file names carry `sign`
  /// (e.g. se20260719-sign.mp4, w-sign), titles may say 수어/수화/농인.
  static bool isSignLanguageSermon(VideoItem v) {
    if (_signFile.hasMatch(streamFileName(v.url))) return true;
    return _signTag.hasMatch('${v.title} ${v.category}');
  }

  /// Chinese or sign-language sermon: kept out of the general lists and shown
  /// only under the dedicated `중국어 예배` / `수어 예배` categories.
  static bool isSpecialAudienceSermon(VideoItem v) =>
      isChineseSermon(v) || isSignLanguageSermon(v);

  static String _compact(String s) => s.replaceAll(RegExp(r'\s+'), '');

  /// Service code from the stream file name, or '' when unknown.
  static String serviceFromUrl(String url) {
    final f = streamFileName(url);
    if (f.isEmpty) return '';
    if (RegExp(r'chn').hasMatch(f)) {
      // Chinese tracks mirror the Korean service of the same day.
      if (RegExp(r'w-?chn|wed').hasMatch(f)) return '삼일';
      if (RegExp(r'f-?chn|fri').hasMatch(f)) return '금요철야';
      if (RegExp(r's4-?chn|sun4').hasMatch(f)) return '주일4부';
      if (RegExp(r's3-?chn|sun3').hasMatch(f)) return '주일3부';
      if (RegExp(r's2-?chn|sun2').hasMatch(f)) return '주일2부';
      return '';
    }
    if (RegExp(r'sun5').hasMatch(f)) return '주일5부';
    if (RegExp(r'sun4|s4|\d{6,8}-4\.mp4$|sign\(\d{4}s4\)').hasMatch(f)) return '주일4부';
    if (RegExp(r'sun3|s3|sign3|eng3|sign\(\d{4}s3\)|eng\(\d{4}s3\)').hasMatch(f)) {
      return '주일3부';
    }
    if (RegExp(r'sun2|sign\(\d{4}s2\)|eng\(\d{4}s2\)').hasMatch(f)) return '주일2부';
    if (RegExp(r'sun1|-s1\.mp4$').hasMatch(f)) return '주일1부';
    if (RegExp(r'wed|w-sign|w-eng|signw').hasMatch(f)) return '삼일';
    if (RegExp(r'fri|f-sign|f-eng|frl|-f1\.mp4$').hasMatch(f)) return '금요철야';
    if (RegExp(r'sem|seminar|revival|holy100|7000|adult|duty').hasMatch(f)) return '성회';
    return '';
  }

  static int? weekdayOf(String date) {
    final d = DateTime.tryParse(date.trim());
    return d?.weekday;
  }

  static bool _explicitOther(String text, List<String> others) =>
      others.any(text.contains);

  /// Whether [v] belongs to the worship filter [service] (filter key).
  static bool matchesService(String service, VideoItem v) {
    if (service.isEmpty) return true;
    final code = serviceFromUrl(v.url);
    final text = _compact('${v.title} ${v.category}');
    final weekday = weekdayOf(v.date);
    switch (service) {
      case '주일1부':
      case '주일2부':
      case '주일3부':
      case '주일4부':
        if (code.isNotEmpty) return code == service;
        final n = service.substring(2, 3);
        return text.contains('주일$n부') || text.contains('$n부예배') || text.contains('($n부)');
      case '삼일':
        if (code.isNotEmpty) return code == '삼일';
        if (text.contains('삼일예배') || text.contains('수요예배') || text.contains('수요')) {
          return true;
        }
        if (_explicitOther(text, const ['주일', '금요', '철야', '성회', '세미나', '특별', '새벽', '성탄'])) {
          return false;
        }
        return weekday == DateTime.wednesday;
      case '금요철야':
        if (code.isNotEmpty) return code == '금요철야';
        if (text.contains('금요') || text.contains('철야')) return true;
        if (_explicitOther(text, const ['주일', '삼일', '수요', '성회', '세미나', '특별', '새벽', '성탄'])) {
          return false;
        }
        return weekday == DateTime.friday;
      case '성회':
        if (code == '성회') return true;
        return text.contains('성회') || text.contains('세미나') || text.contains('부흥');
      case '새벽':
        return text.contains('새벽') || text.contains('특별');
      default:
        return text.contains(_compact(service));
    }
  }

  /// Newest first. Dates are yyyy-MM-dd; undated items sink to the bottom.
  static int compareNewestFirst(VideoItem a, VideoItem b) {
    final ad = a.date.trim();
    final bd = b.date.trim();
    if (ad.isEmpty && bd.isEmpty) return 0;
    if (ad.isEmpty) return 1;
    if (bd.isEmpty) return -1;
    return bd.compareTo(ad);
  }

  static String? yearOf(VideoItem v) {
    final d = v.date.trim();
    if (d.length < 4) return null;
    final y = d.substring(0, 4);
    return RegExp(r'^\d{4}$').hasMatch(y) ? y : null;
  }
}
