import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../data/models.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';

/// 5.26.210: playlist share payload. Text form + logoson://playlist?d=... deep link.
class PlaylistShareCodec {
  static const int maxVideos = 200;

  static Map<String, dynamic> _videoJson(VideoItem v) => {
        't': v.title,
        'u': v.url,
        if (v.date.isNotEmpty) 'd': v.date,
        if (v.thumbnail.isNotEmpty) 'h': v.thumbnail,
        if (v.seq.isNotEmpty) 's': v.seq,
        if (v.category.isNotEmpty) 'c': v.category,
        if (v.detailUrl.isNotEmpty) 'p': v.detailUrl,
        if (v.source.isNotEmpty && v.source != 'logos') 'o': v.source,
      };

  static String encodeData(String name, List<VideoItem> videos) {
    final json = jsonEncode({
      'v': 1,
      'n': name,
      'l': videos.take(maxVideos).map(_videoJson).toList(growable: false),
    });
    return base64Url.encode(utf8.encode(json)).replaceAll('=', '');
  }

  static String deepLink(String name, List<VideoItem> videos) =>
      'logoson://playlist?d=${encodeData(name, videos)}';

  static String shareText(String name, List<VideoItem> videos) {
    final buf = StringBuffer()
      ..writeln('[로고스온 재생목록] $name · ${videos.length}편');
    for (var i = 0; i < videos.length && i < maxVideos; i++) {
      buf.writeln('${i + 1}. ${videos[i].title}');
    }
    buf
      ..writeln()
      ..writeln('아래 링크를 복사해 로고스온 재생목록의 ’가져오기’에 붙여넣으세요.')
      ..write(deepLink(name, videos));
    return buf.toString();
  }

  /// Parses a deep link or shared text. Returns null when nothing valid is found.
  static ({String name, List<VideoItem> videos})? parse(String input) {
    final text = input.trim();
    if (text.isEmpty) return null;
    final m = RegExp(r'logoson://playlist\?[^\s]*?d=([A-Za-z0-9_\-+/=]+)').firstMatch(text);
    String? data = m?.group(1);
    if (data == null && RegExp(r'^[A-Za-z0-9_\-]+$').hasMatch(text)) data = text;
    if (data == null) return null;
    try {
      var b64 = data.replaceAll('-', '+').replaceAll('_', '/');
      while (b64.length % 4 != 0) {
        b64 += '=';
      }
      final decoded = jsonDecode(utf8.decode(base64.decode(b64)));
      if (decoded is! Map) return null;
      final list = decoded['l'];
      if (list is! List) return null;
      final videos = <VideoItem>[];
      for (final raw in list) {
        if (raw is! Map) continue;
        final url = (raw['u'] as String?) ?? '';
        final title = (raw['t'] as String?) ?? '';
        if (url.isEmpty || title.isEmpty) continue;
        videos.add(VideoItem(
          title: title,
          date: (raw['d'] as String?) ?? '',
          url: url,
          thumbnail: (raw['h'] as String?) ?? '',
          seq: (raw['s'] as String?) ?? '',
          category: (raw['c'] as String?) ?? '',
          detailUrl: (raw['p'] as String?) ?? '',
          source: (raw['o'] as String?) ?? 'logos',
        ));
      }
      if (videos.isEmpty) return null;
      final name = ((decoded['n'] as String?) ?? '').trim();
      return (name: name.isEmpty ? '가져온 재생목록' : name, videos: videos);
    } catch (_) {
      return null;
    }
  }
}

/// 5.26.210: minimal QR encoder (byte mode, ECC level M, versions 1–20), pure Dart.
class QrCode210 {
  QrCode210._(this.version, this.size, this.modules);

  final int version;
  final int size;
  final List<List<bool>> modules;

