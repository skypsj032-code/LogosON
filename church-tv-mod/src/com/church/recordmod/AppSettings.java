package com.church.recordmod;

import android.app.Activity;
import android.app.Application;
import android.content.Context;
import android.content.BroadcastReceiver;
import android.content.IntentFilter;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.pm.ActivityInfo;
import android.graphics.Color;
import android.net.ConnectivityManager;
import android.net.NetworkCapabilities;
import android.net.NetworkInfo;
import android.os.Build;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.FrameLayout;
import java.util.WeakHashMap;
import java.lang.ref.WeakReference;

/**
 * Persistent user preferences. Every visible toggle is consumed by real app
 * behaviour, rather than being a cosmetic settings screen.
 */
public final class AppSettings {
    public static final String ORIENTATION="orientation";
    /** When the user has never chosen a screen orientation preference. */
    public static final String ORIENTATION_DEFAULT="auto";
    public static final String PLAYBACK_ENGINE="playback_engine";
    public static final String PIP_HOME="pip_home";
    public static final String PIP_BUTTON="pip_button";
    public static final String BACKGROUND_AUDIO="background_audio";
    public static final String BACKGROUND_RECORD="background_record";
    public static final String VIDEO_RECORD="video_record";
    public static final String AUDIO_RECORD="audio_record";
    public static final String VIDEO_FORMAT="video_format";
    public static final String WIFI_ONLY="wifi_only";
    public static final String DOWNLOAD_WIFI_ONLY="download_wifi_only";
    public static final String LIVE_WAIT="live_wait";
    public static final String LIVE_INTERVAL="live_interval";
    public static final String LIVE_AUTO_RECORD="live_auto_record";
    public static final String SHOW_CONTROLS="show_controls";
    public static final String ICON_STYLE="launcher_icon_style";
    public static final String SCHEDULE_ENABLED="schedule_enabled";
    public static final String WIDGET_DURATION_MINUTES="widget_duration_minutes";
    static final String AUDIO_DURATION_MINUTES="audio_duration_minutes";
    public static final String WIDGET_WAIT_MINUTES="widget_wait_minutes";
    public static final String NOTIFICATION_DETAIL="notification_detail";
    public static final String USAGE_STATS_SEND=UsageStatsPolicy.PREF_SEND;
    private static final String STORE="church_tv_user_options_v3";
    // Widget quick-record duration: 0 means no app-defined automatic stop.
    // One duration for every manual recording/audio capture (in-app, widget, watch).
    // No new key: audio_duration_minutes becomes the single source. It is merged once,
    // the first time it is read or saved: if the live-screen/settings "녹음 길이" was
    // ever saved it wins, otherwise the widget value is carried over. Every save
    // writes both keys, so an older build reading either key sees the same limit.
    static int audioDuration(Context c){
        return captureDuration(c);
    }
    static void saveAudioDuration(Context c,int minutes){
        saveCaptureDuration(c,minutes);
    }
    static int captureDuration(Context c){
        SharedPreferences p=prefs(c);
        if(!p.contains(AUDIO_DURATION_MINUTES)){
            int value=Math.max(0,p.getInt(WIDGET_DURATION_MINUTES,0));
            p.edit().putInt(AUDIO_DURATION_MINUTES,value).apply();
            return value;
        }
        return Math.max(0,p.getInt(AUDIO_DURATION_MINUTES,0));
    }
    static void saveCaptureDuration(Context c,int minutes){
        if(minutes<0)throw new IllegalArgumentException("녹음·녹화 길이는 0분 이상이어야 해요.");
        prefs(c).edit().putInt(AUDIO_DURATION_MINUTES,minutes)
            .putInt(WIDGET_DURATION_MINUTES,minutes).apply();
        ChurchQuickWidget.updateAll(c);
    }
    public static int widgetDuration(Context c){
        return captureDuration(c);
    }
    public static void saveWidgetDuration(Context c,int minutes){
        saveCaptureDuration(c,minutes);
    }
    public static int widgetWaitMinutes(Context c){
        int value=prefs(c).getInt(WIDGET_WAIT_MINUTES,2);
        return value>=0 && value<=120?value:2;
    }
    public static void saveWidgetWaitMinutes(Context c,int minutes){
        if(minutes<0 || minutes>120)
            throw new IllegalArgumentException("라이브 대기는 0~120분으로 설정해 주세요.");
        prefs(c).edit().putInt(WIDGET_WAIT_MINUTES,minutes).apply();
        ChurchQuickWidget.updateAll(c);
    }
    public static String widgetDurationLabel(int minutes){
        if(minutes<=0)return "무제한";
        if(minutes>=60 && minutes%60==0)return (minutes/60)+"시간";
        return minutes+"분";
    }

