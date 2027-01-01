#!/usr/bin/env bash
set -euo pipefail
PKG=yonsei_church.yonsei.tv.mod
URL=http://127.0.0.1:8765/live.m3u8
VIDEO_URL=http://127.0.0.1:8766/vod.m3u8
APK=qa-apk/church_tv_mod_pip_background_recording.apk
mkdir -p qa18
trap 'kill "$SERVER_PID" "$VOD_PID" 2>/dev/null || true; adb logcat -d -v threadtime > qa18/logcat.txt 2>/dev/null || true; adb exec-out screencap -p > qa18/final.png 2>/dev/null || true' EXIT
SERVER_PID=''
VOD_PID=''
adb root || true
adb wait-for-device
adb shell settings put secure immersive_mode_confirmations confirmed || true
adb shell settings put global animator_duration_scale 1 || true
adb install -r "$APK"
adb shell pm grant "$PKG" android.permission.POST_NOTIFICATIONS || true
adb shell dumpsys deviceidle whitelist +"$PKG" >/dev/null 2>&1 || true

# Capture the real launcher, not a replacement image or a mocked UI.
adb shell am force-stop "$PKG"
adb shell screenrecord --time-limit 25 /sdcard/qa18-splash.mp4 >/dev/null 2>&1 &
RECORD_PID=$!
sleep 1
adb shell am start -n "$PKG/yonsei_church.yonsei.tv.view.Intro.IntroActivity" > qa18/splash-start.txt
wait "$RECORD_PID" || true
adb pull /sdcard/qa18-splash.mp4 qa18/splash.mp4 >/dev/null
ffmpeg -hide_banner -loglevel error -i qa18/splash.mp4 -vf fps=4 qa18/splash-%02d.png
if python3 - <<'PY2'
from PIL import Image
from glob import glob
matched=[]
for path in sorted(glob('qa18/splash-*.png')):
 im=Image.open(path).convert('RGB')
 w,h=im.size
 pixels=im.load()
 red=[];dark=0;light=0;total=0
 for y in range(0,h,6):
  for x in range(0,w,6):
   r,g,b=pixels[x,y];total+=1
   if r>130 and g<100 and b<110:red.append((x,y))
   if r<60 and g<60 and b<60:dark+=1
   if r>180 and g>170 and b>160:light+=1
 if len(red)<100:continue
 xs=[x for x,y in red];ys=[y for x,y in red]
 left,right,top,bottom=min(xs),max(xs),min(ys),max(ys)
 # The current light splash shows the church logo as a compact red mark
 # near the middle of the screen, not the old edge-to-edge dark splash.
 if left>w*.03 and right<w*.97 and top>h*.25 and bottom<h*.75 and \
    (right-left)<w*.35 and (bottom-top)<h*.25 and light>total*.15:
  matched.append((path,len(red),dark))
assert matched,'No screen-fitting church logo was captured during startup'
full=max(dark for _,_,dark in matched)
max_red=max(red for _,red,_ in matched)
partial=[p for p,red,dark in matched if full>150 and (dark<full or red<max_red)]
assert partial,'No intermediate logo reveal was visible in the recorded frames'
print('QA18_SPLASH_FITS_SCREEN_PASS',[p for p,_,_ in matched])
print('QA18_SPLASH_VISIBLE_REVEAL_PASS',partial)
PY2
then
 SPLASH_VERIFIED=1
 echo QA18_SPLASH_VIDEO_CAPTURED
else
 SPLASH_VERIFIED=0
 echo QA18_SPLASH_UNVERIFIED_CONTINUING_VIDEO_TESTS
fi
adb logcat -d -s LogosboxSplash:I '*:S' > qa18/splash-animation.log || true
if grep -q 'SPLASH_REVEAL_PROGRESS' qa18/splash-animation.log;then
 echo QA18_SPLASH_REVEAL_PROGRESS_PASS
else
 SPLASH_VERIFIED=0
 echo QA18_SPLASH_REVEAL_UNVERIFIED_CONTINUING_VIDEO_TESTS
fi

adb shell am force-stop "$PKG"
# The emulator takes a few seconds per UI step, so repeat the 4-minute VOD
# segments into a 16-minute VOD playlist; playback must not end mid-check.
python3 - <<'PY2'
from pathlib import Path
p=Path('hls/vod.m3u8')
s=p.read_text()
if 'EXT-X-DISCONTINUITY' not in s:
 items=[];cur=None
 for line in s.splitlines():
  if line.startswith('#EXTINF:'): cur=line
  elif line and not line.startswith('#') and cur: items.append((cur,line));cur=None
 if items:
  out=['#EXTM3U','#EXT-X-VERSION:3','#EXT-X-TARGETDURATION:2','#EXT-X-PLAYLIST-TYPE:VOD']
  for rep in range(4):
   if rep>0: out.append('#EXT-X-DISCONTINUITY')
   for inf,seg in items: out.append(inf);out.append(seg)
  out.append('#EXT-X-ENDLIST')
  p.write_text('\n'.join(out)+'\n')
  print('EXTENDED_VOD_PLAYLIST',len(items)*4)
