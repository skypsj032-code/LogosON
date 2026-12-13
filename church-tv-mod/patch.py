#!/usr/bin/env python3
"""Patch an Apktool-decoded copy of Yonsei Church Smart TV v1.0.7.
Personal testing only. It intentionally doesn't bypass DRM or private authentication.
"""
import os
import re
import sys
from pathlib import Path

def _load_logosbox_version():
    props={}
    vf=Path(__file__).with_name('logosbox_version.properties')
    if not vf.is_file():raise SystemExit('logosbox_version.properties missing')
    for line in vf.read_text(encoding='utf8').splitlines():
        line=line.strip()
        if not line or line.startswith('#'):continue
        key,_,val=line.partition('=')
        props[key.strip()]=val.strip()
    code,name=props.get('versionCode'),props.get('versionName')
    if not code or not name:raise SystemExit('logosbox_version.properties needs versionCode and versionName')
    if not re.fullmatch(r'\d+',code):raise SystemExit('versionCode must be numeric')
    return code,name

VERSION_CODE,VERSION_NAME=_load_logosbox_version()

root=Path(sys.argv[1])
if not root.is_dir(): raise SystemExit('decoded APK folder missing')
trends_url=os.environ.get(
    'LOGOSBOX_TRENDS_URL','https://logosbox-search-trends.search-trends.workers.dev/v1/trends').strip()
if trends_url:
    if not re.fullmatch(r'https://[A-Za-z0-9.-]+/v1/trends',trends_url):
        raise SystemExit('LOGOSBOX_TRENDS_URL must be an HTTPS /v1/trends endpoint')
    (root/'res/values/logosbox_trends.xml').write_text(
        f'<resources><string name="logosbox_trends_url" translatable="false">{trends_url}</string></resources>\n',
        encoding='utf8')
activity=root/'smali/yonsei_church/yonsei/tv/view/playback/activity/PlaybackActivity.smali'
fragment=root/'smali/yonsei_church/yonsei/tv/view/playback/fragment/PlaybackVideoFragment.smali'
manifest=root/'AndroidManifest.xml'
for f in (activity,fragment,manifest):
    if not f.is_file(): raise SystemExit('expected input file missing: '+str(f))

s=activity.read_text(encoding='utf8')
match=re.search(r'(?ms)^\.method[^\n]*\bonCreate\(Landroid/os/Bundle;\)V\s*\n.*?^\.end method',s)
if not match: raise SystemExit('Activity.onCreate not found')
method=match.group()
returns=list(re.finditer(r'(?m)^(\s*)return-void\s*$',method))
if not returns: raise SystemExit('Activity.onCreate has no return')
last=returns[-1]
method=method[:last.start()]+'    invoke-static {p0}, Lcom/church/recordmod/NativeHooks;->install(Landroid/app/Activity;)V\n'+method[last.start():]
s=s[:match.start()]+method+s[match.end():]
for m in ('onUserLeaveHint','onPause','onResume','onDestroy'):
    if re.search(r'(?m)^\.method .*\b'+m+r'\(\)V',s):
        raise SystemExit('Unexpected existing lifecycle method: '+m)
s += '''
.method protected onUserLeaveHint()V
    .locals 0
    invoke-super {p0}, Landroid/support/v4/app/FragmentActivity;->onUserLeaveHint()V
    invoke-static {p0}, Lcom/church/recordmod/NativeHooks;->enterAutoPip(Landroid/app/Activity;)V
    return-void
.end method

.method protected onPause()V
    .locals 0
    invoke-super {p0}, Landroid/support/v4/app/FragmentActivity;->onPause()V
    invoke-static {p0}, Lcom/church/recordmod/NativeHooks;->onAppPause(Landroid/app/Activity;)V
    return-void
.end method

.method protected onResume()V
    .locals 0
    invoke-super {p0}, Landroid/support/v4/app/FragmentActivity;->onResume()V
    invoke-static {p0}, Lcom/church/recordmod/NativeHooks;->onAppResume(Landroid/app/Activity;)V
    return-void
.end method

.method protected onDestroy()V
    .locals 0
    invoke-static {p0}, Lcom/church/recordmod/NativeHooks;->onAppDestroy(Landroid/app/Activity;)V
    invoke-super {p0}, Landroid/support/v4/app/FragmentActivity;->onDestroy()V
    return-void
.end method
'''
activity.write_text(s,encoding='utf8')

