import 'models.dart';

/// 5.26.201: series / duplicate-title grouping for 설교 다시보기.
///
/// Titles such as `제목 1`, `제목 (2)`, `제목 - 3`, `제목 ①`, `제목2` and
/// `영적생활136 (이기는 생활)` carry a trailing part marker. The marker is removed to get
/// a base title; sermons that share the same base title (2 or more) become one
/// [SermonSeriesGroup]. Years (`2025 송구영신`), Bible references (`요한복음 3:16`,
/// `마 5:1-12`) and service tags (`(4부)`) are never treated as part markers.

/// Parsed title: [baseTitle] without the part marker, and [part] if present.
class SermonTitleParts {
  const SermonTitleParts({
    required this.baseTitle,
    required this.groupKey,
    this.part,
  });

  final String baseTitle;
  final String groupKey;
  final int? part;

  bool get hasPart => part != null;
}

/// One entry of the grouped list: either a single sermon or a series group.
class SermonListEntry {
  const SermonListEntry.single(VideoItem this.video)
      : group = null;

  const SermonListEntry.series(SermonSeriesGroup this.group) : video = null;

  final VideoItem? video;
  final SermonSeriesGroup? group;

  bool get isSeries => group != null;

  /// Newest date represented by this entry (for main-list ordering).
  String get latestDate => group?.latestDate ?? video!.date.trim();
}

class SermonSeriesGroup {
  const SermonSeriesGroup({
    required this.baseTitle,
    required this.groupKey,
    required this.items,
    required this.numbered,
  });

  /// Display title without the part marker.
  final String baseTitle;
  final String groupKey;

  /// Episodes in play order: part number ascending when numbered,
  /// otherwise date ascending (episode 1 first).
  final List<VideoItem> items;

  /// True when at least one episode carried a part marker (`1`, `(2)`, `①` …).
  /// False for plain duplicate titles.
  final bool numbered;

  int get count => items.length;

  VideoItem get first => items.first;

  /// Episode with the newest date (thumbnail source).
  VideoItem get latest {
    var best = items.first;
    for (final v in items) {
      if (v.date.trim().compareTo(best.date.trim()) > 0) best = v;
    }
    return best;
  }

  String get latestDate => latest.date.trim();

  String get earliestDate {
    String? best;
    for (final v in items) {
      final d = v.date.trim();
      if (d.isEmpty) continue;
      if (best == null || d.compareTo(best) < 0) best = d;
    }
    return best ?? '';
  }

  /// `2024-03-03 ~ 2024-03-24 · N편` (single date when all episodes share it).
  String get dateRangeLabel {
    final a = earliestDate;
    final b = latestDate;
    final range = a.isEmpty || b.isEmpty || a == b ? (b.isEmpty ? a : b) : '$a ~ $b';
    return range.isEmpty ? '$count편' : '$range · $count편';
  }

  String get badgeLabel => '시리즈 · $count편';
}

const String _circled = '①②③④⑤⑥⑦⑧⑨⑩⑪⑫⑬⑭⑮⑯⑰⑱⑲⑳';

final RegExp _spaces = RegExp(r'\s+');

/// Trailing bracketed marker: (1) (2) [1] [2] (1편) (제1강) (상) (중) (하).
final RegExp _bracketPart = RegExp(
  r'^(.*?\S)\s*[\(\[（［]\s*(?:제\s*)?(?:(\d{1,3})\s*(?:편|강|회)?|([상중하]))\s*[\)\]）］]\s*$',
);

/// Part number followed by a parenthetical subtitle:
/// `영적생활136 (이기는 생활)`, `신령한 기회를 놓치지 말라 16 (양과 염소의 심판)`.
final RegExp _numberThenSubtitle = RegExp(
  r'^(.*?\S)\s*(\d{1,3})\s*[\(\[（［][^\)\]）］]*[\)\]）］]\s*$',
);

/// Trailing circled number.
final RegExp _circledPart = RegExp('^(.*?\\S)\\s*([$_circled])\\s*\$');

/// Trailing `1편` / `2강` / `제1편`, with or without a space.
final RegExp _unitPart = RegExp(
  r'^(.*?\S)\s*(?:[-~#＃]\s*)?(?:제\s*)?(\d{1,3})\s*(?:편|강)\s*$',
);

/// Trailing number separated by space or `-` / `~` / `#`: `제목 1`, `제목 - 2`, `제목 #3`.
final RegExp _separatedNumber = RegExp(
  r'^(.*?\S)\s*(?:[-~#＃–—]\s*)?(\d{1,3})\s*$',
);
final RegExp _separatedNumberNeedsSeparator = RegExp(r'[-~#＃–—]\s*\d{1,3}\s*$');

/// Number glued to the title: `사랑이 없으면 아무 것도 아니요5`, `영적생활12`.
final RegExp _attachedNumber = RegExp(r'^(.*?[^\d\s\-:：.])(\d{1,3})\s*$');

