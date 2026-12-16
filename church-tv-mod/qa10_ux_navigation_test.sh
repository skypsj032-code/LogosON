#!/usr/bin/env bash
set -euo pipefail
PKG=yonsei_church.yonsei.tv.mod
APK=qa10-apk/church_tv_mod_pip_background_recording.apk
adb root || true
adb wait-for-device
adb install -r "$APK"
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS || true
adb logcat -c || true

screenshot(){
  local activity="$1" name="$2" seconds="$3"
  adb shell am start -n "$PKG/$activity"
  sleep "$seconds"
  adb shell uiautomator dump "/sdcard/qa10-$name.xml" >/dev/null 2>&1 || true
  adb exec-out cat "/sdcard/qa10-$name.xml" > "qa10-$name.xml" || true
  adb exec-out screencap -p > "qa10-$name.png"
  test -s "qa10-$name.png"
}
screenshot com.church.recordmod.MobileHomeActivity home 7
for label in '홈' '라이브' '보관함' '영상 검색';do
  grep -q "$label" qa10-home.xml || { echo "QA10_NAV_MISSING $label";exit 20; }
done
echo "QA10_HOME_FOUR_TAB_NAV_PASS"
# Tap app controls by their accessibility labels.
tap_menu() {
  local xy
  xy=$(python3 - "$1" "$2" <<'PY'
import re
import sys
from xml.etree import ElementTree as ET
root=ET.parse(sys.argv[1]).getroot()
for n in root.iter("node"):
 if n.attrib.get("content-desc")==sys.argv[2]:
  a,b,c,d=map(int,re.findall(r"\d+",n.attrib["bounds"]))
  print((a+c)//2,(b+d)//2)
  break
PY
  )
  test -n "$xy"
  adb shell input tap $xy
}
tap_menu qa10-home.xml '영상 검색 탭'
sleep 2
adb shell uiautomator dump /sdcard/qa10-more.xml >/dev/null 2>&1 || true
adb exec-out cat /sdcard/qa10-more.xml > qa10-more.xml || true
adb exec-out screencap -p > qa10-more.png
grep -q '둘러보기' qa10-more.xml || { echo QA10_MORE_NAV_DID_NOT_SWITCH;exit 21; }
grep -q '교회주보' qa10-more.xml || { echo QA10_CHURCH_GUIDE_MISSING;exit 21; }
adb shell input swipe 570 1800 560 610 450
sleep 2
adb shell uiautomator dump /sdcard/qa10-more.xml >/dev/null 2>&1 || true
adb exec-out cat /sdcard/qa10-more.xml > qa10-more.xml || true
tap_menu qa10-more.xml '음성 편집·말씀 정리'
sleep 2
adb shell uiautomator dump /sdcard/qa10-more-tools.xml >/dev/null 2>&1 || true
adb exec-out cat /sdcard/qa10-more-tools.xml > qa10-more-tools.xml || true
adb exec-out screencap -p > qa10-more-tools.png
grep -q '음성·음악 편집' qa10-more-tools.xml || { echo QA10_MORE_TOOLS_MISSING;exit 21; }
screenshot com.church.recordmod.RecordingLibraryActivity library 4
grep -q '내 보관함' qa10-library.xml || { echo QA10_LIBRARY_MISSING;exit 22; }
grep -q '영상 검색' qa10-library.xml || { echo QA10_SHARED_NAV_MISSING;exit 23; }
screenshot com.church.recordmod.SettingsActivity settings 3
grep -q '화면' qa10-settings.xml || { echo QA10_SETTINGS_MISSING;exit 24; }
screenshot com.church.recordmod.AudioEditorActivity editor 3
grep -q '선택 구간 저장' qa10-editor.xml || { echo QA10_EDITOR_SAVE_MISSING;exit 25; }
# Explicit naming only; no automatic modal when opening the library or player.
if grep -q '녹화 파일 이름 정하기' qa10-library.xml;then
  echo QA10_UNEXPECTED_GLOBAL_NAMING_MODAL;exit 26
fi
adb shell am start -n "$PKG/com.church.recordmod.RecordingNameActivity" \
  --es rename_uri 'content://media/external/video/media/1' \
  --es rename_name 'QA10_sample.mp4' \
  --es rename_mime video/mp4
sleep 2
adb shell uiautomator dump /sdcard/qa10-rename.xml >/dev/null 2>&1 || true
adb exec-out cat /sdcard/qa10-rename.xml > qa10-rename.xml || true
adb exec-out screencap -p > qa10-rename.png
grep -q '파일 이름 변경' qa10-rename.xml || { echo QA10_RENAME_VIEW_MISSING;exit 27; }
# Native player must have a compact, understandable set of controls.
URL=http://127.0.0.1:8765/live.m3u8
python3 church-tv-mod/qa6_continuous_stream.py --sample hls/sample.ts --port 8765 > qa10-server.log 2>&1 &
SERVER_PID=$!
trap 'kill "$SERVER_PID" 2>/dev/null || true' EXIT
for n in $(seq 1 20);do
  if curl -fsS --max-time 2 "$URL" >/dev/null;then break;fi
  sleep 1
done
adb reverse tcp:8765 tcp:8765
adb shell am start -n "$PKG/com.church.recordmod.MobilePlayerActivity" --es liveUrl "$URL"
sleep 8
adb shell uiautomator dump /sdcard/qa10-player.xml >/dev/null 2>&1 || true
adb exec-out cat /sdcard/qa10-player.xml > qa10-player.xml || true
adb exec-out screencap -p > qa10-player.png
for label in '듣기 모드' '라이브 녹화' '재생 옵션';do
  grep -q "$label" qa10-player.xml || { echo "QA10_PLAYER_CONTROL_MISSING $label";exit 28; }
done
adb logcat -d -v threadtime > qa10-app-logcat.txt
if grep -A 22 'FATAL EXCEPTION' qa10-app-logcat.txt | grep -q "$PKG";then
  echo QA10_APP_CRASH_FOUND;exit 29
fi
echo QA10_FOUR_TABS_LIBRARY_SETTINGS_EDITOR_PLAYER_UI_PASS