# Add a settings button to the actual app menus, and apply saved orientation
# on the introductory splash screen.
def add_settings_hook(relative_path, hook, required=False):
    path=root/'smali'/relative_path
    if not path.is_file():
        if required: raise SystemExit('Main menu Activity missing: '+str(path))
        print('Optional Activity missing: '+str(path))
        return
    body=path.read_text(encoding='utf8')
    found=re.search(r'(?ms)^\.method[^\n]*\bonCreate\(Landroid/os/Bundle;\)V\s*\n.*?^\.end method',body)
    if not found:
        if required: raise SystemExit('Main menu onCreate missing: '+str(path))
        print('Optional onCreate missing: '+str(path))
        return
    method=found.group()
    exits=list(re.finditer(r'(?m)^\s*return-void\s*$',method))
    if not exits: raise SystemExit('No return in '+str(path))
    last=exits[-1]
    method=method[:last.start()]+'    invoke-static {p0}, Lcom/church/recordmod/AppSettings;->'+hook+'(Landroid/app/Activity;)V\n'+method[last.start():]
    body=body[:found.start()]+method+body[found.end():]
    path.write_text(body,encoding='utf8')
    print('Settings hook added:',str(path))

add_settings_hook('yonsei_church/yonsei/tv/view/Intro/IntroActivity.smali','base')
add_settings_hook('yonsei_church/yonsei/tv/view/landing/activity/PageAndListRowActivity.smali','menu',True)
add_settings_hook('yonsei_church/yonsei/tv/view/landing/activity/VerticalGridActivity.smali','menu')
add_settings_hook('yonsei_church/yonsei/tv/view/search/activity/SearchActivity.smali','menu')

# Preserve the original splash/token initialisation, but launch the new
# touch-friendly mobile catalog instead of the TV-only BrowseFragment.
intro=root/'smali/yonsei_church/yonsei/tv/view/Intro/IntroActivity.smali'
body=intro.read_text(encoding='utf8')
before='const-class v1, Lyonsei_church/yonsei/tv/view/landing/activity/PageAndListRowActivity;'
after='const-class v1, Lcom/church/recordmod/MobileHomeActivity;'
if body.count(before)!=1:raise SystemExit('Original splash launch target not found')
body=body.replace(before,after,1)

# The legacy splash can be re-opened by an old watchdog while a video,
# editor or library is already visible. Its delayed network callback used to
# launch a NEW Home even after the duplicate splash had been finished. Guard
# both entry and the eventual dispatch; leave a normal cold start untouched.
entry_match=re.search(r'(?ms)^\.method[^\n]*\bonCreate\(Landroid/os/Bundle;\)V\s*\n.*?^\.end method',body)
if not entry_match:raise SystemExit('Intro onCreate missing for re-entry guard')
entry_method=entry_match.group()
base_hook='    invoke-static {p0}, Lcom/church/recordmod/AppSettings;->base(Landroid/app/Activity;)V'
if entry_method.count(base_hook)!=1:raise SystemExit('Intro settings hook missing')
# Home and the local library do not need a successful app-info request. Keep
# the request for the legacy app, and use the existing guarded reveal path.
entry_method=entry_method.replace(base_hook,base_hook+
    '\n    invoke-static {p0}, Lcom/church/recordmod/SplashMotion;->install(Landroid/app/Activity;)V'+
    '\n    invoke-direct {p0}, Lyonsei_church/yonsei/tv/view/Intro/IntroActivity;->goMainActivity()V',1)
super_call='    invoke-super {p0, p1}, Landroid/app/Activity;->onCreate(Landroid/os/Bundle;)V'
if entry_method.count(super_call)!=1:raise SystemExit('Intro super.onCreate not found exactly once')
entry_guard='''
    invoke-static {}, Lcom/church/recordmod/MobileHomeActivity;->hasActiveHome()Z
    move-result v0
    if-eqz v0, :logosbox_intro_cold_start
    invoke-virtual {p0}, Landroid/app/Activity;->finish()V
    return-void
    :logosbox_intro_cold_start
'''
entry_method=entry_method.replace(super_call,super_call+'\n'+entry_guard,1)
body=body[:entry_match.start()]+entry_method+body[entry_match.end():]
dispatch=re.search(r'(?ms)^\.method private goMainActivity\(\)V\s*\n.*?^\.end method',body)
if not dispatch:raise SystemExit('Intro delayed Home dispatch missing')
dispatch_method=dispatch.group()
locals_decl='    .locals 2'
if dispatch_method.count(locals_decl)!=1:raise SystemExit('Unexpected Intro dispatch registers')
dispatch_guard='''
    invoke-virtual {p0}, Landroid/app/Activity;->isFinishing()Z
    move-result v0
    if-nez v0, :logosbox_intro_stop
    invoke-static {}, Lcom/church/recordmod/MobileHomeActivity;->hasActiveHome()Z
    move-result v0
    if-eqz v0, :logosbox_intro_dispatch
    :logosbox_intro_stop
    invoke-virtual {p0}, Landroid/app/Activity;->finish()V
    return-void
    :logosbox_intro_dispatch
    invoke-static {p0}, Lcom/church/recordmod/SplashMotion;->deferHome(Landroid/app/Activity;)Z
    move-result v0
    if-eqz v0, :logosbox_intro_dispatch_ready
    return-void
    :logosbox_intro_dispatch_ready
'''
dispatch_method=dispatch_method.replace(locals_decl,locals_decl+'\n'+dispatch_guard,1)
body=body[:dispatch.start()]+dispatch_method+body[dispatch.end():]
intro.write_text(body,encoding='utf8')