  // ECC level M: [ec codewords per block, g1 blocks, g1 data, g2 blocks, g2 data]
  static const List<List<int>> _eccM = [
    [],
    [10, 1, 16, 0, 0],
    [16, 1, 28, 0, 0],
    [26, 1, 44, 0, 0],
    [18, 2, 32, 0, 0],
    [24, 2, 43, 0, 0],
    [16, 4, 27, 0, 0],
    [18, 4, 31, 0, 0],
    [22, 2, 38, 2, 39],
    [22, 3, 36, 2, 37],
    [26, 4, 43, 1, 44],
    [30, 1, 50, 4, 51],
    [22, 6, 36, 2, 37],
    [22, 8, 37, 1, 38],
    [24, 4, 40, 5, 41],
    [24, 5, 41, 5, 42],
    [28, 7, 45, 3, 46],
    [28, 10, 46, 1, 47],
    [26, 9, 43, 4, 44],
    [26, 3, 44, 11, 45],
    [26, 3, 41, 13, 42],
  ];

  static const List<List<int>> _align = [
    [],
    [],
    [6, 18],
    [6, 22],
    [6, 26],
    [6, 30],
    [6, 34],
    [6, 22, 38],
    [6, 24, 42],
    [6, 26, 46],
    [6, 28, 50],
    [6, 30, 54],
    [6, 32, 58],
    [6, 34, 62],
    [6, 26, 46, 66],
    [6, 26, 48, 70],
    [6, 26, 50, 74],
    [6, 30, 54, 78],
    [6, 30, 56, 82],
    [6, 30, 58, 86],
    [6, 34, 62, 90],
  ];

  static int _dataCodewords(int v) {
    final e = _eccM[v];
    return e[1] * e[2] + e[3] * e[4];
  }

  /// Returns null when [text] is too long for version 20-M.
  static QrCode210? encode(String text) {
    final bytes = utf8.encode(text);
    var version = 0;
    for (var v = 1; v <= 20; v++) {
      final countBits = v < 10 ? 8 : 16;
      if (4 + countBits + bytes.length * 8 <= _dataCodewords(v) * 8) {
        version = v;
        break;
      }
    }
    if (version == 0) return null;
    final data = _dataCodewordsFor(bytes, version);
    final all = _addEcc(data, version);
    final qr = _Builder(version);
    qr.drawFunctionPatterns();
    qr.drawCodewords(all);
    var best = 0;
    var bestPenalty = 1 << 30;
    for (var mask = 0; mask < 8; mask++) {
      qr.applyMask(mask);
      qr.drawFormat(mask);
      final p = qr.penalty();
      if (p < bestPenalty) {
        bestPenalty = p;
        best = mask;
      }
      qr.applyMask(mask); // undo (XOR is involutive)
    }
    qr.applyMask(best);
    qr.drawFormat(best);
    return QrCode210._(version, qr.size, qr.modules);
  }

  static List<int> _dataCodewordsFor(List<int> bytes, int version) {
    final bits = <int>[];
    void put(int value, int len) {
      for (var i = len - 1; i >= 0; i--) {
        bits.add((value >> i) & 1);
      }
    }

    put(0x4, 4);
    put(bytes.length, version < 10 ? 8 : 16);
    for (final b in bytes) {
      put(b, 8);
    }
    final capacity = _dataCodewords(version) * 8;
    final remaining = capacity - bits.length;
    put(0, remaining < 4 ? remaining : 4);
    while (bits.length % 8 != 0) {
      bits.add(0);
    }
    final out = <int>[];
    for (var i = 0; i < bits.length; i += 8) {
      var b = 0;
      for (var j = 0; j < 8; j++) {
        b = (b << 1) | bits[i + j];
      }
      out.add(b);
    }
    var pad = 0xEC;
    while (out.length < _dataCodewords(version)) {
      out.add(pad);
      pad = pad == 0xEC ? 0x11 : 0xEC;
    }
    return out;
  }

