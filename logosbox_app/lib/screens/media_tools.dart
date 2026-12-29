import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../services/app_state.dart';
import '../theme/logos_tokens.dart';
import '../services/network_guard.dart';
import '../widgets/sanctuary_widgets.dart';
import 'package:video_player/video_player.dart';


const _media = MethodChannel('com.church.logosbox/native_engine');

class OfflineButton extends StatefulWidget {
  const OfflineButton({super.key, required this.url, required this.title});
  final String url, title;
  @override
  State<OfflineButton> createState() => _OfflineButtonState();
}

class _OfflineButtonState extends State<OfflineButton> {
  bool busy = false;
  Future<void> save() async {
    // 5.26.208: ask before downloading on mobile data.
    if (!await NetworkGuard.instance.confirmIfCellular(action: '저장')) return;
    if (!mounted) return;
    final url = widget.url, title = widget.title;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('바로 저장'),
        content: Text('$title\n\n모바일 데이터가 사용될 수 있어요. 저장이 끝날 때까지 앱을 열어 두세요.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: const Text('취소')),
          TextButton(onPressed: () => Navigator.pop(d, true), child: const Text('저장')),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    setState(() => busy = true);
    String? result;
    try {
      result = await _media.invokeMethod<String>('downloadMedia', {'url': url, 'title': title});
    } on PlatformException {
      result = 'error';
    }
    if (!mounted) return;
    setState(() => busy = false);
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
      SnackBar(
        content: Text(switch (result) {
          'ok' => '저장 완료 · 보관함에서 새로고침해 주세요.',
          'wifiOnly' => 'Wi-Fi에 연결한 뒤 다시 시도해 주세요.',
          'unsupported' => '다운로드 가능한 파일 형식이 아니에요.',
          'size' => '2GB를 넘는 파일은 저장할 수 없어요.',
          _ => '저장하지 못했어요. 연결 상태와 저장 공간을 확인해 주세요.',
        }),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
        icon: const Icon(Icons.download),
        label: Text(busy ? '저장 중…' : '바로 저장 · 앱을 연 상태에서'),
        onPressed: busy ? null : save,
      );
}

class AudioEditor extends StatefulWidget {
  const AudioEditor({super.key, required this.uri, required this.title, required this.duration});
  final Uri uri;
  final String title;
  final int duration;
  @override
  State<AudioEditor> createState() => _AudioEditorState();
}

class _AudioEditorState extends State<AudioEditor> {
  late final VideoPlayerController player = VideoPlayerController.contentUri(widget.uri);
  late final TextEditingController outputName = TextEditingController(text: '편집 · ${widget.title}');
  late RangeValues range = RangeValues(0, widget.duration.toDouble());
  final List<RangeValues> _undo = [];
  final List<RangeValues> _redo = [];
  double _zoom = 1.0;
  bool _isMp3 = false;
  List<int>? bins;
  bool failed = false, saving = false, playing = false;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    try {
      await player.initialize();
      if (!mounted) return;
      player.addListener(stopAtEnd);
      final format = await _media.invokeMapMethod<String, dynamic>(
        'probeAudioFormat',
        {'uri': widget.uri.toString()},
      );
      final values = await _media.invokeListMethod<int>('audioPeaks', {'uri': widget.uri.toString()});
      if (mounted) {
        setState(() {
          _isMp3 = format?['isMp3'] == true;
          bins = values;
          failed = values == null;
        });
      }
    } catch (_) {
      if (mounted) setState(() => failed = true);
    }
  }

  void stopAtEnd() {
    if (playing && (player.value.isCompleted || player.value.position.inMilliseconds >= range.end.round())) {
      setState(() => playing = false);
      player.pause();
    }
  }

  @override
  void dispose() {
    player.removeListener(stopAtEnd);
    player.dispose();
    outputName.dispose();
    super.dispose();
  }

  String time(double ms) {
    final rounded = ms.round();
    return '${Duration(milliseconds: rounded).toString().split('.').first}.${(rounded % 1000).toString().padLeft(3, '0')}';
  }

  void _pushRange(RangeValues next) {
    if (next == range) return;
    setState(() {
      _undo.add(range);
      if (_undo.length > 50) _undo.removeAt(0);
      _redo.clear();
      range = next;
    });
  }

  void _undoRange() {
    if (_undo.isEmpty) return;
    setState(() {
      _redo.add(range);
      range = _undo.removeLast();
    });
  }

  void _redoRange() {
    if (_redo.isEmpty) return;
    setState(() {
      _undo.add(range);
      range = _redo.removeLast();
    });
  }

  Future<void> preview() async {
    if (playing) {
      setState(() => playing = false);
      await player.pause();
      return;
    }
    final mainPlayback = AppStateScope.maybeOf(context)?.playback;
    if (mainPlayback != null && mainPlayback.isPlaying) {
      await mainPlayback.togglePlayPause();
      if (!mounted) return;
    }
    await player.seekTo(Duration(milliseconds: range.start.round()));
    if (!mounted) return;
    setState(() => playing = true);
    await player.play();
  }

  Future<Map<String, String>?> _askMp3Tags(String defaultTitle) async {
    final titleCtrl = TextEditingController(text: defaultTitle);
    final artistCtrl = TextEditingController();
    final albumCtrl = TextEditingController();
    final yearCtrl = TextEditingController(text: DateTime.now().year.toString());
    final genreCtrl = TextEditingController(text: '설교');
    final trackCtrl = TextEditingController();
    try {
      return await showDialog<Map<String, String>>(
        context: context,
        builder: (d) => AlertDialog(
          scrollable: true,
          title: const Text('파일 정보 입력 (선택)'),
          content: SingleChildScrollView(child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: titleCtrl, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: '제목')),
              TextField(controller: artistCtrl, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: '아티스트 / 설교자')),
              TextField(controller: albumCtrl, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: '앨범 / 예배')),
              TextField(controller: yearCtrl, keyboardType: TextInputType.number, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: '연도')),
              TextField(controller: genreCtrl, textInputAction: TextInputAction.next, decoration: const InputDecoration(labelText: '장르')),
              TextField(controller: trackCtrl, keyboardType: TextInputType.number, textInputAction: TextInputAction.done, decoration: const InputDecoration(labelText: '트랙 번호')),
            ],
          )),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('취소')),
            TextButton(onPressed: () => Navigator.pop(d, const <String, String>{}), child: const Text('건너뛰기')),
            FilledButton(
              onPressed: () => Navigator.pop(d, {
                'title': titleCtrl.text.trim(),
                'artist': artistCtrl.text.trim(),
                'album': albumCtrl.text.trim(),
                'year': yearCtrl.text.trim(),
                'genre': genreCtrl.text.trim(),
                'track': trackCtrl.text.trim(),
              }),
              child: const Text('적용 저장'),
            ),
          ],
        ),
      );
    } finally {
      titleCtrl.dispose();
      artistCtrl.dispose();
      albumCtrl.dispose();
      yearCtrl.dispose();
      genreCtrl.dispose();
      trackCtrl.dispose();
    }
  }

  Future<void> save() async {
    final chosenName = outputName.text.trim().isEmpty ? '편집 · ${widget.title}' : outputName.text.trim();
    Map<String, String>? tags;
    if (_isMp3) {
      tags = await _askMp3Tags(chosenName);
      if (tags == null || !mounted) return;
    }
    setState(() => saving = true);
    try {
      await _media.invokeMethod<String>('trimAudio', {
        'uri': widget.uri.toString(),
        'title': chosenName,
        'start': range.start.round(),
        'end': range.end.round(),
        if (tags != null && tags.isNotEmpty) 'tags': tags,
      });
      if (mounted) {
        ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
          const SnackBar(content: Text('저장 완료 · 보관함과 음악 폴더에 편집본을 추가했어요.')),
        );
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
          const SnackBar(content: Text('저장에 실패했어요. 구간과 저장 공간을 확인해 주세요.')),
        );
      }
    }
  }

  Widget adjust(bool start) {
    final v = start ? range.start : range.end;
    return Row(
      children: [
        Expanded(child: Text('${start ? "시작" : "끝"} ${time(v)}')),
        for (final step in [-100, 100])
          TextButton(
            onPressed: playing || saving
                ? null
                : () {
                    final x = (v + step)
                        .clamp(start ? 0.0 : range.start, start ? range.end : widget.duration.toDouble())
                        .toDouble();
                    _pushRange(start ? RangeValues(x, range.end) : RangeValues(range.start, x));
                  },
            child: Text(step < 0 ? '−0.1초' : '+0.1초'),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: context.logos.canvas,
        body: Column(children: [
          SanctuaryHeader(
            title: _isMp3 ? '녹음 구간 · 정보 편집' : '녹음 구간 편집',
            onBack: () => Navigator.of(context).maybePop(),
          ),
          Expanded(child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Text(widget.title),
            const SizedBox(height: 12),
            TextField(
              controller: outputName,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: '저장 파일 이름',
                isDense: true,
              ),
            ),
            const SizedBox(height: 18),
            if (failed)
              const Text('파형을 읽지 못했어요. 지원되는 녹음 파일(M4A·MP3)을 선택해 주세요.')
            else if (bins == null) ...[
              const LinearProgressIndicator(),
              const Text('파형 분석 중…'),
            ] else ...[
              Row(
                children: [
                  Text('확대 ${_zoom.toInt()}x'),
                  const Spacer(),
                  TextButton(
                    onPressed: _zoom > 1 ? () => setState(() => _zoom = (_zoom / 2).clamp(1.0, 8.0)) : null,
                    child: const Text('− 축소'),
                  ),
                  TextButton(
                    onPressed: _zoom < 8 ? () => setState(() => _zoom = (_zoom * 2).clamp(1.0, 8.0)) : null,
                    child: const Text('+ 확대'),
                  ),
                  TextButton(
                    onPressed: _zoom != 1 ? () => setState(() => _zoom = 1.0) : null,
                    child: const Text('전체'),
                  ),
                ],
              ),
              LayoutBuilder(
                builder: (_, box) => SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: box.maxWidth * _zoom,
                    height: 132,
                    child: CustomPaint(
                        painter: _Wave(
                          bins!,
                          range,
                          widget.duration,
                          selected: context.logos.accent,
                          rest: context.logos.tertiary,
                        ),
                      ),
                  ),
                ),
              ),
              RangeSlider(
                values: range,
                max: widget.duration.toDouble(),
                onChanged: playing || saving ? null : _pushRange,
              ),
              adjust(true),
              adjust(false),
              Row(
                children: [
                  TextButton.icon(
                    onPressed: !playing && !saving && _undo.isNotEmpty ? _undoRange : null,
                    icon: const Icon(Icons.undo, size: 18),
                    label: const Text('실행 취소'),
                  ),
                  TextButton.icon(
                    onPressed: !playing && !saving && _redo.isNotEmpty ? _redoRange : null,
                    icon: const Icon(Icons.redo, size: 18),
                    label: const Text('다시 실행'),
                  ),
                ],
              ),
              Text(
                _isMp3
                    ? '원본은 그대로 두고 선택한 구간과 ID3v2.3 태그를 새 MP3 파일로 저장해요.'
                    : '원본은 그대로 두고 선택한 구간을 새 M4A 파일로 저장해요.',
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: saving || range.end - range.start < 250 ? null : preview,
                child: Text(playing ? '정지' : '선택 구간 듣기'),
              ),
              FilledButton(
                onPressed: saving || playing || range.end - range.start < 250 ? null : save,
                child: Text(saving ? '저장 중…' : '선택 구간 저장'),
              ),
            ],
          ],
        )),
        ]),
      );
}

class _Wave extends CustomPainter {
  _Wave(
    this.bins,
    this.range,
    this.duration, {
    required this.selected,
    required this.rest,
  });
  final List<int> bins;
  final RangeValues range;
  final int duration;
  final Color selected;
  final Color rest;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeWidth = (size.width / bins.length).clamp(1.0, 8.0);
    for (int i = 0; i < bins.length; i++) {
      final t = (i + 0.5) / bins.length;
      final h = bins[i] / 32768 * size.height / 2;
      paint.color = t * duration >= range.start && t * duration <= range.end
          ? selected
          : rest;
      canvas.drawLine(
        Offset(t * size.width, size.height / 2 - h),
        Offset(t * size.width, size.height / 2 + h),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_Wave old) =>
      old.range != range || old.bins != bins || old.selected != selected || old.rest != rest;
}