# Live tab auto-wait: call the same official live API every 20 seconds until Y.
live=root/'smali/yonsei_church/yonsei/tv/view/landing/fragment/PageAndListRowFragment$LiveStreamingFragment.smali'
cbpath=root/'smali/yonsei_church/yonsei/tv/view/landing/fragment/PageAndListRowFragment$LiveStreamingFragment$1.smali'
if not live.is_file() or not cbpath.is_file():
    raise SystemExit('Live streaming classes not found')
ls=live.read_text(encoding='utf8')
mm=re.search(r'(?ms)^\.method[^\n]*getLiveUrl\(Ljava/lang/String;\)V\s*\n.*?^\.end method',ls)
if not mm:raise SystemExit('getLiveUrl method not found')
lm=mm.group()
loc=re.search(r'(?m)^    \.locals \d+$',lm)
if not loc:raise SystemExit('getLiveUrl local register count not found')
lm=lm[:loc.end()]+'\n    invoke-static {p0, p1}, Lcom/church/recordmod/LiveWaitHooks;->noteRequest(Ljava/lang/Object;Ljava/lang/String;)V'+lm[loc.end():]
ls=ls[:mm.start()]+lm+ls[mm.end():]
live.write_text(ls,encoding='utf8')
cb=cbpath.read_text(encoding='utf8')
inner='Lyonsei_church/yonsei/tv/view/landing/fragment/PageAndListRowFragment$LiveStreamingFragment$1;'
parent='Lyonsei_church/yonsei/tv/view/landing/fragment/PageAndListRowFragment$LiveStreamingFragment;'
mark='    :cond_0'
if cb.count(mark)!=1:raise SystemExit('Unexpected live callback branch count')
inject=('    :cond_0\n'
        '    iget-object v0, p0, '+inner+'->this$0:'+parent+'\n'
        '    invoke-static {v0, p1}, Lcom/church/recordmod/LiveWaitHooks;->unavailable(Ljava/lang/Object;Ljava/lang/Object;)Z\n'
        '    move-result v0\n'
        '    if-eqz v0, :live_wait_original_message\n'
        '    goto :goto_0\n'
        '    :live_wait_original_message')
cb=cb.replace(mark,inject,1)
start='    invoke-virtual {p1, p2}, Landroid/app/Activity;->startActivity(Landroid/content/Intent;)V'
if cb.count(start)!=1:raise SystemExit('Live startActivity not found')
available=('    iget-object v0, p0, '+inner+'->this$0:'+parent+'\n'
           '    invoke-static {v0}, Lcom/church/recordmod/LiveWaitHooks;->available(Ljava/lang/Object;)V\n')
cb=cb.replace(start,available+start,1)
cbpath.write_text(cb,encoding='utf8')


s=fragment.read_text(encoding='utf8')
m=re.search(r'(?ms)^\.method[^\n]*\bonPause\(\)V\s*\n.*?^\.end method',s)
if not m: raise SystemExit('Fragment.onPause not found')
old=m.group()
new,num=re.subn(r'(?m)^\s*invoke-virtual\s+\{[^}]+\},\s+Landroid/support/v17/leanback/media/PlaybackTransportControlGlue;->pause\(\)V\s*$',
                  '\n    # MOD PIP: keep original player running',old)
if num != 1: raise SystemExit(f'Expected one explicit pause, found {num}')
s=s[:m.start()]+new+s[m.end():]
fragment.write_text(s,encoding='utf8')