  static int _gfMul(int x, int y) {
    var z = 0;
    for (var i = 7; i >= 0; i--) {
      z = (z << 1) ^ ((z >> 7) * 0x11D);
      z ^= ((y >> i) & 1) * x;
    }
    return z & 0xFF;
  }

  static List<int> _rsDivisor(int degree) {
    final result = List<int>.filled(degree, 0);
    result[degree - 1] = 1;
    var root = 1;
    for (var i = 0; i < degree; i++) {
      for (var j = 0; j < degree; j++) {
        result[j] = _gfMul(result[j], root);
        if (j + 1 < degree) result[j] ^= result[j + 1];
      }
      root = _gfMul(root, 0x02);
    }
    return result;
  }

  static List<int> _rsRemainder(List<int> data, List<int> divisor) {
    final result = List<int>.filled(divisor.length, 0, growable: true);
    for (final b in data) {
      final factor = b ^ result[0];
      result.removeAt(0);
      result.add(0);
      for (var i = 0; i < result.length; i++) {
        result[i] ^= _gfMul(divisor[i], factor);
      }
    }
    return result;
  }

  static List<int> _addEcc(List<int> data, int version) {
    final e = _eccM[version];
    final ecLen = e[0];
    final divisor = _rsDivisor(ecLen);
    final blocks = <List<int>>[];
    final eccs = <List<int>>[];
    var k = 0;
    for (var i = 0; i < e[1] + e[3]; i++) {
      final len = i < e[1] ? e[2] : e[4];
      final block = data.sublist(k, k + len);
      k += len;
      blocks.add(block);
      eccs.add(_rsRemainder(block, divisor));
    }
    final out = <int>[];
    var maxLen = 0;
    for (final b in blocks) {
      if (b.length > maxLen) maxLen = b.length;
    }
    for (var i = 0; i < maxLen; i++) {
      for (final b in blocks) {
        if (i < b.length) out.add(b[i]);
      }
    }
    for (var i = 0; i < ecLen; i++) {
      for (final b in eccs) {
        out.add(b[i]);
      }
    }
    return out;
  }
}

class _Builder {
  _Builder(this.version) : size = version * 4 + 17 {
    modules = List.generate(size, (_) => List<bool>.filled(size, false));
    isFunction = List.generate(size, (_) => List<bool>.filled(size, false));
  }

  final int version;
  final int size;
  late final List<List<bool>> modules;
  late final List<List<bool>> isFunction;

  void _set(int x, int y, bool dark) {
    modules[y][x] = dark;
    isFunction[y][x] = true;
  }

  void drawFunctionPatterns() {
    for (var i = 0; i < size; i++) {
      _set(6, i, i % 2 == 0);
      _set(i, 6, i % 2 == 0);
    }
    _finder(3, 3);
    _finder(size - 4, 3);
    _finder(3, size - 4);
    final pos = QrCode210._align[version];
    final n = pos.length;
    for (var i = 0; i < n; i++) {
      for (var j = 0; j < n; j++) {
        if ((i == 0 && j == 0) || (i == 0 && j == n - 1) || (i == n - 1 && j == 0)) continue;
        _alignment(pos[i], pos[j]);
      }
    }
    drawFormat(0);
    _version();
  }

  void _finder(int cx, int cy) {
    for (var dy = -4; dy <= 4; dy++) {
      for (var dx = -4; dx <= 4; dx++) {
        final dist = dx.abs() > dy.abs() ? dx.abs() : dy.abs();
        final x = cx + dx;
        final y = cy + dy;
        if (x >= 0 && x < size && y >= 0 && y < size) {
          _set(x, y, dist != 2 && dist != 4);
        }
      }
    }
  }

  void _alignment(int cx, int cy) {
    for (var dy = -2; dy <= 2; dy++) {
      for (var dx = -2; dx <= 2; dx++) {
        final d = dx.abs() > dy.abs() ? dx.abs() : dy.abs();
        _set(cx + dx, cy + dy, d != 1);
      }
    }
  }

