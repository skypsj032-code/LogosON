import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logosbox_app/services/app_updater.dart';
import 'package:logosbox_app/services/worship_reminder_213.dart';
import 'package:logosbox_app/widgets/whats_new_dialog.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kt = 'android/app/src/main/kotlin/com/church/logosbox/logosbox_app';

String _read(String path) => File(path).readAsStringSync();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('5.26.213 version and update.json', () {
    test('release is 5.26.213 (11070); wear unchanged', () {
      expect(kCurrentReleaseVersion, '5.26.225');
      final notes = kWhatsNewNotes['5.26.213']!.join(' ');
      expect(notes, contains('빠른 이어듣기'));
      expect(notes, contains('오늘·다음 예배'));
      expect(notes, contains('예배 10분 전 알림'));
      expect(_read('pubspec.yaml'), contains('version: 5.26.225+11082'));
      final props = _read('../church-tv-mod/logosbox_version.properties');
      expect(props, contains('versionCode=11082'));
      expect(props, contains('versionName=5.26.225'));
      expect(props, contains('wearVersionName=5.26.27'));
      expect(whatsNewVersionsSince('5.26.211'), ['5.26.225', '5.26.224', '5.26.223', '5.26.222', '5.26.221', '5.26.220', '5.26.219', '5.26.218', '5.26.217', '5.26.216', '5.26.215', '5.26.214', '5.26.213']);
    });

    test('update.json publishes QA-verified 5.26.211 with unchanged keys', () {
      final raw = _read('../docs/update.json');
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      expect(decoded.keys.toList(), [
        'versionName',
        'versionCode',
        'driveFileId',
        'downloadUrl',
        'sha256',
        'notes',
        'changelog',
      ]);
      final m = UpdateManifest.parse(raw)!;
      expect(m.versionName, '5.26.219');
      expect(m.versionCode, 11076);
      expect(m.driveFileId, '1cSDDqpsBZI3bJMWqxmNBtY6K9i10qKpI');
      expect(m.sha256, 'b5e1551deb7d6494491472f7a70409e7336ca7355172bbb23828e7b69e61445a');
      expect(
        decoded['downloadUrl'],
        'https://drive.google.com/uc?export=download&id=1cSDDqpsBZI3bJMWqxmNBtY6K9i10qKpI',
      );
      final changelog = decoded['changelog'] as List;
      expect((changelog.first as Map)['version'], '5.26.219');
    });
  });

  group('5.26.213 home widgets', () {
    test('manifest registers both widget receivers and reminder receiver', () {
      final manifest = _read('android/app/src/main/AndroidManifest.xml');
      expect(manifest, contains('.QuickPlayWidgetProvider213'));
      expect(manifest, contains('.WorshipScheduleWidgetProvider213'));
      expect(manifest, contains('.WorshipReminderReceiver213'));
      expect(manifest, contains('@xml/widget_quick_play_213_info'));
      expect(manifest, contains('@xml/widget_worship_schedule_213_info'));
      expect(
        'android.appwidget.action.APPWIDGET_UPDATE'.allMatches(manifest).length,
        greaterThanOrEqualTo(5),
      );
      final reminder = manifest.substring(manifest.indexOf('.WorshipReminderReceiver213'));
      expect(reminder, contains('android.intent.action.BOOT_COMPLETED'));
    });

    test('widget providers, layouts and dark colors exist', () {
      final quick = _read('$_kt/QuickPlayWidgetProvider213.kt');
      expect(quick, contains('class QuickPlayWidgetProvider213'));
      expect(quick, contains('flutter.logosbox.resume_map'));
      expect(quick, contains('widget_resume'));
      expect(quick, contains('WIDGET213_TOGGLE'));
      final sched = _read('$_kt/WorshipScheduleWidgetProvider213.kt');
      expect(sched, contains('class WorshipScheduleWidgetProvider213'));
      expect(sched, contains('"live"'));
      expect(sched, contains('setChronometer'));
      for (final f in [
        'android/app/src/main/res/layout/widget_quick_play_213.xml',
        'android/app/src/main/res/layout/widget_worship_schedule_213.xml',
        'android/app/src/main/res/xml/widget_quick_play_213_info.xml',
        'android/app/src/main/res/xml/widget_worship_schedule_213_info.xml',
        'android/app/src/main/res/values/widget213_colors.xml',
        'android/app/src/main/res/values-night/widget213_colors.xml',
      ]) {
        expect(File(f).existsSync(), isTrue, reason: f);
      }
      final layout = _read('android/app/src/main/res/layout/widget_quick_play_213.xml');
      expect(layout, contains('widget213_quick_toggle'));
      expect(layout, contains('android:layout_height="48dp"'));
    });

    test('media session publishes playback state to the quick-play widget', () {
      final media = _read('$_kt/MediaControlSession.kt');
      expect(media, contains('QuickPlayState213.publish('));
      expect(media, contains('QuickPlayState213.clear('));
      expect(media, contains('WidgetPlayback213.register('));
    });

    test('widget routes open continue listening', () {
      final main = _read('$_kt/MainActivity.kt');
      expect(main, contains('"widget_resume"'));
      expect(main, contains('"widget_toggle"'));
      expect(_read('lib/app.dart'), contains('_openWidgetResume213'));
    });
  });

  group('5.26.213 worship timetable', () {
    test('official times are used', () {
      String hhmm(WorshipSlot213 s) =>
          '${s.hour.toString().padLeft(2, '0')}:${s.minute.toString().padLeft(2, '0')}';
      final byName = {for (final s in kWorshipSlots213) s.name: hhmm(s)};
      expect(byName['새벽예배'], '05:10');
      expect(byName['주일 1부 예배'], '07:50');
      expect(byName['주일 2부 예배'], '09:50');
      expect(byName['주일 3부 예배'], '12:40');
      expect(byName['주일 4부 예배'], '15:40');
      expect(byName['주일 5부 예배'], '19:20');
      expect(byName['수요 1부 예배'], '14:30');
      expect(byName['수요 2부 예배'], '19:10');
      expect(byName['금요철야예배'], '20:40');
      final native = _read('$_kt/WorshipScheduleWidgetProvider213.kt');
      for (final t in ['5, 10', '7, 50', '9, 50', '12, 40', '15, 40', '19, 20', '14, 30', '19, 10', '20, 40']) {
        expect(native, contains(t), reason: t);
      }
    });

    test('next worship and next reminder', () {
      // Sunday 2026-12-27 06:00 -> 주일 1부 07:50.
      final sundayMorning = DateTime(2026, 12, 27, 6, 0);
      expect(sundayMorning.weekday, DateTime.sunday);
      final next = nextWorship213(sundayMorning);
      expect(next.slot.name, '주일 1부 예배');
      expect(next.start, DateTime(2026, 12, 27, 7, 50));

      final sundayReminder = nextReminder213(WorshipReminderCategory213.sunday, sundayMorning);
      expect(sundayReminder.reminderAt, DateTime(2026, 12, 27, 7, 40));

      // After the reminder time of 1부 but before its start, next Sunday reminder is 2부.
      final afterLead = nextReminder213(
        WorshipReminderCategory213.sunday,
        DateTime(2026, 12, 27, 7, 45),
      );
      expect(afterLead.slot.name, '주일 2부 예배');

      // Monday noon -> next dawn Tuesday 05:10, reminder 05:00.
      final monday = DateTime(2026, 12, 28, 12, 0);
      final dawn = nextReminder213(WorshipReminderCategory213.dawn, monday);
      expect(dawn.reminderAt, DateTime(2026, 12, 29, 5, 0));
      final wed = nextWorship213(DateTime(2026, 12, 30, 10, 0));
      expect(wed.slot.name, '수요 1부 예배');
      final fri = nextReminder213(WorshipReminderCategory213.friday, monday);
      expect(fri.reminderAt, DateTime(2027, 1, 1, 20, 30));
    });

    test('reminder time labels', () {
      final now = DateTime(2026, 12, 27, 6, 0);
      expect(formatReminderTime213(DateTime(2026, 12, 27, 7, 40), now), '오늘 오전 7:40');
      expect(formatReminderTime213(DateTime(2026, 12, 28, 5, 0), now), '내일 오전 5:00');
      expect(formatReminderTime213(DateTime(2026, 12, 30, 19, 0), now), '수요일 오후 7:00');
      // 5.26.221: a Sunday that is neither today nor tomorrow reads '주일'.
      final thu = DateTime(2026, 12, 31, 6, 0);
      expect(formatReminderTime213(DateTime(2027, 1, 3, 7, 40), thu), '주일 오전 7:40');
      expect(formatReminderTime213(DateTime(2027, 1, 2, 19, 0), thu), '토요일 오후 7:00');
    });
  });

  group('5.26.213 reminder scheduler safety', () {
    test('exact alarms fall back to inexact and never require the permission', () {
      final s = _read('$_kt/WorshipReminderScheduler213.kt');
      expect(s, contains('canScheduleExactAlarms()'));
      expect(s, contains('setAndAllowWhileIdle'));
      expect(s, contains('SecurityException'));
      expect(s, contains('LEAD_MS = 10L * 60L * 1000L'));
      expect(s, contains('putExtra("logoson_route", "live")'));
      expect(s, contains('라이브 바로 열기'));
      expect(s, contains('notificationsAllowed'));
      final r = _read('$_kt/WorshipReminderScheduler213.kt');
      expect(r, contains('Intent.ACTION_BOOT_COMPLETED'));
      expect(r, contains('rescheduleAll'));
    });
  });

  group('5.26.213 reminder settings UI', () {
    const channel = MethodChannel('logoson/worship213');
    final calls = <MethodCall>[];
    final enabled = <String, bool>{
      'sunday': false,
      'wednesday': false,
      'friday': false,
      'dawn': false,
    };

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      calls.clear();
      for (final k in enabled.keys) {
        enabled[k] = false;
      }
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'setEnabled') {
          final args = Map<Object?, Object?>.from(call.arguments as Map);
          enabled[args['category'].toString()] = args['enabled'] == true;
        }
        if (call.method == 'testNotification') return true;
        return {
          'enabled': Map<String, bool>.from(enabled),
          'notificationsAllowed': true,
          'exactAlarmsAllowed': true,
        };
      });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    testWidgets('four category switches, default OFF, individual toggle', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: WorshipReminderSettingsCard213(now: () => DateTime(2026, 12, 27, 6, 0)),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      // Compact one-line tile; switches live in the bottom sheet.
      expect(find.text('예배 10분 전 알림'), findsOneWidget);
      expect(find.text('꺼짐 · 예배별 설정'), findsOneWidget);
      expect(find.byType(SwitchListTile), findsNothing);
      await tester.tap(find.byKey(const ValueKey('worship-reminder-213-tile')));
      await tester.pumpAndSettle();
      expect(find.byType(WorshipReminderSheet213), findsOneWidget);
      for (final label in ['주일예배', '수요예배', '금요철야/기도회', '새벽예배']) {
        expect(find.text(label), findsOneWidget);
      }
      final switches = tester.widgetList<SwitchListTile>(find.byType(SwitchListTile)).toList();
      expect(switches.length, 4);
      expect(switches.every((s) => s.value == false), isTrue);
      expect(find.textContaining('다음 알림 예정: 오늘 오전 7:40'), findsOneWidget);
      expect(find.text('알림 미리 보기'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('worship-reminder-213-wednesday')));
      await tester.pumpAndSettle();
      final set = calls.where((c) => c.method == 'setEnabled').toList();
      expect(set.length, 1);
      expect((set.single.arguments as Map)['category'], 'wednesday');
      expect((set.single.arguments as Map)['enabled'], true);
      final after = tester.widgetList<SwitchListTile>(find.byType(SwitchListTile)).toList();
      expect(after.where((s) => s.value).length, 1);

      await tester.tap(find.byKey(const ValueKey('worship-reminder-213-test')));
      await tester.pumpAndSettle();
      expect(calls.any((c) => c.method == 'testNotification'), isTrue);
      expect(find.text('미리 보기 알림을 보냈어요.'), findsOneWidget);
      // Closing the sheet refreshes the tile summary.
      Navigator.of(tester.element(find.byType(WorshipReminderSheet213))).pop();
      await tester.pumpAndSettle();
      expect(find.text('켜짐 1개 · 수요예배'), findsOneWidget);
      debugDefaultTargetPlatformOverride = null;
    });

    testWidgets('worship guide shows the reminder section instead of settings', (tester) async {
      expect(_read('lib/screens/settings_screen.dart'), isNot(contains('WorshipReminderSettingsCard213(')));
      final guide = _read('lib/screens/church_guide_screen.dart');
      expect(guide, contains('WorshipReminderSettingsCard213('));
      expect(guide, contains("'worship-reminder-button'"));
    });
  });

  group('5.26.213 protected rules', () {
    test('permissions, backup allowlist, bottom tabs', () {
      const perm = 'android.permission.REQUEST_INSTALL_PACKAGES';
      expect(_read('android/app/src/direct/AndroidManifest.xml'), contains(perm));
      expect(_read('android/app/src/main/AndroidManifest.xml'), isNot(contains(perm)));
      expect(_read('android/app/src/playstore/AndroidManifest.xml'), isNot(contains(perm)));
      for (final f in ['backup_rules.xml', 'data_extraction_rules.xml']) {
        expect(_read('android/app/src/main/res/xml/$f'), isNot(contains('<exclude')));
      }
    });
  });
}