s=manifest.read_text(encoding='utf8')
# Allow portrait and landscape on phone rather than TV-only landscape.
s=s.replace('android:screenOrientation="landscape"','android:screenOrientation="portrait"')
oldpkg='package="yonsei_church.yonsei.tv"'
if s.count(oldpkg)!=1: raise SystemExit('App package differs from expected version')
s=s.replace(oldpkg,'package="yonsei_church.yonsei.tv.mod"',1)
s,count=re.subn(r'android:versionName="[^"]+"',f'android:versionName="{VERSION_NAME}"',s,count=1)
if count!=1: print('Version name is stored in apktool.yml instead of manifest')
s,count=re.subn(r'android:versionCode="\d+"',f'android:versionCode="{VERSION_CODE}"',s,count=1)
if count!=1: print('Version code is stored in apktool.yml instead of manifest')
s,count=re.subn(r'(<application\b[^>]*?)android:label="[^"]+"',r'\1android:label="연세중앙교회 로고스박스"',s,count=1,flags=re.S)
if count!=1: raise SystemExit('application label not found')
if 'android:networkSecurityConfig=' not in s:
    s,count=re.subn(r'(<application\b)',r'\1 android:networkSecurityConfig="@xml/logos_network_security"',s,count=1)
    if count!=1: raise SystemExit('application tag not found for network security config')
# The launcher activity has its own app label, overriding <application>.
# Change this too so users can distinguish the modified app from the original.
intro_tag = r'<activity\b[^>]*android:name="yonsei_church.yonsei.tv.view.Intro.IntroActivity"[^>]*>'
def replace_intro_label(m):
    tag = m.group()
    updated, n = re.subn(r'android:label="[^"]+"',
                         'android:label="연세중앙교회 로고스박스"', tag, count=1)
    if n != 1: raise SystemExit('Intro launcher label not found')
    # Initialise the legacy launcher but never keep its splash behind the
    # Logosbox catalog; otherwise Back can unexpectedly reopen Intro.
    if 'android:noHistory=' not in updated:
        updated=updated[:-1]+' android:noHistory="true">'
    if re.search(r'android:theme="[^"]+"',updated):
        updated=re.sub(r'android:theme="[^"]+"',
                       'android:theme="@style/LogosboxSplashAutomatic"',updated,count=1)
    else:
        closing='/>' if updated.endswith('/>') else '>'
        updated=updated[:-len(closing)].rstrip()+' android:theme="@style/LogosboxSplashAutomatic"'+closing
    return updated
s, changed = re.subn(intro_tag, replace_intro_label, s, count=1)
if changed != 1: raise SystemExit('Intro launcher activity not found')

# Move the real MAIN/LAUNCHER entry from the original TV launcher activity
# into two explicit icon aliases. Exactly one alias is enabled at any time.
# Without this step, some launchers show a duplicate original icon.
intro_section=re.search(
    r'(?s)(<activity\b[^>]*android:name="yonsei_church\.yonsei\.tv\.view\.Intro\.IntroActivity"[^>]*>)(.*?)(</activity>)',s)
if not intro_section:raise SystemExit('Cannot locate IntroActivity XML body')
body=intro_section.group(2)
main_filter=re.search(
    r'(?s)<intent-filter\b[^>]*>.*?android\.intent\.action\.MAIN.*?android\.intent\.category\.LAUNCHER.*?</intent-filter>',body)
if not main_filter:raise SystemExit('Expected single original LAUNCHER intent filter')
body=body[:main_filter.start()]+body[main_filter.end():]
s=s[:intro_section.start()]+intro_section.group(1)+body+intro_section.group(3)+s[intro_section.end():]


