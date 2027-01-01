#!/usr/bin/env bash
# Android 13 transition-frame and navigation check (continuous motion QA).
set -euo pipefail
PKG=yonsei_church.yonsei.tv.mod
adb root || true
adb wait-for-device
adb install -r ui-tree-dump.apk >/dev/null
adb shell settings put global hide_error_dialogs 1
adb install -r qa-apk/church_tv_mod_pip_background_recording.apk
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS || true
adb shell dumpsys deviceidle whitelist +"$PKG" >/dev/null 2>&1 || true
adb shell settings put global window_animation_scale 1
adb shell settings put global transition_animation_scale 1
adb shell settings put global animator_duration_scale 1
# Keep this test deterministic even if a real live stream is on.
UID_NUM=$(adb shell dumpsys package "$PKG" | sed -n 's/.*userId=\([0-9]*\).*/\1/p' | head -1 | tr -d '\r')
test -n "$UID_NUM"
printf '%s\n' '<?xml version="1.0" encoding="utf-8" standalone="yes" ?>' '<map><boolean name="live_wait" value="false" /></map>' > /tmp/qa-options.xml
adb shell mkdir -p "/data/user/0/$PKG/shared_prefs"
adb push /tmp/qa-options.xml "/data/user/0/$PKG/shared_prefs/church_tv_user_options_v3.xml" >/dev/null
adb shell chown "$UID_NUM:$UID_NUM" "/data/user/0/$PKG/shared_prefs" "/data/user/0/$PKG/shared_prefs/church_tv_user_options_v3.xml"
adb shell chmod 771 "/data/user/0/$PKG/shared_prefs"
adb shell chmod 660 "/data/user/0/$PKG/shared_prefs/church_tv_user_options_v3.xml"
adb shell restorecon -R "/data/user/0/$PKG/shared_prefs" || true
adb shell am force-stop "$PKG" || true
adb shell am start -n "$PKG/com.church.recordmod.MobileHomeActivity" --es open_tab home >/dev/null
mkdir -p visual-frames
dump_ui(){
  bash .github/qa/ui-dump.sh /sdcard/motion.xml visual-frames/ui.xml >/dev/null 2>&1 || true
}
dismiss_system_dialog(){
  dump_ui
  local coords
  coords=$(python3 - <<'PY2'
import re,xml.etree.ElementTree as ET
try: nodes=list(ET.parse('visual-frames/ui.xml').iter('node'))
except Exception: raise SystemExit(0)
if not any("isn't responding" in n.get('text','') for n in nodes): raise SystemExit(0)
for n in nodes:
 if n.get('text') in ('Wait','Close app','닫기','대기'):
  b=[int(x) for x in re.findall(r'\d+',n.get('bounds',''))]
  if len(b)==4:
   print((b[0]+b[2])//2,(b[1]+b[3])//2);break
PY2
  )
  if [ -n "$coords" ];then adb shell input tap $coords;sleep 2;fi
}
# Wait until Home renders and resolve the bottom-tab centers from the UI so
# the taps follow the current navigation layout instead of fixed coordinates.
TAB_MORE_X=''; TAB_MORE_Y=''; TAB_LIB_X=''; TAB_LIB_Y=''; TAB_LIVE_X=''; TAB_LIVE_Y=''
for n in $(seq 1 25);do
  dismiss_system_dialog
  if grep -q '더보기 탭' visual-frames/ui.xml 2>/dev/null;then break;fi
  sleep 2
done
grep -q '더보기 탭' visual-frames/ui.xml
TAB_COORDS=$(python3 - <<'PY2'
import re,xml.etree.ElementTree as ET
nodes=list(ET.parse('visual-frames/ui.xml').iter('node'))
out=[]
for want in ['더보기 탭','보관함 탭','라이브 탭']:
 found=None
 for n in nodes:
  if n.get('content-desc')==want:
   b=[int(x) for x in re.findall(r'\d+',n.get('bounds',''))]
   if len(b)==4 and b[2]>b[0] and b[3]>b[1]:
    found=((b[0]+b[2])//2,(b[1]+b[3])//2);break
 if found is None: raise SystemExit('missing tab '+want)
 out.extend(found)
print(*out)
PY2
)
read -r TAB_MORE_X TAB_MORE_Y TAB_LIB_X TAB_LIB_Y TAB_LIVE_X TAB_LIVE_Y <<< "$TAB_COORDS"
test -n "$TAB_MORE_X"
echo "TAB_CENTERS more=$TAB_MORE_X,$TAB_MORE_Y library=$TAB_LIB_X,$TAB_LIB_Y live=$TAB_LIVE_X,$TAB_LIVE_Y"
sleep 3
rm -f /tmp/visual-done
(
  i=0
  while [ ! -e /tmp/visual-done ] && [ "$i" -lt 100 ];do
    target=$(printf 'visual-frames/frame-%03d.png' "$i")
    if ! adb exec-out screencap -p > "$target";then rm -f "$target";break;fi
    date +'%s.%N' >> visual-frames/timestamps.txt
    i=$((i+1))
  done
  echo "VISUAL_FRAME_COUNT=$i"
) &
CAPTURE_PID=$!
sleep 2
date +'%s.%N home-to-more' >> visual-frames/events.txt
adb shell input tap "$TAB_MORE_X" "$TAB_MORE_Y"
sleep 3
date +'%s.%N more-to-home' >> visual-frames/events.txt
adb shell input keyevent 4
sleep 3
date +'%s.%N home-to-library' >> visual-frames/events.txt
adb shell input tap "$TAB_LIB_X" "$TAB_LIB_Y"
sleep 3
date +'%s.%N library-to-home' >> visual-frames/events.txt
adb shell input keyevent 4
sleep 3
date +'%s.%N home-to-live' >> visual-frames/events.txt
adb shell input tap "$TAB_LIVE_X" "$TAB_LIVE_Y"
sleep 4
date +'%s.%N live-to-home' >> visual-frames/events.txt
adb shell input keyevent 4
sleep 3
touch /tmp/visual-done
wait "$CAPTURE_PID"
adb shell dumpsys activity activities > visual-frames/final-focus.txt
grep -Eq '(topResumedActivity|mResumedActivity).*MobileHomeActivity' visual-frames/final-focus.txt
adb shell input keyevent 4
sleep 2
adb shell dumpsys activity activities > visual-frames/single-back-focus.txt
grep -Eq '(topResumedActivity|mResumedActivity).*MobileHomeActivity' visual-frames/single-back-focus.txt
adb logcat -d -v brief > visual-frames/logcat.txt
grep -q "TAB_FADE" visual-frames/logcat.txt
if grep -A 25 'FATAL EXCEPTION' visual-frames/logcat.txt | grep -q "$PKG";then exit 46;fi
/tmp/logosbox-qa-venv/bin/python church-tv-mod/qa12_no_blank_content.py visual-frames
echo "LOGOSBOX_V562_CAPTURE_AND_BACK_PASS"
