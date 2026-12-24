package com.church.recordmod;

import android.app.PendingIntent;
import android.appwidget.AppWidgetManager;
import android.appwidget.AppWidgetProvider;
import android.content.ComponentName;
import android.content.Context;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.widget.RemoteViews;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/** Home-screen shortcuts with controls for the current recording. */
public class ChurchQuickWidget extends AppWidgetProvider {
    enum Variant {
        WATCH(ChurchWatchWidget.class,"church_widget_watch","시청 · 2×2"),
        QUICK(ChurchQuickWidget.class,"church_quick_widget","빠른 실행 · 4×2"),
        RECORDING(ChurchRecordingWidget.class,"church_widget_recording","녹화·녹음 · 4×2");

        final Class<? extends ChurchQuickWidget> provider;
        final String layout, label;
        Variant(Class<? extends ChurchQuickWidget> provider,String layout,String label){
            this.provider=provider;
            this.layout=layout;
            this.label=label;
        }
    }
    public static final String ACTION_VIDEO="com.church.recordmod.WIDGET_VIDEO";
    public static final String ACTION_AUDIO="com.church.recordmod.WIDGET_AUDIO";
    public static final String ACTION_STOP="com.church.recordmod.WIDGET_STOP";
    public static final String ACTION_REFRESH="com.church.recordmod.WIDGET_REFRESH";
    private static final Handler RESULT_HANDLER=new Handler(Looper.getMainLooper());
    private static final Handler WATCH_HANDLER=new Handler(Looper.getMainLooper());
    private static volatile String result="";
    private static volatile String watchCheck="";
    Variant variant(){return Variant.QUICK;}
    // Wait time and recording duration are separate persisted preferences.
    @Override public void onUpdate(Context context,AppWidgetManager manager,int[] ids){
        manager.updateAppWidget(ids,views(context,variant()));
    }
    @Override public void onReceive(Context context,Intent intent){
        super.onReceive(context,intent);
        // Intentionally never execute record/pause commands here. This widget
        // provider is exported for system updates; clicks use a private receiver.
        if(intent!=null && ACTION_REFRESH.equals(intent.getAction()))
            updateAll(context);
    }

    private static final String FLUTTER_BRIDGE = "com.church.logosbox.logosbox_app.LiveCaptureWidgetBridge";

    private static Class<?> flutterBridgeClass(Context context) {
        if (!FlutterNotificationRoute.isFlutterApp(context)) return null;
        try {
            return Class.forName(FLUTTER_BRIDGE, true, context.getClassLoader());
        } catch (Throwable ignored) {
            return null;
        }
    }

    private static boolean isFlutterCaptureActive(Context context) {
        Class<?> bridge = flutterBridgeClass(context);
        if (bridge == null) return false;
        try {
            return Boolean.TRUE.equals(bridge.getMethod("isActive").invoke(null));
        } catch (Throwable ignored) {
            return false;
        }
    }

    private static boolean isFlutterCaptureEnding(Context context) {
        Class<?> bridge = flutterBridgeClass(context);
        if (bridge == null) return false;
        try {
            return Boolean.TRUE.equals(bridge.getMethod("isEnding").invoke(null));
        } catch (Throwable ignored) {
            return false;
        }
    }

    private static long flutterCaptureToken(Context context) {
        Class<?> bridge = flutterBridgeClass(context);
        if (bridge == null) return 0L;
        try {
            Object v = bridge.getMethod("token").invoke(null);
            return v instanceof Number ? ((Number) v).longValue() : 0L;
        } catch (Throwable ignored) {
            return 0L;
        }
    }

    private static String flutterCaptureStatus(Context context) {
        Class<?> bridge = flutterBridgeClass(context);
        if (bridge == null) return "";
        try {
            Object v = bridge.getMethod("statusText").invoke(null);
            return v instanceof String ? (String) v : "";
        } catch (Throwable ignored) {
            return "";
        }
    }

    private static String startFlutterCapture(Context context, String kind, int minutes) {
        Class<?> bridge = flutterBridgeClass(context);
        if (bridge == null) return "unavailable";
        try {
            Object v = bridge.getMethod("start", Context.class, String.class, int.class)
                .invoke(null, context.getApplicationContext(), kind, minutes);
            return v instanceof String ? (String) v : "failed";
        } catch (Throwable ignored) {
            return "failed";
        }
    }