permissions=['ACCESS_NETWORK_STATE','WAKE_LOCK','FOREGROUND_SERVICE','FOREGROUND_SERVICE_MEDIA_PLAYBACK','FOREGROUND_SERVICE_MEDIA_PROCESSING','FOREGROUND_SERVICE_DATA_SYNC','POST_NOTIFICATIONS','RECEIVE_BOOT_COMPLETED','SCHEDULE_EXACT_ALARM','REQUEST_IGNORE_BATTERY_OPTIMIZATIONS']
addition='\n'.join('    <uses-permission android:name="android.permission.'+p+'" />' for p in permissions)
if s.count('<application')!=1: raise SystemExit('application tag unexpected')
s=s.replace('<application',addition+'\n    <application',1)
actname='yonsei_church.yonsei.tv.view.playback.activity.PlaybackActivity'
pattern=r'(<activity\b[^>]*android:name="'+re.escape(actname)+r'"[^>]*?)(\s*/?>)'
s,count=re.subn(pattern,lambda m: m.group(1)+' android:supportsPictureInPicture="true" android:resizeableActivity="true" android:configChanges="screenSize|smallestScreenSize|screenLayout|orientation"'+m.group(2),s,count=1)
if count!=1: raise SystemExit('PlaybackActivity manifest entry not found')
services='''
        <receiver android:name="com.church.recordmod.RecordingAlarmReceiver"
                  android:exported="false">
            <intent-filter>
                <action android:name="android.intent.action.BOOT_COMPLETED" />
                <action android:name="android.intent.action.TIME_SET" />
                <action android:name="android.intent.action.TIMEZONE_CHANGED" />
                <action android:name="android.intent.action.MY_PACKAGE_REPLACED" />
                <action android:name="android.app.action.SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED" />
            </intent-filter>
        </receiver>
        <receiver android:name="com.church.recordmod.ChurchWidgetActionReceiver"
                  android:exported="false" />
        <receiver android:name="com.church.recordmod.ChurchQuickWidget"
                  android:exported="true"
                  android:label="로고스박스 빠른 실행">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />
            </intent-filter>
            <meta-data android:name="android.appwidget.provider"
                       android:resource="@xml/church_widget_info"/>
        </receiver>
        <receiver android:name="com.church.recordmod.ChurchWatchWidget"
                  android:exported="true" android:label="로고스박스 시청">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />
            </intent-filter>
            <meta-data android:name="android.appwidget.provider"
                       android:resource="@xml/church_widget_watch_info"/>
        </receiver>
        <receiver android:name="com.church.recordmod.ChurchRecordingWidget"
                  android:exported="true" android:label="로고스박스 녹화·녹음">
            <intent-filter>
                <action android:name="android.appwidget.action.APPWIDGET_UPDATE" />
            </intent-filter>
            <meta-data android:name="android.appwidget.provider"
                       android:resource="@xml/church_widget_recording_info"/>
        </receiver>
        <activity android:name="com.church.recordmod.WidgetDurationActivity"
                  android:exported="false"
                  android:taskAffinity="yonsei_church.yonsei.tv.mod.widget"
                  android:screenOrientation="portrait"
                  android:theme="@android:style/Theme.Material.Light.NoActionBar"
                  android:label="위젯 녹화시간" />
        <activity android:name="com.church.recordmod.RecordingScheduleActivity"
                  android:exported="false"
                  android:taskAffinity="yonsei_church.yonsei.tv.mod.widget"
                  android:screenOrientation="portrait"
                  android:theme="@android:style/Theme.Material.Light.NoActionBar"
                  android:label="자동 예약 녹화" />
        <meta-data android:name="com.google.android.gms.version" android:value="@integer/google_play_services_version"/>
        <activity android:name="com.google.android.gms.common.api.GoogleApiActivity"
                  android:theme="@android:style/Theme.Translucent.NoTitleBar" android:exported="false"/>
        <service android:name="com.church.recordmod.WearRecordingService" android:exported="true">
            <intent-filter>
                <action android:name="com.google.android.gms.wearable.REQUEST_RECEIVED"/>
                <data android:scheme="wear" android:host="*" android:path="/logosbox/recording"/>
            </intent-filter>
        </service>
        <service android:name="com.church.recordmod.RecordingService"
                 android:exported="false" android:foregroundServiceType="mediaProcessing" />
        <activity android:name="com.church.recordmod.RecordingDiscardActivity"
                  android:exported="false"
                  android:taskAffinity="yonsei_church.yonsei.tv.mod.recordingConfirm"
                  android:excludeFromRecents="true"
                  android:theme="@android:style/Theme.Material.Light.Dialog.NoActionBar"
                  android:label="저장 없이 취소" />
        <service android:name="com.church.recordmod.OfflineDownloadService"
                 android:exported="false" android:foregroundServiceType="dataSync" />
        <service android:name="com.church.recordmod.NotebookWorkService"
                 android:exported="false" android:foregroundServiceType="dataSync" />
        <service android:name="com.church.recordmod.BackgroundAudioService"
                 android:exported="false" android:foregroundServiceType="mediaPlayback" />
'''
services+='''
        <service android:name="com.church.recordmod.PlaybackSessionService"
                 android:exported="false" android:foregroundServiceType="mediaPlayback" />
        <activity android:name="com.church.recordmod.RecordingNameActivity"
                 android:exported="false"
                 android:resizeableActivity="true"
                 android:configChanges="screenSize|smallestScreenSize|screenLayout|orientation"
                 android:screenOrientation="unspecified"
                 android:theme="@android:style/Theme.Material.Light.NoActionBar"
                 android:label="녹화 파일 이름 정하기" />
        <activity android:name="com.church.recordmod.RecordingLibraryActivity"
                 android:exported="false"
                 android:taskAffinity="yonsei_church.yonsei.tv.mod.widget"
                 android:resizeableActivity="true"
                 android:configChanges="screenSize|smallestScreenSize|screenLayout|orientation"
                 android:screenOrientation="unspecified"
                 android:theme="@android:style/Theme.Material.Light.NoActionBar"
                 android:label="녹화 보관함" />
        <activity android:name="com.church.recordmod.NotebookShareActivity"
                 android:exported="false"
                 android:resizeableActivity="true"
                 android:configChanges="screenSize|smallestScreenSize|screenLayout|orientation"
                 android:screenOrientation="unspecified"
                 android:theme="@android:style/Theme.Material.Light.NoActionBar"
                 android:label="NotebookLM 말씀 정리" />
        <provider android:name="com.church.recordmod.SavedPlaybackProvider"
                  android:authorities="yonsei_church.yonsei.tv.mod.savedplayback"
                  android:exported="false"
                  android:grantUriPermissions="true" />
        <provider android:name="com.church.recordmod.AppLogProvider"
                  android:authorities="yonsei_church.yonsei.tv.mod.logprovider"
                  android:exported="false"
                  android:grantUriPermissions="true" />
        <receiver android:name="com.church.recordmod.PipCloseReceiver"
                  android:exported="false" />
        <activity android:name="com.church.recordmod.AudioEditorActivity"
                 android:exported="false"
                 android:resizeableActivity="true"
                 android:configChanges="screenSize|smallestScreenSize|screenLayout|orientation"
                 android:screenOrientation="unspecified"
                 android:theme="@android:style/Theme.Material.Light.NoActionBar"
                 android:label="음악 파형 편집" />
        <activity android:name="com.church.recordmod.RecordedMediaActivity"
                 android:launchMode="singleTop"
                 android:exported="false" android:supportsPictureInPicture="true"
                 android:resizeableActivity="true"
                 android:configChanges="screenSize|smallestScreenSize|screenLayout|orientation"
                 android:screenOrientation="unspecified"
                 android:theme="@android:style/Theme.Material.Light.NoActionBar"
                 android:label="저장 영상 재생" />
        <activity android:name="com.church.recordmod.MobilePlayerActivity"
                  android:launchMode="singleTop"
                  android:exported="false"
                  android:screenOrientation="unspecified"
                  android:supportsPictureInPicture="true"
                  android:resizeableActivity="true"
                  android:configChanges="screenSize|smallestScreenSize|screenLayout|orientation"
                  android:theme="@android:style/Theme.Material.Light.NoActionBar"
                  android:label="영상 재생" />
        <activity android:name="com.church.recordmod.SetupGuideActivity"
                  android:exported="false"
                  android:resizeableActivity="true"
                  android:configChanges="screenSize|smallestScreenSize|screenLayout|orientation"
                  android:screenOrientation="unspecified"
                  android:theme="@android:style/Theme.Material.Light.NoActionBar"
                  android:label="기본 설정" />
        <activity android:name="com.church.recordmod.CoverNowPlayingActivity"
                  android:launchMode="singleTop"
                  android:exported="false"
                  android:resizeableActivity="true"
                  android:configChanges="screenSize|smallestScreenSize|screenLayout|orientation"
                  android:screenOrientation="unspecified"
                  android:theme="@android:style/Theme.Material.Light.NoActionBar"
                  android:label="지금 재생 중" />
        <activity android:name="com.church.recordmod.MobileHomeActivity"
                  android:launchMode="singleTop"
                  android:exported="false"
                  android:screenOrientation="unspecified"
                  android:supportsPictureInPicture="true"
                  android:resizeableActivity="true"
                  android:configChanges="screenSize|smallestScreenSize|screenLayout|orientation"
                  android:windowSoftInputMode="adjustResize"
                  android:theme="@android:style/Theme.Material.Light.NoActionBar"
                  android:label="로고스박스" />
        <activity android:name="com.church.recordmod.SettingsActivity"
                  android:exported="false"
                  android:resizeableActivity="true"
                  android:configChanges="screenSize|smallestScreenSize|screenLayout|orientation"
                  android:screenOrientation="unspecified"
                  android:theme="@android:style/Theme.Material.Light.NoActionBar"
                  android:label="설정" />
        <activity android:name="com.church.recordmod.ChurchGuideActivity"
                  android:exported="false"
                  android:theme="@android:style/Theme.Material.Light.NoActionBar"
                  android:label="교회 안내" />
        <activity android:name="com.church.recordmod.ShortcutActivity"
                  android:exported="true" android:excludeFromRecents="true"
                  android:theme="@android:style/Theme.Material.Light.Dialog.NoActionBar"
                  android:label="로고스박스 바로가기" />
'''

