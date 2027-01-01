#!/usr/bin/env bash
set -euo pipefail
# Runs only on a disposable Android emulator with the QA HLS server on port 8765.
PKG=yonsei_church.yonsei.tv.mod
APK=qa-apk/church_tv_mod_pip_background_recording.apk
adb root || true
adb wait-for-device
adb shell settings put secure immersive_mode_confirmations confirmed || true
adb install -r "$APK"
adb shell dumpsys deviceidle whitelist +"$PKG" >/dev/null 2>&1 || true
trap 'adb logcat -d -v threadtime > qa13-final-logcat.txt 2>/dev/null || true; if [ -n "${server:-}" ];then kill "$server" 2>/dev/null || true;fi' EXIT
adb shell am start -n "$PKG/com.church.recordmod.MobileHomeActivity" --es open_tab home
sleep 10
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS || true
adb reverse tcp:8765 tcp:8765
python3 church-tv-mod/qa6_continuous_stream.py --sample hls/sample.ts --port 8765 > qa13-server.log 2>&1 &
server=$!
trap 'adb logcat -d -v threadtime > qa13-final-logcat.txt 2>/dev/null || true; if [ -n "${server:-}" ];then kill "$server" 2>/dev/null || true;fi' EXIT
for n in $(seq 1 30);do
  curl -fsS http://127.0.0.1:8765/live.m3u8 >/dev/null 2>&1 && break
  sleep 1
done
adb shell 'rm -rf "/sdcard/Movies/연세중앙교회 녹화"; mkdir -p /sdcard/Movies; printf blocked > "/sdcard/Movies/연세중앙교회 녹화"'
adb shell am start-foreground-service -n "$PKG/com.church.recordmod.RecordingService" \
  -a com.church.recordmod.REC_START --es record_url http://127.0.0.1:8765/live.m3u8 \
  --es record_mode video --ei widget_duration_minutes 0
sleep 15
adb shell am startservice -n "$PKG/com.church.recordmod.RecordingService" -a com.church.recordmod.REC_STOP || true
for n in $(seq 1 50);do
  if ! adb shell dumpsys activity services | grep -q 'RecordingService';then break;fi
  sleep 2
done
adb shell "find /sdcard/Android/data/$PKG/files -type f -name 'capture_video_*' -size +512c" > qa13-preserved.txt
grep -q 'capture_video_' qa13-preserved.txt || { echo QA13_CAPTURE_NOT_PRESERVED;exit 61; }
adb shell dumpsys notification --noredact > qa13-notification.txt
grep -q '복구' qa13-notification.txt || { echo QA13_NO_RECOVERY_NOTICE;exit 62; }
adb shell 'rm -f "/sdcard/Movies/연세중앙교회 녹화"'
adb shell am start -n "$PKG/com.church.recordmod.RecordingLibraryActivity"
for n in $(seq 1 25);do
  sleep 3
  bash .github/qa/ui-dump.sh /sdcard/qa13-library.xml qa13-library.xml || true
  grep -q '복구하기' qa13-library.xml && break
  if grep -q "isn't responding" qa13-library.xml;then
    coords=$(python3 - <<'PY2'
import re,xml.etree.ElementTree as ET
for node in ET.parse('qa13-library.xml').iter('node'):
 if node.attrib.get('resource-id')=='android:id/aerr_close':
  a=[int(x) for x in re.findall(r'\d+',node.attrib.get('bounds',''))]
  if len(a)==4: print((a[0]+a[2])//2,(a[1]+a[3])//2)
PY2
    )
    if [ -z "$coords" ];then coords=$(python3 .github/qa/system-ui-wait.py qa13-library.xml || true); fi
    if [ -n "$coords" ];then adb shell input tap $coords;fi
    sleep 2
    adb shell am start -n "$PKG/com.church.recordmod.RecordingLibraryActivity"
    continue
  fi
  # The legacy TV app can relaunch its Intro once after BOOT_COMPLETED even
  # when a recording screen is open. Its suppression finishes Intro and the
  # main Home task resumes over the library task, so bring the library back.
  TOP=$(adb shell dumpsys activity activities | grep -m1 'topResumedActivity' || true)
  if ! printf '%s' "$TOP" | grep -q 'RecordingLibraryActivity';then
    adb shell am start -n "$PKG/com.church.recordmod.RecordingLibraryActivity" >/dev/null 2>&1 || true
  fi
done
grep -q '복구하기' qa13-library.xml || { echo QA13_RECOVERY_NOT_VISIBLE;exit 63; }
tap_text(){
  local wanted="$1" coords attempt
  for attempt in $(seq 1 10);do
    bash .github/qa/ui-dump.sh /sdcard/qa13-current.xml qa13-current.xml || true
    coords=$(python3 - "$wanted" <<'PY2'
import re,sys,xml.etree.ElementTree as ET
try: nodes=list(ET.parse('qa13-current.xml').iter('node'))
except Exception: sys.exit(0)
if any('Viewing full screen' in n.attrib.get('text','') for n in nodes):
    targets=['Got it']
else:
    targets=[sys.argv[1]]
for needle in targets:
 for exact in (True,False):
  for node in nodes:
   text=node.attrib.get('text','')
   if (text==needle if exact else needle in text):
    b=[int(v) for v in re.findall(r'\d+',node.attrib.get('bounds',''))]
    if len(b)==4 and b[2]>b[0] and b[3]>b[1]:
     print(('DISMISS' if needle=='Got it' else 'TARGET'),(b[0]+b[2])//2,(b[1]+b[3])//2)
     sys.exit(0)
PY2
    )
    if [[ "$coords" == DISMISS* ]];then
      adb shell input tap ${coords#DISMISS }
      sleep 2
      continue
    elif [[ "$coords" == TARGET* ]];then
      adb shell input tap ${coords#TARGET }
      sleep 3
      return
    fi
    sleep 2
  done
  echo "QA13_UI_ELEMENT_MISSING: $wanted";exit 64
}
tap_text '복구하기'
tap_text '영상 녹화'
tap_text '다시 저장'
for n in $(seq 1 30);do
  bash .github/qa/ui-dump.sh /sdcard/qa13-done.xml qa13-done.xml || true
  grep -q '녹화 원본을 저장했어요' qa13-done.xml && break
  sleep 2
done
grep -q '녹화 원본을 저장했어요' qa13-done.xml || { echo QA13_RESTORE_FAILED;exit 65; }
adb shell "find /sdcard/Android/data/$PKG/files -type f -name 'capture_video_*' -size +512c" > qa13-after.txt
if grep -q 'capture_video_' qa13-after.txt;then echo QA13_RAW_NOT_CLEANED_AFTER_SUCCESS;exit 66;fi
adb shell 'find "/sdcard/Movies/연세중앙교회 녹화" -type f' | tr -d '\r' > qa13-output-path.txt
test -s qa13-output-path.txt || { echo QA13_RESTORED_OUTPUT_MISSING;exit 67; }
adb pull "$(head -1 qa13-output-path.txt)" qa13-restored.mp4 >/dev/null
ffprobe -v error -show_entries stream=codec_type -of csv=p=0 qa13-restored.mp4 > qa13-streams.txt
grep -q '^video$' qa13-streams.txt && grep -q '^audio$' qa13-streams.txt || {
  echo QA13_RESTORED_TRACKS_MISSING;exit 68;
}
echo QA13_PRESERVE_RESTORE_AND_TRACKS_PASS
