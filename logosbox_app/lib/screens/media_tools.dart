import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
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
    final url = widget.url, title = widget.title;
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
      title: const Text('오프라인 저장'),
      content: Text('$title\n\n모바일 데이터가 사용될 수 있어요. 저장이 끝날 때까지 앱을 열어 두세요.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(d), child: const Text('취소')),
        TextButton(onPressed: () => Navigator.pop(d,true), child: const Text('저장')),
      ],
    ));
    if (!mounted || ok != true) return;
    setState(() => busy = true);
    String? result;
    try {
      result = await _media.invokeMethod<String>('downloadMedia', {'url':url,'title':title});
    } on PlatformException { result = 'error'; }
    if (!mounted) return;
    setState(() => busy = false);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(switch (result) {
      'ok' => '저장 완료 · 보관함에서 새로고침해 주세요.',
      'wifiOnly' => 'Wi-Fi에 연결한 뒤 다시 시도해 주세요.',
      'unsupported' => '다운로드 가능한 파일 형식이 아니에요.',
      'size' => '2GB를 넘는 파일은 저장할 수 없어요.',
      _ => '저장하지 못했어요. 연결 상태와 저장 공간을 확인해 주세요.',
    })));
  }
  @override
  Widget build(BuildContext context) => OutlinedButton.icon(
    icon: const Icon(Icons.download), label: Text(busy ? '저장 중…' : '바로 저장 · 앱을 연 상태에서'),
    onPressed: busy ? null : save);
}

class AudioEditor extends StatefulWidget {
  const AudioEditor({super.key,required this.uri,required this.title,required this.duration});
  final Uri uri;
  final String title;
  final int duration;
  @override
  State<AudioEditor> createState() => _AudioEditorState();
}

class _AudioEditorState extends State<AudioEditor> {
  late final VideoPlayerController player = VideoPlayerController.contentUri(widget.uri);
  late RangeValues range = RangeValues(0, widget.duration.toDouble());
  List<int>? bins;
  bool failed = false, saving = false, playing = false;
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    try {
      await player.initialize();
      if (!mounted) return;
      player.addListener(stopAtEnd);
      final values = await _media.invokeListMethod<int>('audioPeaks', {'uri':widget.uri.toString()});
      if (mounted) setState(() { bins = values; failed = values == null; });
    } catch (_) { if (mounted) setState(() => failed = true); }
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
    super.dispose();
  }
  String time(double ms) => Duration(milliseconds: ms.round()).toString().split('.').first +
      '.' + (ms.round()%1000).toString().padLeft(3,'0');
  Future<void> preview() async {
    if (playing) {
      setState(() => playing = false);
      await player.pause();
      return;
    }
    await player.seekTo(Duration(milliseconds: range.start.round()));
    if (!mounted) return;
    setState(() => playing = true);
    await player.play();
  }
  Future<void> save() async {
    setState(() => saving = true);
    try {
      await _media.invokeMethod<String>('trimAudio', {
        'uri':widget.uri.toString(),'title':widget.title,
        'start':range.start.round(),'end':range.end.round(),
      });
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('저장 완료 · 보관함에 편집본을 추가했어요.')));
        Navigator.pop(context);
      }
    } catch (_) {
      if (mounted) {
        setState(() => saving = false);
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('저장에 실패했어요. 구간과 저장 공간을 확인해 주세요.')));
      }
    }
  }
  void change(RangeValues v) => setState(() => range = v);
  Widget adjust(bool start) {
    final v = start ? range.start : range.end;
    return Row(children: [
      Expanded(child: Text('${start ? "시작" : "끝"} ${time(v)}')),
      for (final step in [-100,100])
        TextButton(onPressed: playing || saving ? null : () {
          final x = (v + step).clamp(start ? 0.0 : range.start, start ? range.end : widget.duration.toDouble()).toDouble();
          change(start ? RangeValues(x,range.end) : RangeValues(range.start,x));
        }, child: Text(step < 0 ? '−0.1초' : '+0.1초')),
    ]);
  }
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('녹음 구간 편집')),
    body: ListView(padding: const EdgeInsets.all(18),children: [
      Text(widget.title),
      const SizedBox(height: 24),
      if (failed) const Text('파형을 읽지 못했어요. AAC 방식의 M4A 녹음 파일을 선택해 주세요.')
      else if (bins == null) ...[const LinearProgressIndicator(),const Text('파형 분석 중…')]
      else ...[
        SizedBox(height: 132, child: CustomPaint(painter: _Wave(bins!,range,widget.duration))),
        RangeSlider(values: range,max: widget.duration.toDouble(),onChanged: playing || saving ? null : change),
        adjust(true), adjust(false),
        const Text('원본은 그대로 두고 선택한 구간을 새 파일로 저장해요.'),
        OutlinedButton(onPressed: saving || range.end-range.start < 250 ? null : preview,
          child: Text(playing ? '정지' : '선택 구간 듣기')),
        FilledButton(onPressed: saving || playing || range.end-range.start < 250 ? null : save,
          child: Text(saving ? '저장 중…' : '선택 구간 저장')),
      ],
    ]));
}
class _Wave extends CustomPainter {
  _Wave(this.bins,this.range,this.duration);
  final List<int> bins;
  final RangeValues range;
  final int duration;
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..strokeWidth = size.width/bins.length;
    for (int i=0;i<bins.length;i++) {
      final t = (i+0.5)/bins.length;
      final h = bins[i]/32768 * size.height/2;
      paint.color = t*duration >= range.start && t*duration <= range.end ?
        const Color(0xff16766a) : const Color(0xffacb3b4);
      canvas.drawLine(Offset(t*size.width,size.height/2-h),Offset(t*size.width,size.height/2+h),paint);
    }
  }
  @override
  bool shouldRepaint(_Wave old) => old.range != range || old.bins != bins;
}
