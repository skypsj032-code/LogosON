import 'package:material_ui/material_ui.dart';
import 'live_alarm.dart';

Future<void> scheduleAudio(BuildContext context, String title, String url) =>
    manageLiveAlarm(context, saved: {'kind':'play','title':title,'url':url});