    private static boolean stopFlutterCapture(Context context, long token) {
        Class<?> bridge = flutterBridgeClass(context);
        if (bridge == null) return false;
        try {
            return Boolean.TRUE.equals(bridge.getMethod("stop", Context.class, long.class)
                .invoke(null, context.getApplicationContext(), token));
        } catch (Throwable ignored) {
            return false;
        }
    }

    static boolean handleQuickAction(Context context,Intent command){
        String action=command.getAction();
        if(action==null)return false;
        boolean accepted=false;
        if(ACTION_VIDEO.equals(action)||ACTION_AUDIO.equals(action)){
            if(FlutterNotificationRoute.isFlutterApp(context)){
                if(!isFlutterCaptureActive(context)&&!RecordingService.activeNow){
                    String kind=ACTION_AUDIO.equals(action)?"audio":"video";
                    int duration=AppSettings.widgetDuration(context);
                    String res=startFlutterCapture(context,kind,duration);
                    if("starting".equals(res)||"audio".equals(res)||"video".equals(res)){
                        accepted=true;
                    }else if("wifiOnly".equals(res)){
                        showResult(context,"Wi-Fi 연결 후 다시 시도해 주세요");
                    }else if("disabled".equals(res)){
                        showResult(context,"설정에서 녹음·녹화가 꺼져 있어요");
                    }else if("busyOther".equals(res)){
                        showResult(context,"이미 녹음·녹화가 진행 중이에요");
                    }else{
                        AppLog.e("ChurchWidget","Flutter quick capture failed: "+res);
                        showResult(context,"녹화 시작 실패: 앱에서 확인해 주세요");
                    }
                }
            }else if(!RecordingService.activeNow){
                RecordingService.showQuickCheck(context,
                    ACTION_AUDIO.equals(action)?"라이브 음성 녹음 준비 중":"라이브 영상 녹화 준비 중");
                Intent start=new Intent(context,RecordingService.class);
                start.setAction(RecordingService.ACTION_START);
                start.putExtra(RecordingService.EXTRA_MODE,
                    ACTION_AUDIO.equals(action)?RecordingService.MODE_AUDIO:"video");
                start.putExtra(RecordingService.EXTRA_RESOLVE_LIVE,true);
                // A user tapping the widget is willing to wait briefly for the official live opening.
                final int wait=AppSettings.widgetWaitMinutes(context);
                final int duration=AppSettings.widgetDuration(context);
                start.putExtra(RecordingService.EXTRA_WIDGET_DURATION_MINUTES,duration);
                start.putExtra(RecordingService.EXTRA_WAIT_LIVE,wait>0);
                // A zero-minute wait still needs ONE normal live-status check.
                // With deadline=now the original recorder would skip the check
                // altogether. Non-wait mode exits after its first API response.
                start.putExtra(RecordingService.EXTRA_WAIT_UNTIL,
                    System.currentTimeMillis()+(wait==0?30000L:wait*60000L));
                if(ForegroundServiceStarts.launch(context,start))accepted=true;
                else{
                    AppLog.e("ChurchWidget","Quick record start denied");
                    RecordingService.showQuickCheck(context,"녹화 시작 실패: 백그라운드 제한");
                }
            }
            updateAll(context);
        }else if(ACTION_STOP.equals(action)){
            long token=command.getLongExtra(RecordingService.EXTRA_CAPTURE_TOKEN,0);
            if(FlutterNotificationRoute.isFlutterApp(context)&&isFlutterCaptureActive(context)){
                if(stopFlutterCapture(context,token))accepted=true;
            }
            if(RecordingService.activeNow&&!RecordingService.finishingNow&&
               (token==0||token==RecordingService.captureToken())){
                Intent stop=new Intent(context,RecordingService.class);
                stop.setAction(RecordingService.ACTION_STOP);
                stop.putExtra(RecordingService.EXTRA_CAPTURE_TOKEN,RecordingService.captureToken());
                try{
                    context.startService(stop);
                    accepted=true;
                }catch(Exception ignored){}
            }
            updateAll(context);
        }else if(ACTION_REFRESH.equals(action)){
            updateAll(context);
        }
        return accepted;
    }