/// Characters right before a number that mean it is a verse / date, not a part.
final RegExp _notPartPrefix = RegExp(r'[:：장절년월일\-~/]\s*$');

bool _blockedPrefix(String base, {bool separatorForm = false}) {
  final b = base.trimRight();
  if (b.isEmpty) return true;
  if (separatorForm) {
    // `마 5:1-12`: the dash belongs to a verse range.
    return RegExp(r'[:：]\s*\d+\s*$').hasMatch(b) || RegExp(r'[장절년월일]\s*$').hasMatch(b);
  }
  return _notPartPrefix.hasMatch(b);
}

int? _validPart(String digits) {
  final n = int.tryParse(digits);
  if (n == null || n < 1 || n > 999) return null;
  return n;
}

String _cleanBase(String s) {
  var t = s.replaceAll(_spaces, ' ').trim();
  t = t.replaceAll(RegExp(r'[\s\-–—~#:：,，·]+$'), '').trim();
  return t;
}

/// Grouping key: case-insensitive, ignores spaces and punctuation.
String sermonGroupKey(String baseTitle) {
  final k = baseTitle
      .toLowerCase()
      .replaceAll(RegExp(r'[\s\p{P}\p{S}]+', unicode: true), '');
  return k.isEmpty ? baseTitle.trim().toLowerCase() : k;
}

/// Splits a sermon title into its base title and optional part number.
SermonTitleParts parseSermonTitle(String rawTitle) {
  final title = rawTitle.replaceAll(_spaces, ' ').trim();
  String? base;
  int? part;

  final bracket = _bracketPart.firstMatch(title);
  if (bracket != null) {
    final b = bracket.group(1)!;
    final digits = bracket.group(2);
    final sang = bracket.group(3);
    final p = digits != null
        ? _validPart(digits)
        : (sang == '상' ? 1 : (sang == '중' ? 2 : 3));
    if (p != null && b.trim().isNotEmpty) {
      base = b;
      part = p;
    }
  }

  if (base == null) {
    final sub = _numberThenSubtitle.firstMatch(title);
    if (sub != null) {
      final b = sub.group(1)!;
      final p = _validPart(sub.group(2)!);
      // `제목 (4부)` has no number before the bracket, so it never matches here.
      if (p != null && !_blockedPrefix(b) && !RegExp(r'\d$').hasMatch(b.trimRight())) {
        base = b;
        part = p;
      }
    }
  }

  if (base == null) {
    final c = _circledPart.firstMatch(title);
    if (c != null) {
      base = c.group(1);
      part = _circled.indexOf(c.group(2)!) + 1;
    }
  }

  if (base == null) {
    final u = _unitPart.firstMatch(title);
    if (u != null) {
      final b = u.group(1)!;
      final p = _validPart(u.group(2)!);
      if (p != null && !_blockedPrefix(b)) {
        base = b;
        part = p;
      }
    }
  }

  if (base == null) {
    final s = _separatedNumber.firstMatch(title);
    if (s != null) {
      final b = s.group(1)!;
      final p = _validPart(s.group(2)!);
      final hasSeparator = _separatedNumberNeedsSeparator.hasMatch(title);
      final hasSpace = RegExp(r'\s\d{1,3}\s*$').hasMatch(title);
      if (p != null &&
          (hasSeparator || hasSpace) &&
          !_blockedPrefix(b, separatorForm: hasSeparator) &&
          !(hasSeparator && _notPartPrefix.hasMatch(b) && !RegExp(r'[-~–—]\s*$').hasMatch(b))) {
        base = b;
        part = p;
      }
    }
  }

  if (base == null) {
    final a = _attachedNumber.firstMatch(title);
    if (a != null) {
      final b = a.group(1)!;
      final p = _validPart(a.group(2)!);
      if (p != null && !_blockedPrefix(b)) {
        base = b;
        part = p;
      }
    }
  }

  final cleaned = _cleanBase(base ?? title);
  final display = cleaned.isEmpty ? title : cleaned;
  return SermonTitleParts(
    baseTitle: display,
    groupKey: sermonGroupKey(display),
    part: base == null ? null : part,
  );
}

int _compareDateAsc(VideoItem a, VideoItem b) {
  final ad = a.date.trim();
  final bd = b.date.trim();
  if (ad.isEmpty && bd.isEmpty) return 0;
  if (ad.isEmpty) return 1;
  if (bd.isEmpty) return -1;
  return ad.compareTo(bd);
}

