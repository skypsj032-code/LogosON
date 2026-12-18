abstract final class VideoSearchUtils {
  static final RegExp _space = RegExp(r'\s+');

  static String clean(String value) {
    return value.replaceAll(_space, ' ').trim();
  }

  static String fold(String value) {
    return value.replaceAll(_space, '').toLowerCase();
  }

  static bool matches(String title, String query) {
    final folded = fold(query);
    return folded.isNotEmpty && fold(title).contains(folded);
  }

  static String anchor(String query) {
    final compact = query.replaceAll(_space, '');
    final runes = compact.runes.toList(growable: false);
    if (runes.length < 2) return '';
    final middle = runes[(runes.length - 1) ~/ 2];
    final ch = String.fromCharCode(middle);
    if (RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(ch)) {
      return ch;
    }
    return '';
  }

  static List<String> remember(List<String> history, String query) {
    final display = clean(query);
    if (display.isEmpty) return List<String>.from(history);
    final updated = remove(history, display);
    updated.insert(0, display);
    if (updated.length > 12) {
      return updated.sublist(0, 12);
    }
    return updated;
  }

  static List<String> remove(List<String> history, String query) {
    final target = fold(query);
    return history.where((entry) => fold(entry) != target).toList();
  }
}

abstract final class PosterUrls {
  static String absolute(String? url) {
    if (url == null) return '';
    var value = url.trim();
    if (value.isEmpty) return '';
    if (value.startsWith('//')) value = 'https:$value';
    if (value.startsWith('https://') || value.startsWith('http://')) {
      return value;
    }
    if (value.startsWith('/')) return 'https://app.yonsei.or.kr$value';
    return '';
  }
}