    private static int flags(){
        int f=PendingIntent.FLAG_UPDATE_CURRENT;
        if(Build.VERSION.SDK_INT>=23)f|=PendingIntent.FLAG_IMMUTABLE;
        return f;
    }
    private static PendingIntent broadcast(Context c,String action,int request){
        Intent i=new Intent(c,ChurchWidgetActionReceiver.class);
        i.setAction(action);
        return PendingIntent.getBroadcast(c,request,i,flags());
    }
    private static PendingIntent stop(Context c,long token){
        Intent i=new Intent(c,ChurchWidgetActionReceiver.class).setAction(ACTION_STOP)
            .setData(Uri.parse("logosbox:widget-save:"+token))
            .putExtra(RecordingService.EXTRA_CAPTURE_TOKEN,token);
        return PendingIntent.getBroadcast(c,613,i,flags());
    }
    private static PendingIntent open(Context c,Class<?> activity,int request,String tab){
        Intent i=new Intent(c,activity);
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK|Intent.FLAG_ACTIVITY_CLEAR_TOP);
        if(tab!=null)i.putExtra("open_tab",tab);
        return PendingIntent.getActivity(c,request,i,flags());
    }
    private static PendingIntent openFlutter(Context c,Class<?> fallbackActivity,int request,String tab,String screen){
        Intent launch=c.getPackageManager()!=null?c.getPackageManager().getLaunchIntentForPackage(c.getPackageName()):null;
        Intent i=launch!=null?new Intent(launch):new Intent(c,fallbackActivity);
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK|Intent.FLAG_ACTIVITY_CLEAR_TOP|Intent.FLAG_ACTIVITY_SINGLE_TOP);
        if(tab!=null)i.putExtra("open_tab",tab);
        if(screen!=null)i.putExtra("open_screen",screen);
        return PendingIntent.getActivity(c,request,i,flags());
    }
    private static int res(Context c,String name,String type){
        return c.getResources().getIdentifier(name,type,c.getPackageName());
    }
    private static RemoteViews views(Context c,Variant variant){
        RemoteViews v=new RemoteViews(c.getPackageName(),res(c,variant.layout,"layout"));
        if(variant!=Variant.RECORDING){
            v.setOnClickPendingIntent(res(c,"church_widget_live","id"),
                openFlutter(c,MobileHomeActivity.class,610,"live",null));
            v.setOnClickPendingIntent(res(c,"church_widget_library","id"),
                openFlutter(c,RecordingLibraryActivity.class,617,"library",null));
        }
        if(variant==Variant.WATCH){
            String check=watchCheck;
            int lineBreak=check.indexOf('\n');
            v.setViewVisibility(res(c,"church_widget_live_check","id"),check.isEmpty()?View.GONE:View.VISIBLE);
            if(lineBreak>=0){
                v.setTextViewText(res(c,"church_widget_live_status","id"),check.substring(0,lineBreak));
                v.setTextViewText(res(c,"church_widget_live_checked_at","id"),check.substring(lineBreak+1));
            }
            v.setContentDescription(res(c,"church_widget_live","id"),
                check.isEmpty()?"라이브 보기":"라이브 보기 · "+check.replace('\n',' '));
            return v;
        }
        v.setOnClickPendingIntent(res(c,"church_widget_header","id"),
            openFlutter(c,MobileHomeActivity.class,615,"home",null));
        boolean flutterActive=isFlutterCaptureActive(c);
        boolean legacyActive=RecordingService.activeNow;
        boolean active=flutterActive||legacyActive;
        boolean ending=flutterActive?isFlutterCaptureEnding(c):(legacyActive&&RecordingService.finishingNow);
        long token=flutterActive?flutterCaptureToken(c):(legacyActive?RecordingService.captureToken():0);
        v.setOnClickPendingIntent(res(c,"church_widget_video","id"),
            broadcast(c,ACTION_VIDEO,611));
        v.setOnClickPendingIntent(res(c,"church_widget_audio","id"),
            broadcast(c,ACTION_AUDIO,612));
        v.setOnClickPendingIntent(res(c,"church_widget_stop","id"),
            active&&!ending?stop(c,token):null);
        int discardId=res(c,"church_widget_discard","id");
        v.setViewVisibility(discardId,legacyActive&&!flutterActive?View.VISIBLE:View.GONE);
        v.setOnClickPendingIntent(discardId,
            legacyActive&&!flutterActive&&token!=0&&!ending?RecordingDiscardActivity.confirmationAction(c,token):null);
        v.setOnClickPendingIntent(res(c,"church_widget_schedules","id"),
            openFlutter(c,RecordingScheduleActivity.class,614,"library","schedules"));
        v.setOnClickPendingIntent(res(c,"church_widget_duration","id"),
            open(c,WidgetDurationActivity.class,616,null));
        v.setViewVisibility(res(c,"church_widget_idle_actions","id"),active?View.GONE:View.VISIBLE);
        v.setViewVisibility(res(c,"church_widget_active_actions","id"),active&&!ending?View.VISIBLE:View.GONE);
        v.setViewVisibility(res(c,"church_widget_duration","id"),active?View.GONE:View.VISIBLE);
        v.setViewVisibility(res(c,"church_widget_schedules","id"),active?View.GONE:View.VISIBLE);
        String scheduleTime="";
        if(!active){
            List<ScheduledRecordingManager.Job> entries=ScheduledRecordingManager.list(c);
            long nearest=Long.MAX_VALUE;
            for(ScheduledRecordingManager.Job j:entries){
                long next=ScheduledRecordingManager.nextStart(j,System.currentTimeMillis());
                if(next>0&&next<nearest)nearest=next;
            }
            if(nearest!=Long.MAX_VALUE){
                scheduleTime=new SimpleDateFormat("MM/dd HH:mm",Locale.KOREA).format(new Date(nearest));
            }
        }
        int scheduleId=res(c,"church_widget_schedules","id");
        v.setTextViewText(scheduleId,scheduleTime.isEmpty()?"예약":"예약\n"+scheduleTime);
        v.setContentDescription(scheduleId,scheduleTime.isEmpty()?"녹화 예약 열기":
            "다음 예약 "+scheduleTime+" · 녹화 예약 열기");
        String status=flutterActive?flutterCaptureStatus(c):(legacyActive?RecordingService.widgetStatus():result);
        v.setViewVisibility(res(c,"church_widget_title","id"),active?View.GONE:View.VISIBLE);
        v.setViewVisibility(res(c,"church_widget_status","id"),status.isEmpty()?View.GONE:View.VISIBLE);
        v.setTextViewText(res(c,"church_widget_status","id"),status);
        v.setContentDescription(res(c,"church_widget_header","id"),
            status.isEmpty()?"로고스박스 홈 열기":status+" · 로고스박스 홈 열기");
        String length=AppSettings.widgetDurationLabel(AppSettings.widgetDuration(c));
        v.setTextViewText(res(c,"church_widget_duration","id"),"시간 설정\n"+length);
        v.setContentDescription(res(c,"church_widget_duration","id"),"녹음·녹화 길이 설정 · "+length);
        return v;
    }
    static void showWatchCheck(Context context,boolean open){
        Context app=context.getApplicationContext();
        // ponytail: Date the snapshot so its capture time stays visible even if Android stops the app.
        String checkedAt=new SimpleDateFormat("MM/dd HH:mm",Locale.KOREA).format(new Date());
        String check=(open?"방송 중":"방송 대기")+"\n"+checkedAt+" 확인";
        WATCH_HANDLER.post(()->{
            if(check.equals(watchCheck))return;
            watchCheck=check;
            updateWidgets(app,Variant.WATCH);
            WATCH_HANDLER.removeCallbacksAndMessages(null);
            WATCH_HANDLER.postDelayed(()->{
                watchCheck="";
                updateWidgets(app,Variant.WATCH);
            },5*60*1000L);
        });
    }
    static void showResult(Context context,String message){
        Context app=context.getApplicationContext();
        RESULT_HANDLER.post(()->{
            RESULT_HANDLER.removeCallbacksAndMessages(null);
            result=message;
            updateAll(app);
            RESULT_HANDLER.postDelayed(()->{result="";updateAll(app);},12000);
        });
    }
    public static void updateAll(Context context){
        updateWidgets(context,Variant.values());
    }
    private static void updateWidgets(Context context,Variant... variants){
        try{
            AppWidgetManager mgr=AppWidgetManager.getInstance(context);
            for(Variant variant:variants){
                int[] ids=mgr.getAppWidgetIds(new ComponentName(context,variant.provider));
                if(ids.length>0)mgr.updateAppWidget(ids,views(context,variant));
            }
        }catch(Exception ignored){}
    }
}