/// Groups sermons that share a normalized base title (2+ items) into series.
///
/// The returned entries keep the main-list order: newest first, where a group
/// is placed by its newest episode ([SermonSeriesGroup.latestDate]).
List<SermonListEntry> groupSermonSeries(List<VideoItem> items) {
  final parsed = <VideoItem, SermonTitleParts>{};
  final buckets = <String, List<VideoItem>>{};
  for (final v in items) {
    final p = parseSermonTitle(v.title);
    parsed[v] = p;
    buckets.putIfAbsent(p.groupKey, () => <VideoItem>[]).add(v);
  }

  final emitted = <String>{};
  final entries = <(int, SermonListEntry)>[];
  for (var i = 0; i < items.length; i++) {
    final v = items[i];
    final p = parsed[v]!;
    final bucket = buckets[p.groupKey]!;
    if (bucket.length < 2) {
      entries.add((i, SermonListEntry.single(v)));
      continue;
    }
    // 5.26.203: without distinct part markers, the same title uploaded twice on
    // one date (e.g. 예배 [전체] + 설교본) is a duplicate upload, not a series.
    // Keep it as separate single entries unless the episodes span 2+ dates.
    final distinctParts = bucket.map((e) => parsed[e]!.part).whereType<int>().toSet();
    if (distinctParts.length < 2) {
      final dates = bucket.map((e) => e.date.trim()).where((d) => d.isNotEmpty).toSet();
      if (dates.length < 2) {
        entries.add((i, SermonListEntry.single(v)));
        continue;
      }
    }
    if (!emitted.add(p.groupKey)) continue;

    final numbered = bucket.any((e) => parsed[e]!.hasPart);
    final sorted = List<VideoItem>.of(bucket);
    final originalIndex = <VideoItem, int>{
      for (var j = 0; j < bucket.length; j++) bucket[j]: j,
    };
    sorted.sort((a, b) {
      if (numbered) {
        final pa = parsed[a]!.part;
        final pb = parsed[b]!.part;
        if (pa != null && pb != null && pa != pb) return pa.compareTo(pb);
        if (pa != null && pb == null) return -1;
        if (pa == null && pb != null) return 1;
      }
      final d = _compareDateAsc(a, b);
      if (d != 0) return d;
      return originalIndex[a]!.compareTo(originalIndex[b]!);
    });

    // Display title: prefer the base title of an episode without a marker
    // (the plain title), otherwise the first episode in play order.
    var baseTitle = parsed[sorted.first]!.baseTitle;
    for (final e in bucket) {
      if (!parsed[e]!.hasPart) {
        baseTitle = parsed[e]!.baseTitle;
        break;
      }
    }
    entries.add((
      i,
      SermonListEntry.series(SermonSeriesGroup(
        baseTitle: baseTitle,
        groupKey: p.groupKey,
        items: List<VideoItem>.unmodifiable(sorted),
        numbered: numbered,
      )),
    ));
  }

  // Newest first by entry date; stable for ties.
  final indexed = entries.toList();
  indexed.sort((a, b) {
    final ad = a.$2.latestDate;
    final bd = b.$2.latestDate;
    int c;
    if (ad.isEmpty && bd.isEmpty) {
      c = 0;
    } else if (ad.isEmpty) {
      c = 1;
    } else if (bd.isEmpty) {
      c = -1;
    } else {
      c = bd.compareTo(ad);
    }
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

/// 5.26.204: sort order of the `시리즈` list.
enum SermonSeriesSort {
  /// Existing order from [groupSermonSeries]: newest episode date first.
  latest('최신순'),

  /// Most episodes first; ties by newest episode date, then title.
  mostEpisodes('편수 많은 순');

  const SermonSeriesSort(this.label);

  final String label;
}

int _compareDateDesc(String a, String b) {
  final ad = a.trim();
  final bd = b.trim();
  if (ad.isEmpty && bd.isEmpty) return 0;
  if (ad.isEmpty) return 1;
  if (bd.isEmpty) return -1;
  return bd.compareTo(ad);
}

/// 5.26.204: returns a new list of series entries sorted by [sort].
/// [entries] is not modified. [SermonSeriesSort.latest] keeps the given order.
List<SermonListEntry> sortSermonSeries(
  List<SermonListEntry> entries,
  SermonSeriesSort sort,
) {
  final out = List<SermonListEntry>.of(entries);
  if (sort == SermonSeriesSort.latest) return out;
  final indexed = [for (var i = 0; i < out.length; i++) (i, out[i])];
  indexed.sort((a, b) {
    final ea = a.$2;
    final eb = b.$2;
    final ca = ea.group?.count ?? 1;
    final cb = eb.group?.count ?? 1;
    if (ca != cb) return cb.compareTo(ca);
    final d = _compareDateDesc(ea.latestDate, eb.latestDate);
    if (d != 0) return d;
    final ta = ea.group?.baseTitle ?? ea.video!.title;
    final tb = eb.group?.baseTitle ?? eb.video!.title;
    final t = ta.compareTo(tb);
    return t != 0 ? t : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}