    private static final WeakHashMap<Activity,Boolean> MENU_ATTACHED=new WeakHashMap<Activity,Boolean>();
    private static boolean registered=false;
    private static WeakReference<Activity> foreground=new WeakReference<Activity>(null);
    static boolean appInForeground(){
        return foreground.get()!=null;
    }
    private AppSettings(){}

    public static SharedPreferences prefs(Context c) {
        return c.getApplicationContext().getSharedPreferences(STORE,Context.MODE_PRIVATE);
    }
    public static boolean enabled(Context c,String key) {
        // 5.26.222: retired settings keep their fixed behavior for existing installs too.
        if(NOTIFICATION_DETAIL.equals(key)||BACKGROUND_RECORD.equals(key)||
                VIDEO_RECORD.equals(key)||AUDIO_RECORD.equals(key)||SHOW_CONTROLS.equals(key)||
                BACKGROUND_AUDIO.equals(key)||PIP_HOME.equals(key)||PIP_BUTTON.equals(key)||
                LIVE_WAIT.equals(key)||SCHEDULE_ENABLED.equals(key))return true;
        if(BACKGROUND_AUDIO.equals(key)||BACKGROUND_RECORD.equals(key)||
                PIP_HOME.equals(key)||PIP_BUTTON.equals(key)||
                VIDEO_RECORD.equals(key)||AUDIO_RECORD.equals(key)||
                LIVE_WAIT.equals(key)||SHOW_CONTROLS.equals(key)||
                SCHEDULE_ENABLED.equals(key)||NOTIFICATION_DETAIL.equals(key)||
                USAGE_STATS_SEND.equals(key)) {
            return prefs(c).getBoolean(key,true);
        }
        return prefs(c).getBoolean(key,false);
    }
    public static String get(Context c,String key,String defaultValue) {
        return prefs(c).getString(key,defaultValue);
    }
    public static int pollMs(Context c) {
        return 20000;
    }
    public static String autoRecord(Context c) {
        return "off";
    }
    public static boolean preferMp4(Context c) {
        return true;
    }

    public static String orientation(Context c) {
        return prefs(c).getString(ORIENTATION,ORIENTATION_DEFAULT);
    }
    private static int requested(Context c) {
        String mode=orientation(c);
        if("landscape".equals(mode))return ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE;
        if("auto".equals(mode))return ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR;
        return ActivityInfo.SCREEN_ORIENTATION_PORTRAIT;
    }
    public static void applyOrientation(Activity a) {
        if(a==null||a.isFinishing())return;
        if(a instanceof FullscreenPlayer.OrientationOwner &&
           ((FullscreenPlayer.OrientationOwner)a).isFullscreenPlayerActive())return;
        int mode=requested(a);
        if(a.getRequestedOrientation()!=mode)a.setRequestedOrientation(mode);
    }
    public static void switchOrientation(Activity a) {
        String now=orientation(a);
        String next="portrait".equals(now)?"landscape":"portrait";
        prefs(a).edit().putString(ORIENTATION,next).apply();
        applyOrientation(a);
    }
    // 5.26.222: recording and manual downloads use the single mobile-data confirmation.
    public static boolean wifiAllowed(Context c) {
        return true;
    }
    public static boolean downloadWifiAllowed(Context c){
        return true;
    }

    public static boolean wifiConnected(Context c) {
        try{
            ConnectivityManager cm=(ConnectivityManager)c.getSystemService(Context.CONNECTIVITY_SERVICE);
            if(cm==null)return false;
            if(Build.VERSION.SDK_INT>=23){
                if(cm.getActiveNetwork()==null)return false;
                NetworkCapabilities capabilities=cm.getNetworkCapabilities(cm.getActiveNetwork());
                return capabilities!=null&&capabilities.hasTransport(NetworkCapabilities.TRANSPORT_WIFI);
            }
            @SuppressWarnings("deprecation")
            NetworkInfo info=cm.getActiveNetworkInfo();
            return info!=null&&info.isConnected()&&info.getType()==ConnectivityManager.TYPE_WIFI;
        }catch(Exception ex){return false;}
    }

