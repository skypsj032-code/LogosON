#!/usr/bin/env bash
set -u
PKG=yonsei_church.yonsei.tv.mod
APK=qa-apk/church_tv_mod_pip_background_recording.apk
mkdir -p qa8-apk review
cp "$APK" qa8-apk/
adb root || true
adb wait-for-device
adb install -r "$APK" || exit 10
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS || true
# Open Home once so the legacy TV splash watchdog finds an active Home and is
# suppressed instead of pushing the first-run SetupGuide over later checks.
adb shell am start -n "$PKG/com.church.recordmod.MobileHomeActivity" --es open_tab home >/dev/null 2>&1 || true
sleep 4
python3 church-tv-mod/qa6_continuous_stream.py --sample hls/sample.ts --port 8765 > review/video-server.log 2>&1 &
SERVER_PID=$!
trap 'kill "$SERVER_PID" 2>/dev/null || true' EXIT
for n in $(seq 1 30);do curl -fsS http://127.0.0.1:8765/live.m3u8 > /dev/null 2>&1 && break;sleep 1;done
adb reverse tcp:8765 tcp:8765 || exit 11
adb shell am start-foreground-service -n "$PKG/com.church.recordmod.RecordingService" -a com.church.recordmod.REC_START --es record_url http://127.0.0.1:8765/live.m3u8 --es record_mode video --ei widget_duration_minutes 0
sleep 18
adb shell am startservice -n "$PKG/com.church.recordmod.RecordingService" -a com.church.recordmod.REC_STOP || true
for n in $(seq 1 45);do
 adb shell 'content query --uri content://media/external/video/media --projection _id:_display_name:mime_type:is_pending' > review/video-media.txt 2>/dev/null || true
 if grep -q 'is_pending=0' review/video-media.txt && ! adb shell dumpsys activity services | grep -q 'RecordingService';then break;fi
 sleep 2
done
python3 - <<'PY' > review/video-uri.txt
from pathlib import Path
import re
s=Path('review/video-media.txt').read_text(encoding='utf8',errors='replace')
for line in s.splitlines():
    if 'is_pending=0' in line and '_영상_' in line:
        ident=re.search(r'\b_id=(\d+)',line)
        if ident:
            print('content://media/external/video/media/'+ident.group(1));break
PY
video_result=0
if [ -s review/video-uri.txt ];then
 URI=$(cat review/video-uri.txt)
 echo "VIDEO_CAPTURE_URI=$URI"
 adb shell am start -n "$PKG/com.church.recordmod.RecordedMediaActivity" --es recorded_media_uri "$URI" --es recorded_media_mime video/mp4 --es recorded_media_name "review_video.mp4" > review/video-open.txt 2>&1
 VIDEO_OK=0
 for n in $(seq 1 12);do
  sleep 2
  bash .github/qa/ui-dump.sh /sdcard/review-video.xml review/video-ui.xml || true
  if grep -Eq '저장 영상 재생 중|영상 재생 중 · 원본은 그대로 있어요' review/video-ui.xml;then VIDEO_OK=1;break;fi
  if grep -q '처음 한 번만 설정해 주세요' review/video-ui.xml;then
   # A system setup overlay stole focus; dismiss it and reopen the video.
   adb shell input keyevent 4; sleep 1
   adb shell am start -n "$PKG/com.church.recordmod.RecordedMediaActivity" --es recorded_media_uri "$URI" --es recorded_media_mime video/mp4 --es recorded_media_name "review_video.mp4" > review/video-open.txt 2>&1
  fi
 done
 adb exec-out screencap -p > review/video-player.png || true
 adb logcat -d -v threadtime > review/video-logcat.txt || true
 if [ "$VIDEO_OK" -eq 1 ];then
   echo "REVIEW_VIDEO_IN_APP_PLAYBACK_PASS"
 else
   echo "REVIEW_VIDEO_IN_APP_PLAYBACK_NOT_CONFIRMED"
   video_result=1
 fi
 adb shell 'find /sdcard/Movies -type f \( -name "*.mp4" -o -name "*.m2ts" \)' > review/video-files.txt 2>/dev/null || true
 if [ -s review/video-files.txt ];then
   file=$(head -n1 review/video-files.txt | tr -d '\r')
   adb pull "$file" review/recorded-video.bin >/dev/null 2>&1 || true
   if [ -s review/recorded-video.bin ];then
    ffprobe -v error -show_entries format=duration,size -show_entries stream=codec_type,codec_name -of json review/recorded-video.bin > review/video-ffprobe.json || true
    cat review/video-ffprobe.json
   fi
 fi
else
 echo "REVIEW_VIDEO_RECORDING_NOT_SAVED"
 video_result=1
fi
kill "$SERVER_PID" 2>/dev/null || true
wait "$SERVER_PID" 2>/dev/null || true
trap - EXIT
sleep 2
bash church-tv-mod/qa8_audio_record_playback.sh > review/audio-test.log 2>&1
audio_result=$?
tail -35 review/audio-test.log
echo "REVIEW_VIDEO_RESULT=$video_result REVIEW_AUDIO_RESULT=$audio_result"
if [ "$video_result" -ne 0 ] || [ "$audio_result" -ne 0 ];then exit 1;fi
echo "REVIEW_RECORD_TO_PLAYBACK_COMPLETE"
