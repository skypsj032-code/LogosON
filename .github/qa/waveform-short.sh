#!/usr/bin/env bash
set -euo pipefail
PKG=yonsei_church.yonsei.tv.mod
APK=qa-apk/church_tv_mod_pip_background_recording.apk
OLD_APK=qa-old/church_tv_mod_pip_background_recording.apk
adb root || true
adb wait-for-device
adb shell settings put secure immersive_mode_confirmations confirmed || true
adb install -r "$OLD_APK"
mkdir -p qa16
trap 'adb logcat -d -v threadtime > qa16/logcat.txt 2>/dev/null || true; adb exec-out screencap -p > qa16/final-screen.png 2>/dev/null || true' EXIT
adb logcat -c || true
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS || true
adb shell dumpsys deviceidle whitelist +"$PKG" >/dev/null 2>&1 || true
mkdir -p qa8-apk
cp "$OLD_APK" qa8-apk/
adb shell am start -n "$PKG/com.church.recordmod.MobileHomeActivity" --es open_tab home
sleep 8
set +e
bash church-tv-mod/qa8_audio_record_playback.sh > qa16/record.log 2>&1
prep_status=$?
set -e
if [ ! -s qa8-content-uri.txt ];then
  tail -40 qa16/record.log
  echo "WAVE_SHORT_SOURCE_FAILED: $prep_status"
  exit 31
fi
URI=$(cat qa8-content-uri.txt)
test -n "$URI"
LEGACY_FILE=$(head -n1 qa8-saved-files.txt | tr -d '\r')
cp qa8-recorded-audio.bin qa16/legacy.m4a
python3 .github/qa/check-aac-audio.py qa16/legacy.m4a legacy
# Upgrade the same installation, retaining the old recording and its URI.
adb shell am force-stop "$PKG"
adb install -r "$APK"
adb shell dumpsys deviceidle whitelist +"$PKG" >/dev/null 2>&1 || true
adb shell am start -n "$PKG/com.church.recordmod.MobileHomeActivity" --es open_tab more
sleep 5
adb shell am start -n "$PKG/com.church.recordmod.AudioEditorActivity" \
  --es audio_editor_uri "$URI" --es audio_editor_name qa16-source.m4a
