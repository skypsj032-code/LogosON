#!/usr/bin/env bash
# Records an audio clip in the background and verifies the saved file and
# in-app playback screen. UI dumps use .github/qa/ui-dump.sh.
set -euo pipefail
PKG=yonsei_church.yonsei.tv.mod
URL=http://127.0.0.1:8765/live.m3u8
APK=qa8-apk/church_tv_mod_pip_background_recording.apk
python3 church-tv-mod/qa6_continuous_stream.py --sample hls/sample.ts --port 8765 > qa8-hls.log 2>&1 &
SERVER_PID=$!
trap 'kill "$SERVER_PID" 2>/dev/null || true' EXIT
for n in $(seq 1 30);do
 if curl -fsS --max-time 2 "http://127.0.0.1:8765/live.m3u8" > qa8-playlist.m3u8;then break;fi
 sleep 1
done
grep -q '#EXTM3U' qa8-playlist.m3u8
echo QA8_TEST_AUDIO_HLS_SERVER_READY

adb root || true
adb wait-for-device
adb reverse tcp:8765 tcp:8765
echo QA8_ADB_REVERSE_ACTIVE
adb reverse --list
adb install -r "$APK"
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS || true
adb logcat -c || true
echo QA8_AUDIO_STARTING
adb shell am start-foreground-service -n "$PKG/com.church.recordmod.RecordingService" \
  -a com.church.recordmod.REC_START --es record_url "$URL" \
  --es record_mode audio --ei widget_duration_minutes 0
adb shell input keyevent 26
sleep 15
adb shell dumpsys activity services > qa8-services-locked.txt || true
adb logcat -d -v brief > qa8-start-logcat.txt
grep 'RecordingService' qa8-services-locked.txt || true
adb shell input keyevent 26
adb shell am startservice -n "$PKG/com.church.recordmod.RecordingService" \
  -a com.church.recordmod.REC_STOP || true
for n in $(seq 1 50);do
 adb shell 'find /sdcard/Music -type f \( -name "*.m4a" -o -name "*.aac" -o -name "*.mp4" \)' > qa8-saved-files.txt 2>/dev/null || true
 if [ -s qa8-saved-files.txt ] && ! adb shell dumpsys activity services | grep -q 'RecordingService';then break;fi
 sleep 2
done
adb logcat -d -v threadtime > qa8-record-logcat.txt
adb shell dumpsys notification --noredact > qa8-notifications.txt || true
adb shell 'content query --uri content://media/external/audio/media --projection _id:_display_name:mime_type:duration:relative_path' > qa8-media-audio.txt || true
echo QA8_AUDIO_FILES
cat qa8-saved-files.txt
if [ ! -s qa8-saved-files.txt ];then
 echo QA8_M4A_AND_AAC_FILES_MISSING
 grep -E '녹화 저장 오류|M4A|MediaMuxer|MediaExtractor|ChurchRecorder|FATAL EXCEPTION' qa8-record-logcat.txt | tail -60 || true
 exit 73
fi
FILE=$(head -n1 qa8-saved-files.txt | tr -d '\r')
adb pull "$FILE" qa8-recorded-audio.bin >/dev/null
ffprobe -hide_banner -v error -show_entries stream=codec_type,codec_name,sample_rate,duration \
  -show_entries format=format_name,duration,size -of json qa8-recorded-audio.bin > qa8-audio-ffprobe.json
cat qa8-audio-ffprobe.json
python3 - <<'PY'
import json
data=json.load(open('qa8-audio-ffprobe.json'))
audio=[s for s in data.get('streams',[]) if s.get('codec_type')=='audio']
assert audio, 'Saved audio file has no audio track'
assert data.get('format',{}).get('format_name'), 'Audio container not recognized'
assert float(data['format'].get('duration','0'))>0.5, 'Audio file has zero duration'
print('QA8_SAVED_AUDIO_TRACK_VALID',audio[0].get('codec_name'),
      data['format'].get('duration'))
PY
python3 - <<'PY' > qa8-content-uri.txt
import re
from pathlib import Path
target=Path('qa8-saved-files.txt').read_text(errors='replace').splitlines()[0].strip().replace('\r','')
target_name=target.rsplit('/',1)[-1]
src=Path('qa8-media-audio.txt').read_text(errors='replace')
rows=[]
for line in src.splitlines():
 ids=re.findall(r'\b_id=(\d+)',line)
 if not ids:
  continue
 m=re.search(r'_display_name=([^,]+)',line)
 name=m.group(1).strip() if m else ''
 rows.append((name,ids[-1]))
chosen=next((i for n,i in rows if n==target_name),None)
if chosen is None:
 chosen=next((i for n,i in rows if '_음성_' in n),None)
if chosen is not None:
 print('content://media/external/audio/media/'+chosen)
PY
if [ ! -s qa8-content-uri.txt ];then echo QA8_AUDIO_MEDIASTORE_URI_MISSING; exit 74;fi
URI=$(cat qa8-content-uri.txt)
case "$FILE" in
  *.aac) AUDIO_MIME="audio/aac" ;;
  *) AUDIO_MIME="audio/mp4" ;;
esac
echo "QA8_OPENING_AUDIO_SAVED_URI $URI mime=$AUDIO_MIME"
adb shell am start -n "$PKG/com.church.recordmod.RecordedMediaActivity" \
 --es recorded_media_uri "$URI" --es recorded_media_mime "$AUDIO_MIME" \
 --es recorded_media_name "QA8_Recorded_Audio.${FILE##*.}"
sleep 7
PLAYER_READY=0
for n in $(seq 1 12);do
 bash .github/qa/ui-dump.sh /sdcard/qa8-player.xml qa8-player.xml || true
 if grep -Eq '녹음 재생 중|녹음 재생 완료' qa8-player.xml;then PLAYER_READY=1;break;fi
 sleep 1
done
adb exec-out screencap -p > qa8-player.png
adb logcat -d -v threadtime > qa8-final-logcat.txt
# A short audio fixture may already have reached OnCompletion by the
# time the hierarchy is collected. Both states prove the saved audio
# passed MediaPlayer.prepare/start.
if [ "$PLAYER_READY" -ne 1 ];then
 echo QA8_AUDIO_UI_NOT_PLAYING
 grep -E 'MediaPlayer|AudioTrack|녹음|AudioFlinger|FATAL EXCEPTION|file open' qa8-final-logcat.txt | tail -65 || true
 exit 75
fi
echo QA8_M4A_OR_AAC_PLAYBACK_SCREEN_STARTED
sleep 3
bash .github/qa/ui-dump.sh /sdcard/qa8-player-after.xml qa8-player-after.xml || true
if grep -E '음성 파일을 열 수 없습니다|파일 열기 오류' qa8-player-after.xml;then
 echo QA8_PLAYER_REPORTED_AUDIO_ERROR;exit 76
fi
if grep -A 30 'FATAL EXCEPTION' qa8-final-logcat.txt | grep -q "$PKG";then
 echo QA8_APP_CRASH_FOUND;exit 77
fi
echo QA8_AUDIO_RECORD_TO_PLAYBACK_E2E_PASS