    public static void base(Activity a) {install(a,false);}
    public static void menu(Activity a) {install(a,true);}

    public static void install(final Activity a,boolean showMenu) {
        if(a==null)return;
        applyOrientation(a);
        LauncherIconManager.ensure(a);
        if(!registered) {
            registered=true;
            final String ownPackage=a.getPackageName();
            a.getApplication().registerActivityLifecycleCallbacks(new Application.ActivityLifecycleCallbacks() {
                @Override public void onActivityCreated(Activity activity,Bundle state){
                    // The original TV application's watchdog/login code can
                    // explicitly relaunch IntroActivity even after the user
                    // has opened Logosbox. It briefly covers the current
                    // screen with the legacy splash during Back navigation.
                    // Finish that redundant Activity before onStart/onResume.
                    if(activity.getClass().getName().equals(
                        "yonsei_church.yonsei.tv.view.Intro.IntroActivity") &&
                        MobileHomeActivity.hasActiveHome()){
                        AppLog.w("LogosboxMotion",
                            "SUPPRESS_LEGACY_INTRO_REENTRY");
                        activity.finish();
                    }
                }
                @Override public void onActivityStarted(Activity activity){}
                @Override public void onActivityResumed(Activity activity){
                    if(activity.getPackageName().equals(ownPackage)){
                        foreground=new WeakReference<Activity>(activity);
                        UsageHeartbeat.maybeSend(activity.getApplicationContext());
                        applyOrientation(activity);
                        // Pending filename prompts belong to the completed
                        // recording workflow. Never steal focus from video
                        // playback, audio editing, PiP or app navigation.
                    }
                }
                @Override public void onActivityPaused(Activity activity){
                    if(foreground.get()==activity)foreground.clear();
                }
                @Override public void onActivityStopped(Activity activity){}
                @Override public void onActivitySaveInstanceState(Activity activity,Bundle state){}
                @Override public void onActivityDestroyed(Activity activity){
                    MENU_ATTACHED.remove(activity);
                }
            });
            final BroadcastReceiver recordingReady=new BroadcastReceiver(){
                @Override public void onReceive(Context context,Intent intent){
                    // Notification and the file library expose filename
                    // editing. Avoid launching a blocking dialog over playback
                    // when a recording finishes in the background.
                }
            };
            IntentFilter finishFilter=new IntentFilter(RecordingNames.ACTION_READY);
            if(Build.VERSION.SDK_INT>=33)
                a.getApplicationContext().registerReceiver(recordingReady,finishFilter,
                    Context.RECEIVER_NOT_EXPORTED);
            else a.getApplicationContext().registerReceiver(recordingReady,finishFilter);
        }
        if(!showMenu||MENU_ATTACHED.containsKey(a))return;
        View decor=a.getWindow().getDecorView();
        if(!(decor instanceof FrameLayout))return;
        Button settings=new Button(a);
        settings.setText("설정");
        LogosIcons.start(settings, LogosIcons.Icon.SETTINGS);
        settings.setAllCaps(false);
        settings.setTextSize(12);
        settings.setTextColor(Color.WHITE);
        settings.setTypeface(AppleStyle.font(a,true));
        settings.setBackground(AppleStyle.rounded(a,0xdc1c1917,14));
        settings.setPadding(dp(a,12),dp(a,3),dp(a,12),dp(a,3));
        FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.TOP|Gravity.RIGHT);
        lp.rightMargin=dp(a,8);lp.topMargin=dp(a,36);
        ((FrameLayout)decor).addView(settings,lp);
        settings.setElevation(dp(a,26));
        settings.bringToFront();
        settings.setOnClickListener(new View.OnClickListener(){
            @Override public void onClick(View v){open(a);}
        });
        MENU_ATTACHED.put(a,Boolean.TRUE);
    }
    private static int dp(Context c,int n){
        return (int)(n*c.getResources().getDisplayMetrics().density+0.5f);
    }
    public static void open(Activity a){
        LogosMotion.start(a,new Intent(a,SettingsActivity.class));
    }
}