services+='''
        <activity-alias android:name="com.church.recordmod.IconRecord"
            android:targetActivity="yonsei_church.yonsei.tv.view.Intro.IntroActivity"
            android:enabled="true" android:exported="true"
            android:icon="@drawable/church_launcher_record"
            android:label="연세중앙교회 로고스박스">
            <meta-data android:name="android.app.shortcuts" android:resource="@xml/logos_shortcuts" />
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
                <category android:name="android.intent.category.LEANBACK_LAUNCHER" />
            </intent-filter>
        </activity-alias>
        <activity-alias android:name="com.church.recordmod.IconOriginal"
            android:targetActivity="yonsei_church.yonsei.tv.view.Intro.IntroActivity"
            android:enabled="false" android:exported="true"
            android:icon="@drawable/church_launcher_original"
            android:label="연세중앙교회 로고스박스">
            <meta-data android:name="android.app.shortcuts" android:resource="@xml/logos_shortcuts" />
            <intent-filter>
                <action android:name="android.intent.action.MAIN" />
                <category android:name="android.intent.category.LAUNCHER" />
                <category android:name="android.intent.category.LEANBACK_LAUNCHER" />
            </intent-filter>
        </activity-alias>
'''

if s.count('</application>')!=1: raise SystemExit('application closing tag unexpected')
s=s.replace('</application>',services+'    </application>',1)
s=s.replace('android:compileSdkVersion="28"','android:compileSdkVersion="36"',1)
s=s.replace('android:compileSdkVersionCodename="9"','android:compileSdkVersionCodename="16"',1)
s=s.replace('platformBuildVersionCode="28"','platformBuildVersionCode="36"',1)
s=s.replace('platformBuildVersionName="9"','platformBuildVersionName="16"',1)
if 'android:name="com.church.recordmod.LogosApp"' not in s:
    s,count=re.subn(r'(<application\b)',r'\1 android:name="com.church.recordmod.LogosApp"',s,count=1)
    if count!=1: raise SystemExit('application tag not found for LogosApp')