  void drawFormat(int mask) {
    final data = mask; // ECC level M = 0b00
    var rem = data;
    for (var i = 0; i < 10; i++) {
      rem = (rem << 1) ^ ((rem >> 9) * 0x537);
    }
    final bits = ((data << 10) | rem) ^ 0x5412;
    bool bit(int i) => ((bits >> i) & 1) != 0;
    for (var i = 0; i <= 5; i++) {
      _set(8, i, bit(i));
    }
    _set(8, 7, bit(6));
    _set(8, 8, bit(7));
    _set(7, 8, bit(8));
    for (var i = 9; i < 15; i++) {
      _set(14 - i, 8, bit(i));
    }
    for (var i = 0; i < 8; i++) {
      _set(size - 1 - i, 8, bit(i));
    }
    for (var i = 8; i < 15; i++) {
      _set(8, size - 15 + i, bit(i));
    }
    _set(8, size - 8, true);
  }

  void _version() {
    if (version < 7) return;
    var rem = version;
    for (var i = 0; i < 12; i++) {
      rem = (rem << 1) ^ ((rem >> 11) * 0x1F25);
    }
    final bits = (version << 12) | rem;
    for (var i = 0; i < 18; i++) {
      final dark = ((bits >> i) & 1) != 0;
      final a = size - 11 + i % 3;
      final b = i ~/ 3;
      _set(a, b, dark);
      _set(b, a, dark);
    }
  }

  void drawCodewords(List<int> data) {
    var i = 0;
    for (var right = size - 1; right >= 1; right -= 2) {
      if (right == 6) right = 5;
      for (var vert = 0; vert < size; vert++) {
        for (var j = 0; j < 2; j++) {
          final x = right - j;
          final upward = ((right + 1) & 2) == 0;
          final y = upward ? size - 1 - vert : vert;
          if (!isFunction[y][x] && i < data.length * 8) {
            modules[y][x] = ((data[i >> 3] >> (7 - (i & 7))) & 1) != 0;
            i++;
          }
        }
      }
    }
  }

  void applyMask(int mask) {
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        if (isFunction[y][x]) continue;
        final bool invert;
        switch (mask) {
          case 0:
            invert = (x + y) % 2 == 0;
          case 1:
            invert = y % 2 == 0;
          case 2:
            invert = x % 3 == 0;
          case 3:
            invert = (x + y) % 3 == 0;
          case 4:
            invert = (x ~/ 3 + y ~/ 2) % 2 == 0;
          case 5:
            invert = x * y % 2 + x * y % 3 == 0;
          case 6:
            invert = (x * y % 2 + x * y % 3) % 2 == 0;
          default:
            invert = ((x + y) % 2 + x * y % 3) % 2 == 0;
        }
        if (invert) modules[y][x] = !modules[y][x];
      }
    }
  }

  int penalty() {
    var result = 0;
    for (var pass = 0; pass < 2; pass++) {
      for (var a = 0; a < size; a++) {
        var runColor = false;
        var runLen = 0;
        final history = List<int>.filled(7, 0);
        for (var b = 0; b < size; b++) {
          final color = pass == 0 ? modules[a][b] : modules[b][a];
          if (color == runColor) {
            runLen++;
            if (runLen == 5) {
              result += 3;
            } else if (runLen > 5) {
              result++;
            }
          } else {
            _addHistory(runLen, history);
            if (!runColor) result += _finderPenalty(history) * 40;
            runColor = color;
            runLen = 1;
          }
        }
        result += _terminate(runColor, runLen, history) * 40;
      }
    }
    for (var y = 0; y < size - 1; y++) {
      for (var x = 0; x < size - 1; x++) {
        final c = modules[y][x];
        if (c == modules[y][x + 1] && c == modules[y + 1][x] && c == modules[y + 1][x + 1]) {
          result += 3;
        }
      }
    }
    var dark = 0;
    for (final row in modules) {
      for (final c in row) {
        if (c) dark++;
      }
    }
    final total = size * size;
    final k = ((dark * 20 - total * 10).abs() + total - 1) ~/ total - 1;
    result += k * 10;
    return result;
  }

  void _addHistory(int runLen, List<int> history) {
    if (history[0] == 0) runLen += size;
    for (var i = history.length - 1; i > 0; i--) {
      history[i] = history[i - 1];
    }
    history[0] = runLen;
  }

  int _terminate(bool color, int runLen, List<int> history) {
    if (color) {
      _addHistory(runLen, history);
      runLen = 0;
    }
    runLen += size;
    _addHistory(runLen, history);
    return _finderPenalty(history);
  }

  int _finderPenalty(List<int> h) {
    final n = h[1];
    final core = n > 0 && h[2] == n && h[3] == n * 3 && h[4] == n && h[5] == n;
    return (core && h[0] >= n * 4 && h[6] >= n ? 1 : 0) +
        (core && h[6] >= n * 4 && h[0] >= n ? 1 : 0);
  }
}

