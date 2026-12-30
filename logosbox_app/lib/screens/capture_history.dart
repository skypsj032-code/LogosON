import '../widgets/tab_swipe_navigation.dart';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../theme/logos_tokens.dart';
import '../widgets/sanctuary_widgets.dart';

class CaptureHistory extends StatefulWidget {
  const CaptureHistory({super.key});
  @override
  State<CaptureHistory> createState()=>_History();
}
class _History extends State<CaptureHistory> {
  late final entries = load();
  Future<List> load() async {
    const bridge = MethodChannel('com.church.logosbox/native_engine');
    final raw = await bridge.invokeMethod<String>('captureHistory');
    return (jsonDecode(raw ?? '[]') as List).reversed.toList();
  }
  static const labels = {'saved':'저장 완료','partial':'일부 저장','spaceSaved':'공간 부족 · 일부 저장','noSpace':'공간 부족',
    'wifiOnly':'Wi-Fi 확인 필요','recoverable':'복구 가능','recovered':'복구 완료','offline':'방송 종료','discarded':'저장 취소','empty':'수신 데이터 없음','unsupported':'지원하지 않는 방송'};
  @override
  Widget build(BuildContext context)=>SwipeBackRegion(child: Scaffold(
    backgroundColor: context.logos.canvas,
    body: Column(children: [
      SanctuaryHeader(title: '녹음·녹화 기록', onBack: () => Navigator.of(context).maybePop()),
      Expanded(child: FutureBuilder<List>(future: entries,builder: (context,snap){
      if(snap.hasError) return const Center(child: Text('기록을 읽지 못했어요.'));
      if(!snap.hasData) return const SanctuaryVideoListSkeleton(count: 3);
      if(snap.data!.isEmpty) return const Center(child:Text('아직 완료된 저장 작업이 없어요.'));
      return ListView(padding: const EdgeInsets.all(16),children:[
        const Text('최근 30건 · 수신 불안정 시간과 실제 누락 구간은 다를 수 있어요.'),
        for(final r in snap.data!)
          Card(child:ListTile(
            leading: Icon(r['kind']=='audio'?Icons.graphic_eq_rounded:Icons.videocam),
            title: Text("${r['source']} · ${labels[r['result']]??'저장 실패'}"),
            subtitle: Text([
              DateTime.fromMillisecondsSinceEpoch(r['start']).toString().split('.').first,
              "경과 ${Duration(milliseconds:r['end']-r['start']).toString().split('.').first} · 수신 ${(r['bytes']/1048576).toStringAsFixed(1)} MB",
              if(r['gaps']!='') "수신 불안정\n${r['gaps']}"
            ].join('\n')),
          )),
      ]);
    })),
    ]),
  ));
}