# targetSdk 36 turns predictive back on by default and Android 16 then never calls
# Activity.onBackPressed(), which every LogosBox screen relies on. Opt out explicitly.
s=re.sub(r'\s+android:enableOnBackInvokedCallback="[^"]*"','',s)
s,count=re.subn(r'(<application\b)',r'\1 android:enableOnBackInvokedCallback="false"',s,count=1)
if count!=1: raise SystemExit('application tag not found for back callback opt-out')
import xml.etree.ElementTree as ET
ET.fromstring(s)
manifest.write_text(s,encoding='utf8')

# Bump version metadata saved in apktool.yml.
meta=root/'apktool.yml'
y=meta.read_text(encoding='utf8')
y,n=re.subn(r'(?m)^(\s*versionCode:\s*)[^\n]+$',lambda m:m.group(1)+VERSION_CODE,y,count=1)
if n!=1:raise SystemExit('apktool.yml versionCode not found')
y,n=re.subn(r'(?m)^(\s*versionName:\s*)[^\n]+$',lambda m:m.group(1)+VERSION_NAME,y,count=1)
if n!=1:raise SystemExit('apktool.yml versionName not found')
y,n=re.subn(r'(?m)^(\s*targetSdkVersion:\s*)\d+\s*$',r'\g<1>36',y,count=1)
if n!=1:raise SystemExit('apktool.yml targetSdkVersion not found')
meta.write_text(y,encoding='utf8')

print('Patched original Activity, Fragment and Manifest')