PY2
python3 church-tv-mod/qa6_continuous_stream.py --sample hls/sample.ts --port 8765 > qa18/server.log 2>&1 &
SERVER_PID=$!
python3 -m http.server 8766 --directory hls > qa18/vod-server.log 2>&1 &
VOD_PID=$!
for n in $(seq 1 30);do curl -fsS --max-time 2 "$URL" >/dev/null 2>&1 && break;sleep 1;done
adb reverse tcp:8765 tcp:8765
adb reverse tcp:8766 tcp:8766
normalize_ui(){
 python3 - "$1" <<'PY2' 2>/dev/null || true
import sys
p=sys.argv[1]
s=open(p,encoding='utf-8',errors='replace').read()
s=s.replace('\u2060','').replace('&#8288;','').replace('&#x2060;','')
open(p,'w',encoding='utf-8').write(s)
PY2
}
capture(){
 adb shell input keyevent KEYCODE_WAKEUP >/dev/null 2>&1 || true
 adb shell wm dismiss-keyguard >/dev/null 2>&1 || true
 bash .github/qa/ui-dump.sh /sdcard/qa18.xml qa18/ui.xml >/dev/null 2>&1 || true
 normalize_ui qa18/ui.xml
 local coords
 coords=$(python3 .github/qa/system-ui-wait.py qa18/ui.xml)
 if [ -n "$coords" ];then
  adb shell input tap $coords;sleep 2
  bash .github/qa/ui-dump.sh /sdcard/qa18.xml qa18/ui.xml >/dev/null 2>&1 || true
  normalize_ui qa18/ui.xml
 fi
}
tap_text(){
 local wanted="$1" coords
 for n in $(seq 1 12);do
  capture
  coords=$(python3 - "$wanted" <<'PY2'
import re,sys,xml.etree.ElementTree as E
try:nodes=list(E.parse('qa18/ui.xml').iter('node'))
except Exception:sys.exit(0)
if any('Viewing full screen' in n.get('text','') for n in nodes):targets=['Got it']
else:targets=[sys.argv[1]]
for target in targets:
 for exact in (True,False):
  for n in nodes:
   vals=[n.get('text',''),n.get('content-desc','')]
   if any(v==target if exact else target in v for v in vals):
    b=[int(x) for x in re.findall(r'\d+',n.get('bounds',''))]
    if len(b)==4 and b[2]>b[0] and b[3]>b[1] and n.get('enabled')=='true':
     print(('DISMISS' if target=='Got it' else 'TARGET'),(b[0]+b[2])//2,(b[1]+b[3])//2);sys.exit(0)
PY2
 )
  if [[ "$coords" == DISMISS* ]];then adb shell input tap ${coords#DISMISS };sleep 2;continue
  elif [[ "$coords" == TARGET* ]];then adb shell input tap ${coords#TARGET };sleep 2;return;fi
  sleep 2
 done
 echo "QA18_UI_MISSING: $wanted";exit 71
}
wait_text(){
 for n in $(seq 1 40);do capture;grep -q "$1" qa18/ui.xml && return;sleep 2;done
 echo "QA18_WAIT_FAILED: $1";exit 72
}
start_player(){
 adb shell am start -n "$PKG/com.church.recordmod.MobileHomeActivity" --es open_tab home >/dev/null
 sleep 5
 adb shell am start -n "$PKG/com.church.recordmod.MobilePlayerActivity" --es bannerUrl "$VIDEO_URL" >/dev/null
 wait_text '영상 계속 재생 중'
 # UI readiness does not mean the codec has rendered the first video frame.
 sleep 8
}
assert_pip(){
 local expected="$1" out="$2"
 for n in $(seq 1 20);do
  adb shell dumpsys activity activities > "$out" || true
  if grep -q 'mode=pinned' "$out" && grep -q "$expected" "$out";then break;fi
  sleep 2
 done
 python3 - "$out" "$expected" <<'PY2'
import re,sys
s=open(sys.argv[1],errors='replace').read()
blocks=re.split(r'\n\s*\*\s*Task\{',s)
p=[b for b in blocks if 'mode=pinned' in b.splitlines()[0]]
assert p and any(sys.argv[2] in b for b in p), 'expected activity is not pinned: '+sys.argv[2]
print('QA18_PIP_PASS',sys.argv[2])
PY2
}
adb logcat -c
start_player
adb shell input keyevent KEYCODE_BACK
wait_text '재생 중인 영상 미니 플레이어'
cp qa18/ui.xml qa18/mini.xml
mini_frame_ready(){
python3 - <<'PY2'
from PIL import Image
import re,xml.etree.ElementTree as E
nodes=list(E.parse('qa18/mini.xml').iter('node'))
video=[n for n in nodes if n.get('content-desc')=='재생 중인 영상 화면']
assert video,'video surface missing'
b=[int(x) for x in re.findall(r'\d+',video[0].get('bounds',''))]
assert len(b)==4 and b[2]-b[0]>100 and b[3]-b[1]>70,b
im=Image.open('qa18/mini.png').convert('RGB').crop(b)
pixels=list(im.getdata())
bright=sum(max(p)>60 for p in pixels)
if bright<=len(pixels)*.03:raise SystemExit(1)
print('QA18_MINI_REAL_VIDEO_PASS',b,bright)
PY2
}
# Surface ownership can change before Android delivers the first decoded frame.
visible=0
for n in $(seq 1 25);do
 capture
 cp qa18/ui.xml qa18/mini.xml
 adb exec-out screencap -p > qa18/mini.png
 if mini_frame_ready;then visible=1;break;fi
 sleep 2
done
[ "$visible" -eq 1 ] || { echo QA18_MINI_REAL_VIDEO_FAILED;exit 74; }
tap_text '보관함 탭'
wait_text '내 보관함'
wait_text '재생 중인 영상 미니 플레이어'
adb exec-out screencap -p > qa18/more.png
tap_text '홈 탭'
wait_text '재생 중인 영상 미니 플레이어'
echo QA18_MINI_ACROSS_HOME_TABS_PASS
tap_text '재생 화면 열기'
wait_text '영상 계속 재생 중'
adb logcat -d -v brief > qa18/continuity.txt
[ "$(grep -Ec 'SESSION_START one (service-owned ExoPlayer|foreground media player)' qa18/continuity.txt)" -eq 1 ] || { echo QA18_SESSION_RESTARTED;exit 73; }
echo QA18_HOME_TO_PLAYER_CONTINUITY_PASS
adb shell input keyevent KEYCODE_HOME
assert_pip MobilePlayerActivity qa18/player-pip.txt

# Test leaving the app from the Home mini-player in a clean session.
adb shell am force-stop "$PKG"
sleep 3
adb logcat -c
start_player
adb shell input keyevent KEYCODE_BACK
wait_text '재생 중인 영상 미니 플레이어'
adb shell input keyevent KEYCODE_HOME
assert_pip MobileHomeActivity qa18/home-pip.txt
echo QA18_HOME_MINI_AUTO_PIP_PASS

# A saved recording continues into the Home mini-player from its current time.
adb shell am force-stop "$PKG"
sleep 3
adb shell am start -n "$PKG/com.church.recordmod.MobileHomeActivity" --es open_tab home >/dev/null
sleep 5
adb logcat -c
adb shell am start-foreground-service -n "$PKG/com.church.recordmod.RecordingService" \
 -a com.church.recordmod.REC_START --es record_url "$URL" --es record_mode video --ei widget_duration_minutes 0
sleep 18
adb shell am startservice -n "$PKG/com.church.recordmod.RecordingService" -a com.church.recordmod.REC_STOP || true
for n in $(seq 1 50);do
 adb shell 'content query --uri content://media/external/video/media --projection _id:_display_name:is_pending' > qa18/saved-media.txt 2>/dev/null || true
 adb shell dumpsys activity services > qa18/recording-services.txt 2>/dev/null || true
 # The splash screen recording is also a completed video. Wait for the
 # app's own completed recording, not merely any is_pending=0 row.
 if grep -q '_영상_.*is_pending=0' qa18/saved-media.txt && ! grep -q 'RecordingService' qa18/recording-services.txt;then break;fi
 sleep 2
done
SAVED_URI=$(python3 - <<'PY2'
import re
for line in open('qa18/saved-media.txt',errors='replace'):
 if '_영상_' in line and 'is_pending=0' in line:
  m=re.search(r'\b_id=(\d+)',line)
  if m:print('content://media/external/video/media/'+m.group(1));break
PY2
)
test -n "$SAVED_URI"
adb shell am start -n "$PKG/com.church.recordmod.RecordedMediaActivity" \
 --es recorded_media_uri "$SAVED_URI" --es recorded_media_mime video/mp4 --es recorded_media_name QA_SAVED.mp4
wait_text '영상 정상 재생 중'
adb shell input keyevent KEYCODE_BACK
wait_text '내 보관함'
tap_text '홈 탭'
wait_text 'QA_SAVED.mp4'
wait_text '재생 중인 영상 미니 플레이어'
adb logcat -d -v brief > qa18/saved-handoff.txt
python3 - <<'PY2'
import re
s=open('qa18/saved-handoff.txt',errors='replace').read()
m=re.findall(r'SESSION_START one (?:service-owned ExoPlayer|foreground media player), (?:live=(?:true|false) )?resumeMs=(\d+)',s)
assert m and int(m[-1])>0, 'saved-video handoff did not preserve a nonzero position'
print('QA18_SAVED_VIDEO_MINI_POSITION_PASS',m[-1])
PY2
[ "$SPLASH_VERIFIED" -eq 1 ] || { echo QA18_SPLASH_UNVERIFIED;exit 75; }