/// Draws a QR matrix with a quiet zone. Always black on white for scanning.
class QrCodeView extends StatelessWidget {
  const QrCodeView({super.key, required this.text, this.size = 220});
  final String text;
  final double size;

  @override
  Widget build(BuildContext context) {
    final qr = QrCode210.encode(text);
    if (qr == null) {
      return Padding(
        padding: const EdgeInsets.all(12),
        child: Text(
          '목록이 길어 QR로 담을 수 없어요. 링크 복사를 이용해 주세요.',
          key: const ValueKey('playlist-qr-too-long'),
          textAlign: TextAlign.center,
          style: TextStyle(color: context.logos.secondary),
        ),
      );
    }
    return Container(
      key: const ValueKey('playlist-qr'),
      width: size,
      height: size,
      color: Colors.white,
      child: CustomPaint(painter: _QrPainter(qr)),
    );
  }
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.qr);
  final QrCode210 qr;

  @override
  void paint(Canvas canvas, Size size) {
    final n = qr.size + 8;
    final cell = size.width / n;
    final paint = Paint()..color = Colors.black;
    for (var y = 0; y < qr.size; y++) {
      for (var x = 0; x < qr.size; x++) {
        if (qr.modules[y][x]) {
          canvas.drawRect(
            Rect.fromLTWH((x + 4) * cell, (y + 4) * cell, cell + 0.3, cell + 0.3),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _QrPainter oldDelegate) => oldDelegate.qr != qr;
}

/// 5.26.210: share sheet for one playlist (text link copy · QR).
Future<void> showPlaylistShareSheet(BuildContext context, UserPlaylist playlist) {
  final link = PlaylistShareCodec.deepLink(playlist.name, playlist.videos);
  final text = PlaylistShareCodec.shareText(playlist.name, playlist.videos);
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (sheet) {
      final c = sheet.logos;
      var showQr = false;
      return StatefulBuilder(
        builder: (sheet, refresh) => SafeArea(
          child: SingleChildScrollView(
            key: const ValueKey('playlist-share-sheet'),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '재생목록 공유 · ${playlist.name}',
                  style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: c.ink),
                ),
                const SizedBox(height: 4),
                Text('총 ${playlist.videos.length}편',
                    style: TextStyle(fontSize: 13, color: c.secondary)),
                const SizedBox(height: 12),
                SelectableText(link, key: const ValueKey('playlist-share-link'), maxLines: 3),
                const SizedBox(height: 12),
                FilledButton.icon(
                  key: const ValueKey('playlist-share-copy'),
                  style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
                  icon: const Icon(Icons.link_rounded),
                  label: const Text('링크·목록 복사'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: text));
                    if (!sheet.mounted) return;
                    ScaffoldMessenger.of(sheet)
                      ..clearSnackBars()
                      ..showSnackBar(const SnackBar(content: Text('재생목록 링크를 복사했어요.')));
                  },
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  key: const ValueKey('playlist-share-qr-toggle'),
                  style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
                  icon: const Icon(Icons.qr_code_2_rounded),
                  label: Text(showQr ? 'QR 코드 닫기' : 'QR 코드 보기'),
                  onPressed: () => refresh(() => showQr = !showQr),
                ),
                if (showQr) ...[
                  const SizedBox(height: 12),
                  Center(child: QrCodeView(text: link)),
                  const SizedBox(height: 6),
                  Text(
                    '받는 분이 링크를 복사해 로고스온 ’가져오기’에 붙여넣으면 돼요.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12.5, color: c.secondary),
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

/// 5.26.210: paste a shared link/text and save it as a new playlist.
Future<void> showPlaylistImportDialog(BuildContext context) async {
  final state = AppStateScope.of(context);
  final ctrl = TextEditingController();
  try {
    final clip = await Clipboard.getData(Clipboard.kTextPlain);
    final clipText = clip?.text ?? '';
    if (clipText.contains('logoson://playlist')) ctrl.text = clipText;
  } catch (_) {}
  if (!context.mounted) return;
  String? error;
  await showDialog<void>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, refresh) {
        final parsed = PlaylistShareCodec.parse(ctrl.text);
        return AlertDialog(
          title: const Text('재생목록 가져오기'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('playlist-import-field'),
                controller: ctrl,
                minLines: 2,
                maxLines: 5,
                onChanged: (_) => refresh(() => error = null),
                decoration: const InputDecoration(hintText: '공유받은 링크나 글을 붙여넣으세요'),
              ),
              const SizedBox(height: 8),
              if (parsed != null)
                Text(
                  '’${parsed.name}’ · 총 ${parsed.videos.length}편',
                  key: const ValueKey('playlist-import-preview'),
                ),
              if (error != null)
                Text(error!, style: TextStyle(color: Theme.of(d).colorScheme.error)),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('취소')),
            FilledButton(
              key: const ValueKey('playlist-import-confirm'),
              onPressed: () async {
                final p = PlaylistShareCodec.parse(ctrl.text);
                if (p == null) {
                  refresh(() => error = '로고스온 재생목록 링크를 찾지 못했어요.');
                  return;
                }
                final created = await state.createPlaylist(p.name);
                if (created != null) await state.addVideosToPlaylist(created.id, p.videos);
                if (d.mounted) Navigator.pop(d);
                if (context.mounted) {
                  ScaffoldMessenger.of(context)
                    ..clearSnackBars()
                    ..showSnackBar(SnackBar(
                      content: Text(created == null
                          ? '재생목록을 가져오지 못했어요.'
                          : '’${p.name}’ 재생목록을 가져왔어요 (${p.videos.length}편).'),
                    ));
                }
              },
              child: const Text('내 재생목록으로 가져오기'),
            ),
          ],
        );
      },
    ),
  );
}

/// Preview sheet shown when a logoson://playlist link opens the app.
Future<void> showPlaylistLinkPreview(BuildContext context, String link) async {
  final parsed = PlaylistShareCodec.parse(link);
  if (parsed == null) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(const SnackBar(content: Text('재생목록 링크를 읽지 못했어요.')));
    return;
  }
  final state = AppStateScope.of(context);
  final ok = await showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('공유받은 재생목록', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Text('’${parsed.name}’ · 총 ${parsed.videos.length}편'),
            const SizedBox(height: 12),
            FilledButton(
              key: const ValueKey('playlist-link-import'),
              style: FilledButton.styleFrom(minimumSize: const Size(48, 48)),
              onPressed: () => Navigator.pop(sheet, true),
              child: const Text('내 재생목록으로 가져오기'),
            ),
          ],
        ),
      ),
    ),
  );
  if (ok != true) return;
  final created = await state.createPlaylist(parsed.name);
  if (created != null) await state.addVideosToPlaylist(created.id, parsed.videos);
}