def raise_platform_compat(decoded):
    """Original libraries register receivers and pending intents the pre-Android 12 way."""
    receiver='Lcom/church/recordmod/PlatformCompat;->registerSystemReceiver(Landroid/content/Context;Landroid/content/BroadcastReceiver;Landroid/content/IntentFilter;)Landroid/content/Intent;'
    broadcast='Lcom/church/recordmod/PlatformCompat;->broadcast(Landroid/content/Context;ILandroid/content/Intent;I)Landroid/app/PendingIntent;'
    activity='Lcom/church/recordmod/PlatformCompat;->activity(Landroid/content/Context;ILandroid/content/Intent;I)Landroid/app/PendingIntent;'
    swaps=[
        ('smali/android/support/v7/app/AppCompatDelegateImpl$AutoNightModeManager.smali',
         'iget-object v2, p0, Landroid/support/v7/app/AppCompatDelegateImpl$AutoNightModeManager;->mAutoTimeChangeReceiverFilter:Landroid/content/IntentFilter;\n\n    invoke-virtual {v0, v1, v2}, Landroid/content/Context;->registerReceiver(Landroid/content/BroadcastReceiver;Landroid/content/IntentFilter;)Landroid/content/Intent;',
         'iget-object v2, p0, Landroid/support/v7/app/AppCompatDelegateImpl$AutoNightModeManager;->mAutoTimeChangeReceiverFilter:Landroid/content/IntentFilter;\n\n    invoke-static {v0, v1, v2}, '+receiver),
        ('smali/com/bumptech/glide/manager/DefaultConnectivityMonitor.smali',
         'invoke-direct {v2, v3}, Landroid/content/IntentFilter;-><init>(Ljava/lang/String;)V\n\n    invoke-virtual {v0, v1, v2}, Landroid/content/Context;->registerReceiver(Landroid/content/BroadcastReceiver;Landroid/content/IntentFilter;)Landroid/content/Intent;',
         'invoke-direct {v2, v3}, Landroid/content/IntentFilter;-><init>(Ljava/lang/String;)V\n\n    invoke-static {v0, v1, v2}, '+receiver),
        ('smali/com/google/android/exoplayer2/audio/AudioCapabilities.smali',
         'invoke-virtual {p0, v1, v0}, Landroid/content/Context;->registerReceiver(Landroid/content/BroadcastReceiver;Landroid/content/IntentFilter;)Landroid/content/Intent;',
         'invoke-static {p0, v1, v0}, '+receiver),
        ('smali/com/google/android/exoplayer2/audio/AudioCapabilitiesReceiver.smali',
         'invoke-virtual {v1, v0, v2}, Landroid/content/Context;->registerReceiver(Landroid/content/BroadcastReceiver;Landroid/content/IntentFilter;)Landroid/content/Intent;',
         'invoke-static {v1, v0, v2}, '+receiver),
        ('smali/android/support/v4/media/session/MediaSessionCompat.smali',
         'invoke-static {p1, v0, p4, v0}, Landroid/app/PendingIntent;->getBroadcast(Landroid/content/Context;ILandroid/content/Intent;I)Landroid/app/PendingIntent;',
         'invoke-static {p1, v0, p4, v0}, '+broadcast),
        ('smali/android/support/v4/media/session/MediaButtonReceiver.smali',
         'invoke-static {p0, v2, p2, p3}, Landroid/app/PendingIntent;->getBroadcast(Landroid/content/Context;ILandroid/content/Intent;I)Landroid/app/PendingIntent;',
         'invoke-static {p0, v2, p2, p3}, '+broadcast),
        ('smali/android/support/v7/widget/SearchView.smali',
         'invoke-static {v2, v3, v1, v4}, Landroid/app/PendingIntent;->getActivity(Landroid/content/Context;ILandroid/content/Intent;I)Landroid/app/PendingIntent;',
         'invoke-static {v2, v3, v1, v4}, '+activity),
    ]
    for rel,old,new in swaps:
        path=decoded/rel
        text=path.read_text(encoding='utf8')
        count=text.count(old)
        if count!=1: raise SystemExit(f'{rel} platform call found {count} times')
        path.write_text(text.replace(old,new,1),encoding='utf8')
    stack=decoded/'smali/android/support/v4/app/TaskStackBuilder.smali'
    old=('''.method public getPendingIntent(IILandroid/os/Bundle;)Landroid/app/PendingIntent;
    .locals 4

    .line 331
    iget-object v0, p0, Landroid/support/v4/app/TaskStackBuilder;->mIntents:Ljava/util/ArrayList;''')
    new=('''.method public getPendingIntent(IILandroid/os/Bundle;)Landroid/app/PendingIntent;
    .locals 4

    sget v0, Landroid/os/Build$VERSION;->SDK_INT:I

    const/16 v1, 0x17

    if-lt v0, v1, :logos_flags_ready

    const/high16 v0, 0x4000000

    or-int/2addr p2, v0

    :logos_flags_ready
    iget-object v0, p0, Landroid/support/v4/app/TaskStackBuilder;->mIntents:Ljava/util/ArrayList;''')
    text=stack.read_text(encoding='utf8')
    if text.count(old)!=1: raise SystemExit('TaskStackBuilder pending-intent prologue not found')
    stack.write_text(text.replace(old,new,1),encoding='utf8')

raise_platform_compat(root)