capture(){
  adb shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
  adb shell wm dismiss-keyguard >/dev/null 2>&1 || true
  bash .github/qa/ui-dump.sh /sdcard/qa16.xml qa16/ui.xml || true
  local wait_coords
  wait_coords=$(python3 .github/qa/system-ui-wait.py qa16/ui.xml)
  if [ -n "$wait_coords" ];then
    adb shell input tap $wait_coords
    sleep 3
    bash .github/qa/ui-dump.sh /sdcard/qa16.xml qa16/ui.xml || true
  fi
}
tap_text(){
  local wanted="$1" coords attempt
  for attempt in $(seq 1 10);do
    capture || true
    coords=$(python3 - "$wanted" <<'PY2'
import re,sys,xml.etree.ElementTree as ET
try: nodes=list(ET.parse('qa16/ui.xml').iter('node'))
except Exception: sys.exit(0)
if any('Viewing full screen' in n.attrib.get('text','') for n in nodes):
    targets=['Got it']
else: targets=[sys.argv[1]]
for needle in targets:
 for exact in (True,False):
  for node in nodes:
   values=[node.attrib.get('text',''),node.attrib.get('content-desc','')]
   if any((text==needle if exact else needle in text) for text in values):
    b=[int(v) for v in re.findall(r'\d+',node.attrib.get('bounds',''))]
    if len(b)==4 and b[2]>b[0] and b[3]>b[1]:
     print(('DISMISS' if needle=='Got it' else 'TARGET'),(b[0]+b[2])//2,(b[1]+b[3])//2)
     sys.exit(0)
PY2
    )
    if [[ "$coords" == DISMISS* ]];then
      adb shell input tap ${coords#DISMISS }; sleep 2; continue
    elif [[ "$coords" == TARGET* ]];then
      adb shell input tap ${coords#TARGET }; sleep 2; return
    fi
    sleep 2
  done
  echo "QA16_MISSING_UI: $wanted";exit 81
}
for n in $(seq 1 40);do
  capture || true
  grep -q '파형 분석 완료' qa16/ui.xml && break
  if grep -q '파형 분석 실패' qa16/ui.xml;then echo QA16_PROBE_FAILED;exit 90;fi
  sleep 2
done
grep -q '파형 분석 완료' qa16/ui.xml || { echo QA16_AUDIO_ANALYSIS_FAILED;exit 82; }
grep -q '소리 감지' qa16/ui.xml || { echo QA16_LEGACY_SILENT_WAVEFORM;exit 92; }
python3 - <<'PY2'
import re,subprocess,xml.etree.ElementTree as ET
labels=[n.get('text','') for n in ET.parse('qa16/ui.xml').iter('node')]
end=next(s for s in labels if s.startswith('끝 '))
m=re.search(r'(\d+):(\d+):(\d+)\.(\d+)',end)
assert m, f'could not read selection end: {end}'
h,minute,second,ms=map(int,m.groups()); shown=h*3600+minute*60+second+ms/1000
data=subprocess.check_output(['ffmpeg','-v','error','-i','qa16/legacy.m4a','-ac','1','-ar','44100','-f','s16le','-'])
actual=len(data)/2/44100
assert abs(shown-actual)<.4, f'legacy duration loses audio: shown={shown}, actual={actual}'
print('QA16_LEGACY_FULL_DURATION_PASS',shown,actual)
PY2
echo QA16_LEGACY_ACTUAL_PCM_WAVEFORM_PASS
# The persistent transport must be visible without scrolling. Older grouped
# recordings are repaired into a temporary playable file for preview.
tap_text '▶ 재생'
for n in $(seq 1 45);do
  capture || true
  grep -q 'Ⅱ 일시정지' qa16/ui.xml && break
  sleep 2
done
grep -q 'Ⅱ 일시정지' qa16/ui.xml || { echo QA16_LEGACY_PREVIEW_FAILED;exit 96; }
tap_text 'Ⅱ 일시정지'
capture
grep -q '이어 듣기' qa16/ui.xml || { echo QA16_PREVIEW_PAUSE_FAILED;exit 98; }
adb shell "find /data/user/0/$PKG/cache -name 'logos_trim_*.m4a' -type f" | tr -d '\r' > qa16/preview-path.txt
test -s qa16/preview-path.txt || { echo QA16_LEGACY_PREVIEW_COPY_MISSING;exit 97; }
adb pull "$(head -n1 qa16/preview-path.txt)" qa16/preview.m4a >/dev/null
python3 .github/qa/check-aac-audio.py qa16/preview.m4a standard
echo QA16_LEGACY_PREVIEW_AND_PAUSE_PASS
# Explicitly relaunch the legacy Intro while the editor is in use. It must not
# open a fresh Home now or from its old delayed callback.
adb shell am start -n "$PKG/yonsei_church.yonsei.tv.view.Intro.IntroActivity"
sleep 8
capture
grep -q '음악 파형 편집' qa16/ui.xml || { echo QA16_INTRO_OVERLAID_EDITOR;exit 91; }
echo QA16_INTRO_REENTRY_GUARD_PASS
tap_text '원본 파일 NotebookLM으로 보내기'
capture
grep -q '원본 전체를 보낼까요' qa16/ui.xml || { echo QA16_NO_ORIGINAL_CONFIRMATION;exit 83; }
tap_text '취소'
tap_text '시작 00:00:00.000'
adb shell input text '00:00:01.000'
tap_text '적용'
tap_text '이전 편집으로 돌아가기'
capture
grep -q '시작 00:00:00.000' qa16/ui.xml || { echo QA16_UNDO_FAILED;exit 99; }
tap_text '다음 편집으로 다시 실행'
capture
grep -q '시작 00:00:01.000' qa16/ui.xml || { echo QA16_REDO_FAILED;exit 100; }
echo QA16_UNDO_REDO_PASS
tap_text '선택 구간 저장 후 NotebookLM으로 보내기'
capture
grep -q '선택 구간을 먼저 저장해 주세요' qa16/ui.xml || { echo QA16_SELECTION_GUARD_FAILED;exit 84; }
tap_text '취소'
tap_text '선택 구간 저장'
for n in $(seq 1 40);do
  capture || true
  grep -q '저장 완료' qa16/ui.xml && break
  sleep 2
done
grep -q '저장 완료' qa16/ui.xml || { echo QA16_CLIP_SAVE_FAILED;exit 85; }
grep -q '편집본 NotebookLM으로 보내기' qa16/ui.xml || { echo QA16_SAVED_CLIP_NOT_READY;exit 86; }
adb shell 'find "/sdcard/Music/로고스박스 편집" -type f' | tr -d '\r' > qa16/clip-path.txt
test -s qa16/clip-path.txt
adb pull "$(head -n1 qa16/clip-path.txt)" qa16/legacy-clip.m4a >/dev/null
python3 .github/qa/check-aac-audio.py qa16/legacy-clip.m4a standard
tap_text '시작 00:00:01.000'
adb shell input text '00:00:02.000'
tap_text '적용'
capture
grep -q '선택 구간 저장 후 NotebookLM으로 보내기' qa16/ui.xml || { echo QA16_STALE_CLIP_READY;exit 87; }
tap_text '선택 구간 저장 후 NotebookLM으로 보내기'
capture
grep -q '선택 구간을 먼저 저장해 주세요' qa16/ui.xml || { echo QA16_STALE_CLIP_NOT_GUARDED;exit 88; }
adb shell am start -n "$PKG/com.church.recordmod.RecordingLibraryActivity"
sleep 3
capture
grep -q 'qa16-source_편집_' qa16/ui.xml || { echo QA16_EDITED_AUDIO_NOT_IN_LIBRARY;exit 89; }
echo QA16_EDIT_AND_SHARE_GUARDS_PASS
# Record again with the upgraded APK, keeping the original synthetic legacy
# file. Select the new file and MediaStore ID explicitly, not the older one.
adb shell am force-stop "$PKG"
adb shell 'rm -rf "/sdcard/Music/로고스박스 편집"' || true
rm -f qa8-content-uri.txt qa8-saved-files.txt qa8-recorded-audio.bin
cp "$APK" qa8-apk/
adb shell am start -n "$PKG/com.church.recordmod.MobileHomeActivity" --es open_tab home
sleep 5
set +e
bash church-tv-mod/qa8_audio_record_playback.sh > qa16/new-record.log 2>&1
new_status=$?
set -e
if [ ! -s qa8-saved-files.txt ] || [ ! -s qa8-media-audio.txt ];then
  tail -60 qa16/new-record.log
  echo "QA16_NEW_RECORD_FAILED: $new_status";exit 93
fi
NEW_FILE=$(python3 - "$LEGACY_FILE" <<'PY2'
from pathlib import Path
import sys
paths=[s.strip() for s in Path('qa8-saved-files.txt').read_text().splitlines()]
paths=[p for p in paths if p and p!=sys.argv[1] and '로고스박스 편집' not in p]
assert paths, 'new recording file not found'
print(paths[-1])
PY2
)
adb pull "$NEW_FILE" qa16/new-record.m4a >/dev/null
python3 .github/qa/check-aac-audio.py qa16/new-record.m4a standard
NEW_URI=$(python3 - "$URI" <<'PY2'
from pathlib import Path
import re,sys
old=int(sys.argv[1].rsplit('/',1)[1])
ids=[]
for line in Path('qa8-media-audio.txt').read_text(errors='replace').splitlines():
 if '_음성_' in line:
  m=re.search(r'\b_id=(\d+)',line)
  if m and int(m.group(1))!=old:ids.append(int(m.group(1)))
assert ids, 'new MediaStore audio ID not found'
print('content://media/external/audio/media/'+str(max(ids)))
PY2
)
adb shell am start -n "$PKG/com.church.recordmod.AudioEditorActivity" \
  --es audio_editor_uri "$NEW_URI" --es audio_editor_name qa16-new.m4a
for n in $(seq 1 40);do
  capture || true
  grep -q '파형 분석 완료' qa16/ui.xml && break
  if grep -q '파형 분석 실패' qa16/ui.xml;then echo QA16_NEW_PROBE_FAILED;exit 94;fi
  sleep 2
done
grep -q '파형 분석 완료' qa16/ui.xml && grep -q '소리 감지' qa16/ui.xml || { echo QA16_NEW_SILENT_WAVEFORM;exit 95; }
echo QA16_NEW_CAPTURE_ACTUAL_PCM_WAVEFORM_PASS
