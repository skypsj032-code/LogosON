#!/usr/bin/env bash
# Verifies visible recording controls on Home and the player, then records and
# saves an audio clip. UI trees come from ui-dump.sh (no accessibility idle wait).
# ui-dump.sh builds its tiny TreeDump helper APK on the runner when missing.
set -euo pipefail

PKG=yonsei_church.yonsei.tv.mod
APK=qa-apk/church_tv_mod_pip_background_recording.apk
URL=http://127.0.0.1:8765/live.m3u8
mkdir -p qa-audio-evidence
SERVER_PID=''
finish() {
  adb exec-out screencap -p > qa-audio-evidence/final.png 2>/dev/null || true
  adb logcat -d -v threadtime > qa-audio-evidence/logcat.txt 2>/dev/null || true
  if [ -n "$SERVER_PID" ]; then kill "$SERVER_PID" 2>/dev/null || true; fi
}
trap finish EXIT

dump_ui() {
  bash .github/qa/ui-dump.sh /sdcard/qa-audio.xml "qa-audio-evidence/$1.xml"
}
find_xy() {
  python3 - "$1" "$2" <<'PY'
import re, sys, xml.etree.ElementTree as ET
root = ET.parse('qa-audio-evidence/' + sys.argv[1] + '.xml').getroot()
for node in root.iter('node'):
    if node.attrib.get('text') == sys.argv[2]:
        a,b,c,d = map(int, re.findall(r'\d+', node.attrib['bounds']))
        if c > a and d > b:
            print((a+c)//2, (b+d)//2)
            break
PY
}
require_text() {
  local xy
  xy=$(find_xy "$1" "$2")
  if [ -z "$xy" ]; then
    echo "MISSING_VISIBLE_CONTROL: $2"
    exit 21
  fi
  echo "VISIBLE_CONTROL: $2"
}
tap_text() {
  local xy
  xy=$(find_xy "$1" "$2")
  if [ -z "$xy" ]; then echo "MISSING_TAP_TARGET: $2"; exit 22; fi
  adb shell input tap $xy
}

adb root || true
adb wait-for-device
adb install -r "$APK"
adb shell pm clear "$PKG" >/dev/null
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS || true
adb shell dumpsys deviceidle whitelist +"$PKG" >/dev/null 2>&1 || true
adb shell am start -n "$PKG/com.church.recordmod.MobileHomeActivity"
sleep 8
dump_ui home
require_text home '녹화'
require_text home '녹음'

python3 church-tv-mod/qa6_continuous_stream.py --sample hls/sample.ts --port 8765 > qa-audio-evidence/server.log 2>&1 &
SERVER_PID=$!
for n in $(seq 1 30); do
  if curl -fsS --max-time 2 "$URL" >/dev/null; then break; fi
  sleep 1
done
curl -fsS --max-time 2 "$URL" >/dev/null
adb reverse tcp:8765 tcp:8765
adb shell am start -n "$PKG/com.church.recordmod.MobilePlayerActivity" --es liveUrl "$URL"
sleep 9
dump_ui player-before
require_text player-before '녹음'
tap_text player-before '녹음'
sleep 18
dump_ui player-recording
require_text player-recording '저장'
tap_text player-recording '저장'
sleep 1
dump_ui stop-dialog
require_text stop-dialog '중지하고 저장'
tap_text stop-dialog '중지하고 저장'

for n in $(seq 1 50); do
  adb shell 'find /sdcard/Music -type f \( -name "*.m4a" -o -name "*.aac" \)' > qa-audio-evidence/files.txt 2>/dev/null || true
  if [ -s qa-audio-evidence/files.txt ] && ! adb shell dumpsys activity services | grep -q 'RecordingService'; then break; fi
  sleep 2
done
test -s qa-audio-evidence/files.txt
file=$(head -n1 qa-audio-evidence/files.txt | tr -d '\r')
adb pull "$file" qa-audio-evidence/recorded.bin >/dev/null
ffprobe -v error -show_entries stream=codec_type,codec_name -show_entries format=duration -of json qa-audio-evidence/recorded.bin > qa-audio-evidence/ffprobe.json
python3 - <<'PY'
import json
with open('qa-audio-evidence/ffprobe.json') as f:
    media=json.load(f)
assert any(s.get('codec_type')=='audio' for s in media.get('streams',[])), 'Saved file has no audio track'
assert float(media.get('format',{}).get('duration',0)) > 0.5, 'Saved audio is empty'
print('VISIBLE_AUDIO_BUTTON_RECORDS_AND_SAVES: PASS')
PY
