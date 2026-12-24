package com.church.recordmod;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.os.Build;
import android.net.Uri;
import org.json.JSONArray;
import org.json.JSONObject;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Calendar;
import java.util.Date;
import java.util.List;
import java.util.Locale;

/** Up to 12 date-based, recurring, independently cancellable recording jobs. */
public final class ScheduledRecordingManager {
    private static final String PREFS="church_scheduled_recordings_v1";
    private static final String LIST="jobs";
    private static final String NEXT_ID="next_id";
    private static final String LAST_PROBLEM="last_problem";
    public static final String ONCE="once";
    public static final String DAILY="daily";
    public static final String WEEKLY="weekly";
    public static final int MAX_JOBS=12;
    private static final String CHANNEL="church_record_schedule_v1";
    private static final int NOTIFICATION_ID=9441;
    private ScheduledRecordingManager(){}

    public static final class Job {
        public final int id;
        public final long atMillis;
        public final int durationMinutes;
        public final String repeat,mode;
        public final boolean waitForLive;
        Job(int id,long atMillis,int durationMinutes,String repeat,String mode,boolean waitForLive){
            this.id=id;this.atMillis=atMillis;this.durationMinutes=durationMinutes;
            this.repeat=repeat;this.mode=mode;this.waitForLive=waitForLive;
        }
        JSONObject json(){
            JSONObject o=new JSONObject();
            try{
                o.put("id",id);o.put("at",atMillis);o.put("duration",durationMinutes);
                o.put("repeat",repeat);o.put("mode",mode);o.put("wait",waitForLive);
            }catch(Exception ignored){}
            return o;
        }
        public String description(){
            return new SimpleDateFormat("yyyy-MM-dd (E) HH:mm",Locale.KOREA)
                .format(new Date(atMillis))+" · "+durationMinutes+"분 · "+
                (RecordingService.MODE_AUDIO.equals(mode)?"M4A 음성":"MP4 영상")+" · "+
                (DAILY.equals(repeat)?"매일":WEEKLY.equals(repeat)?"매주":"1회");
        }
    }
    private static SharedPreferences prefs(Context c){
        return c.getApplicationContext().getSharedPreferences(PREFS,Context.MODE_PRIVATE);
    }
    public static List<Job> list(Context c){
        ArrayList<Job> jobs=new ArrayList<>();
        try{
            JSONArray data=new JSONArray(prefs(c).getString(LIST,"[]"));
            for(int n=0;n<data.length();n++){
                JSONObject o=data.optJSONObject(n);
                if(o==null)continue;
                int id=o.optInt("id",-1);
                long at=o.optLong("at",0);
                int duration=o.optInt("duration",0);
                String repeat=o.optString("repeat",ONCE);
                String mode=o.optString("mode","video");
                if(id<0||at<=0||duration<=0)continue;
                jobs.add(new Job(id,at,duration,repeat,mode,o.optBoolean("wait",true)));
            }
        }catch(Exception ignored){}
        return jobs;
    }
    private static void save(Context c,List<Job> jobs){
        JSONArray arr=new JSONArray();
        for(Job j:jobs)arr.put(j.json());
        prefs(c).edit().putString(LIST,arr.toString()).apply();
    }
    public static Job find(Context c,int id){
        for(Job j:list(c))if(j.id==id)return j;
        return null;
    }
    public static synchronized Job add(Context c,long at,int duration,String repeat,
                                        String mode,boolean wait){
        if(at<=System.currentTimeMillis()+5000)
            throw new IllegalArgumentException("현재 시각 이후로 예약해 주세요.");
        if(duration<1)throw new IllegalArgumentException("예약 길이는 1분 이상으로 입력해 주세요.");
        if(!ONCE.equals(repeat)&&!DAILY.equals(repeat)&&!WEEKLY.equals(repeat))
            throw new IllegalArgumentException("반복 설정이 잘못됐어요.");
        if(!ONCE.equals(repeat)&&at+duration*60000L>SchedulePolicy.nextOccurrence(at,repeat,at))
            throw new IllegalArgumentException("다음 반복 예약과 시간이 겹쳐요. 길이를 줄이거나 한 번만 예약해 주세요.");
        if(!"video".equals(mode)&&!RecordingService.MODE_AUDIO.equals(mode))
            throw new IllegalArgumentException("녹화 종류가 잘못됐어요.");
        List<Job> jobs=list(c);
        if(jobs.size()>=MAX_JOBS)
            throw new IllegalArgumentException("예약은 최대 "+MAX_JOBS+"개까지 할 수 있어요.");
        long now=System.currentTimeMillis();
        for(Job existing:jobs){
            if(SchedulePolicy.overlaps(at,duration,repeat,existing.atMillis,
                    existing.durationMinutes,existing.repeat,now))
                throw new IllegalArgumentException("기존 예약과 녹화 시간이 겹쳐요. 기존 예약을 확인해 주세요.\n"+
                    existing.description());
        }
        int id=prefs(c).getInt(NEXT_ID,0)+1;
        prefs(c).edit().putInt(NEXT_ID,id).apply();
        Job job=new Job(id,at,duration,repeat,mode,wait);
        jobs.add(job);save(c,jobs);
        armNext(c,job,System.currentTimeMillis());
        notifyNext(c);
        ChurchQuickWidget.updateAll(c);
        return job;
    }
    public static synchronized void delete(Context c,int id){
        List<Job> jobs=list(c);
        ArrayList<Job> kept=new ArrayList<>();
        for(Job j:jobs)if(j.id!=id)kept.add(j);
        save(c,kept);
        cancel(c,id);
        notifyNext(c);
        ChurchQuickWidget.updateAll(c);
    }
    public static long nextStart(Job j,long after){
        return SchedulePolicy.nextOccurrence(j.atMillis,j.repeat,after);
    }
    private static PendingIntent trigger(Context c,int id,boolean stop,int mode){
        Intent i=new Intent(c,RecordingAlarmReceiver.class);
        i.setAction(stop?RecordingAlarmReceiver.ACTION_STOP:RecordingAlarmReceiver.ACTION_START);
        i.setData(Uri.parse("churchtv://recording-schedule/"+
            id+(stop?"/stop":"/start")));
        i.putExtra("schedule_id",id);
        int flags=mode|PendingIntent.FLAG_UPDATE_CURRENT;
        if(Build.VERSION.SDK_INT>=23)flags|=PendingIntent.FLAG_IMMUTABLE;
        return PendingIntent.getBroadcast(c,(stop?200000:100000)+id,i,flags);
    }
    private static void scheduleAlarm(Context c,long when,PendingIntent p){
        AlarmManager am=(AlarmManager)c.getSystemService(Context.ALARM_SERVICE);
        if(am==null)return;
        if(Build.VERSION.SDK_INT>=23){
            if(Build.VERSION.SDK_INT<31||am.canScheduleExactAlarms()){
                try{am.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,when,p);return;}
                catch(SecurityException ignored){}
            }
            am.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP,when,p);
        }else if(Build.VERSION.SDK_INT>=19){
            am.setExact(AlarmManager.RTC_WAKEUP,when,p);
        }else am.set(AlarmManager.RTC_WAKEUP,when,p);
    }
    public static void armNext(Context c,Job j,long after){
        long next=nextStart(j,after);
        AlarmManager am=(AlarmManager)c.getSystemService(Context.ALARM_SERVICE);
        PendingIntent pending=trigger(c,j.id,false,0);
        if(next>0) scheduleAlarm(c,next,pending);
        else if(am!=null)am.cancel(pending);
    }
    static void armStop(Context c,int id,long at){
        if(at>System.currentTimeMillis())
            scheduleAlarm(c,at,trigger(c,id,true,0));
    }
    private static void cancel(Context c,int id){
        AlarmManager manager=(AlarmManager)c.getSystemService(Context.ALARM_SERVICE);
        if(manager==null)return;
        manager.cancel(trigger(c,id,false,0));
        manager.cancel(trigger(c,id,true,0));
    }
    public static void rescheduleAll(Context c){
        for(Job j:list(c))armNext(c,j,System.currentTimeMillis());
        notifyNext(c);
        ChurchQuickWidget.updateAll(c);
    }
    public static boolean exactAvailable(Context c){
        if(Build.VERSION.SDK_INT<31)return true;
        AlarmManager am=(AlarmManager)c.getSystemService(Context.ALARM_SERVICE);
        return am!=null&&am.canScheduleExactAlarms();
    }
    public static void fire(Context context,int id){
        Job j=find(context,id);
        if(j==null)return;
        long now=System.currentTimeMillis();
        // A stale, spoofed, or severely-delayed broadcast must not trigger a
        // recording outside its originally requested window.
        long latestDue=ONCE.equals(j.repeat)?j.atMillis:
             latestOccurrence(j,now);
        if(latestDue<=0||now+1500L<latestDue ||
            now>latestDue+j.durationMinutes*60000L){
            if(latestDue>0&&now>latestDue+j.durationMinutes*60000L)
                reportSkipped(context,id,"예약 시간이 지나 녹화하지 못했어요");
            armNext(context,j,now);
            return;
        }
        if(RecordingService.activeNow){
            reportSkipped(context,id,"다른 녹화가 진행 중이어서 예약을 시작하지 못했어요");
            armNext(context,j,now+1000);
            notifyNext(context);
            return;
        }
        long stopAt=latestDue+j.durationMinutes*60000L;
        armStop(context,id,stopAt);
        armNext(context,j,now+1000);
        notifyNext(context);
        Intent i=new Intent(context,RecordingService.class);
        i.setAction(RecordingService.ACTION_START);
        i.putExtra(RecordingService.EXTRA_MODE,j.mode);
        i.putExtra(RecordingService.EXTRA_RESOLVE_LIVE,true);
        i.putExtra(RecordingService.EXTRA_WAIT_LIVE,j.waitForLive);
        i.putExtra(RecordingService.EXTRA_WAIT_UNTIL,stopAt);
        i.putExtra(RecordingService.EXTRA_SCHEDULE_ID,j.id);
        if(!ForegroundServiceStarts.launch(context,i)){
            AppLog.e("ChurchSchedule","Scheduled foreground recording start denied");
            reportSkipped(context,id,"휴대폰에서 예약 녹화를 시작하지 못했어요");
            ChurchQuickWidget.updateAll(context);
        }
    }
    private static long latestOccurrence(Job j,long now){
        long upcoming=SchedulePolicy.nextOccurrence(j.atMillis,j.repeat,now);
        if(upcoming<=0)return -1;
        Calendar c=Calendar.getInstance();
        c.setTimeInMillis(upcoming);
        c.add(Calendar.DAY_OF_YEAR,DAILY.equals(j.repeat)?-1:-7);
        long previous=c.getTimeInMillis();
        return previous<j.atMillis?-1:previous;
    }
    public static String lastProblem(Context context){return prefs(context).getString(LAST_PROBLEM,"");}
    public static void clearLastProblem(Context context){prefs(context).edit().remove(LAST_PROBLEM).apply();}
    public static void reportSkipped(Context context,int id,String reason){
        Job job=find(context,id);
        String when=new SimpleDateFormat("M월 d일 HH:mm",Locale.KOREA).format(new Date());
        String message=when+" · "+reason+(job==null?"":"\n"+job.description());
        prefs(context).edit().putString(LAST_PROBLEM,message).commit();
        try{
            NotificationManager manager=(NotificationManager)context.getSystemService(Context.NOTIFICATION_SERVICE);
            if(manager==null)return;
            String channel="church_record_schedule_failures_v1";
            if(Build.VERSION.SDK_INT>=26)manager.createNotificationChannel(
                new NotificationChannel(channel,"예약 녹화 실패",NotificationManager.IMPORTANCE_DEFAULT));
            Intent open=new Intent(context,RecordingScheduleActivity.class);
            open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK|Intent.FLAG_ACTIVITY_CLEAR_TOP);
            open=FlutterNotificationRoute.open(context,"schedule",open);
            int flags=PendingIntent.FLAG_UPDATE_CURRENT;
            if(Build.VERSION.SDK_INT>=23)flags|=PendingIntent.FLAG_IMMUTABLE;
            PendingIntent tap=PendingIntent.getActivity(context,9443,open,flags);
            Notification.Builder builder=Build.VERSION.SDK_INT>=26?
                new Notification.Builder(context,channel):new Notification.Builder(context);
            manager.notify(9443,builder.setSmallIcon(android.R.drawable.stat_notify_error)
                .setContentTitle("예약 녹화를 시작하지 못했어요").setContentText(reason)
                .setStyle(new Notification.BigTextStyle().bigText(message))
                .setContentIntent(tap).setAutoCancel(true).build());
        }catch(Exception error){AppLog.w("ChurchSchedule","Cannot show failure notification",error);}
    }
    /** A separate low-priority notification summarizes the NEXT alarm. */
    public static void notifyNext(Context context){
        try{
            NotificationManager manager=(NotificationManager)
                context.getSystemService(Context.NOTIFICATION_SERVICE);
            if(manager==null)return;
            long nearest=Long.MAX_VALUE;
            Job upcoming=null;
            for(Job j:list(context)){
                long time=nextStart(j,System.currentTimeMillis());
                if(time>0&&time<nearest){nearest=time;upcoming=j;}
            }
            if(upcoming==null){
                manager.cancel(NOTIFICATION_ID);
                return;
            }
            if(Build.VERSION.SDK_INT>=26)
                manager.createNotificationChannel(new NotificationChannel(
                    CHANNEL,"연세중앙교회 예약 녹화",NotificationManager.IMPORTANCE_LOW));
            String day=new SimpleDateFormat("M월 d일 (E) HH:mm",Locale.KOREA)
                .format(new Date(nearest));
            boolean enabled=AppSettings.enabled(context,AppSettings.SCHEDULE_ENABLED);
            String summary=(RecordingService.MODE_AUDIO.equals(upcoming.mode)?
                "M4A 음성":"MP4 영상")+" · "+upcoming.durationMinutes+"분 · "+
                (enabled?(exactAvailable(context)?"정확한 알람 설정":"지연 가능 알람 설정"):
                 "설정에서 예약 일시 중지");
            Intent open=new Intent(context,RecordingScheduleActivity.class);
            open.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK|Intent.FLAG_ACTIVITY_CLEAR_TOP);
            open=FlutterNotificationRoute.open(context,"schedule",open);
            int flags=PendingIntent.FLAG_UPDATE_CURRENT;
            if(Build.VERSION.SDK_INT>=23)flags|=PendingIntent.FLAG_IMMUTABLE;
            PendingIntent manage=PendingIntent.getActivity(context,9441,open,flags);
            Intent remove=new Intent(context,RecordingAlarmReceiver.class);
            remove.setAction(RecordingAlarmReceiver.ACTION_REMOVE);
            remove.putExtra("schedule_id",upcoming.id);
            remove.setData(Uri.parse("churchtv://recording-schedule/"+upcoming.id+"/remove"));
            PendingIntent delete=PendingIntent.getBroadcast(context,9442,remove,flags);
            Notification.Builder builder=Build.VERSION.SDK_INT>=26?
                new Notification.Builder(context,CHANNEL):new Notification.Builder(context);
            Notification notice=builder.setSmallIcon(android.R.drawable.ic_menu_my_calendar)
                .setContentTitle((enabled?"다음 예약 ":"예약 일시중지 ")+day)
                .setContentText(summary).setStyle(new Notification.BigTextStyle().bigText(
                    summary+"\\n"+"다음 예약: "+day))
                .setOngoing(false).setOnlyAlertOnce(true)
                .setContentIntent(manage)
                .addAction(android.R.drawable.ic_menu_my_calendar,"예약 관리",manage)
                .addAction(android.R.drawable.ic_menu_close_clear_cancel,"예약 삭제",delete)
                .build();
            manager.notify(NOTIFICATION_ID,notice);
        }catch(Exception ex){
            AppLog.w("ChurchSchedule","Schedule notification update failed",ex);
        }
    }
    public static void stop(Context context,int scheduleId){
        Intent stop=new Intent(context,RecordingService.class);
        stop.setAction(RecordingService.ACTION_STOP_SCHEDULE);
        stop.putExtra(RecordingService.EXTRA_SCHEDULE_ID,scheduleId);
        try{context.startService(stop);}
        catch(Exception e){AppLog.w("ChurchSchedule","Stop action refused",e);}
    }
}
