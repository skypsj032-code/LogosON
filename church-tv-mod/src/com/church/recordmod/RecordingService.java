package com.church.recordmod;

import android.app.AlarmManager;
import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.os.SystemClock;
import android.content.ContentResolver;
import android.content.ContentValues;
import android.content.Intent;
import android.net.Uri;
import android.os.Build;
import android.os.Environment;
import android.os.IBinder;
import android.os.Handler;
import android.os.Looper;
import android.os.PowerManager;
import android.provider.MediaStore;
import java.io.BufferedReader;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.FileInputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URI;
import java.net.URL;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.HashSet;
import java.util.Locale;
import java.util.Set;

/**
 * Personal-use recorder for unprotected HTTPS/HTTP direct MP4 and MPEG-TS HLS.
 * Rejects encrypted / DRM HLS and fragmented MP4; no authentication bypass.
 * Uses network stream (not MediaProjection), so screen may be turned off.
 */
public class RecordingService extends Service {
    public static final String ACTION_START="com.church.recordmod.REC_START";
    public static final String ACTION_STOP="com.church.recordmod.REC_STOP";
    private static final String ACTION_STOP_AT_LIMIT="com.church.recordmod.REC_STOP_AT_LIMIT";
    static final String ACTION_DISCARD="com.church.recordmod.REC_DISCARD";
    static final String EXTRA_CAPTURE_TOKEN="capture_token";
    public static final String ACTION_STOP_SCHEDULE="com.church.recordmod.REC_STOP_SCHEDULE";
    public static final String EXTRA_RESOLVE_LIVE="resolve_live";
    public static final String EXTRA_WAIT_LIVE="wait_for_live";
    public static final String EXTRA_WAIT_UNTIL="live_deadline";
    public static final String EXTRA_SCHEDULE_ID="schedule_id";
    public static final String EXTRA_WIDGET_DURATION_MINUTES="widget_duration_minutes";
    public static final String EXTRA_URL="record_url";
    public static final String EXTRA_MODE="record_mode";
    public static final String EXTRA_IS_LIVE="record_source_live";
    public static final String MODE_AUDIO="audio";
    static final String AUDIO_FOLDER="연세중앙교회 녹음";
    static final String OWNED_FINISHED_MEDIA=MediaStore.MediaColumns.RELATIVE_PATH+" = ? AND "+
        MediaStore.MediaColumns.OWNER_PACKAGE_NAME+" = ? AND "+MediaStore.MediaColumns.IS_PENDING+" = 0";
    public interface CaptureGuard { boolean otherCaptureActive(); }
    public static volatile CaptureGuard captureGuard;
    public static volatile boolean activeNow=false;
    public static volatile boolean recordingAudioNow=false;
    public static volatile boolean finishingNow=false;
    private static RecordingService instance;
    private static volatile RecordingEnd currentEnd;
    static long captureToken(){
        RecordingEnd end=currentEnd;
        return end==null?0:end.token;
    }
    static boolean discardingNow(){
        RecordingEnd end=currentEnd;
        return end!=null&&end.isDiscarding();
    }
    static String finishingLabel(){return discardingNow()?"취소 중…":"파일 저장 중…";}
    private static volatile File activeCaptureFile;
    public static boolean isActiveCapture(File file){
        File active=activeCaptureFile;
        return active!=null&&file!=null&&active.equals(file);
    }
    private static volatile String widgetState="";
    private static volatile long captureStartElapsed,publicBytes;
    /** Elapsed time of the running capture (0 when idle). */
    static long captureElapsedMs(){
        long start=captureStartElapsed;
        return activeNow&&start>0?Math.max(0,SystemClock.elapsedRealtime()-start):0;
    }
    public static String publicStatus(){
        return RecordingProgress.status(widgetState,captureStartElapsed,SystemClock.elapsedRealtime(),
            publicBytes,activeNow,finishingNow);
    }
    static String widgetStatus(){
        if(finishingNow)return finishingLabel();
        long start=captureStartElapsed;
        if(!activeNow||start<=0)return widgetState;
        return (recordingAudioNow?"녹음 중":"녹화 중")+" · "+duration(SystemClock.elapsedRealtime()-start);
    }
    // Called on the main thread by in-process controls, including the watch listener.
    static boolean requestFinish(long token,boolean discard){
        RecordingService service=instance;
        return service!=null&&service.finishCapture(token,discard);
    }
    public static void showQuickCheck(android.content.Context context,String text){
        widgetState=text==null?"라이브 방송 확인 중":text;
        ChurchQuickWidget.updateAll(context);
    }
    private volatile boolean resolveLive;
    private volatile boolean waitForLive;
    private volatile long liveWaitDeadlineMillis;
    private volatile long scheduledStopMillis;
    private volatile long captureStartedElapsedRealtime;
    private volatile long captureDeadlineElapsedRealtime;
    private volatile int scheduleId=-1;
    private volatile int captureLimitMinutes=0;
    private static final int LIMIT_ALARM_REQUEST=9213;
    private volatile boolean fromQuickWidget=false;
    private volatile long startWallClock;
    private volatile long lastUiUpdate;
    private static final String CHANNEL="church_recording_v1";
    private static final String FINISHED_CHANNEL="church_completed_recording_v2";
    private static final int ID=9212;
    private static final int PLAYLIST_LIMIT=2*1024*1024;
    private static final long MIN_CACHE_FREE_BYTES=96L*1024L*1024L;
    private volatile boolean running;
    private volatile Thread task;
    private volatile HttpURLConnection current;
    private volatile Uri destination;
    private volatile Uri savedMediaUri;
    private volatile String savedMediaMime;
    private volatile String savedMediaName;
    private volatile String originalStreamUrl;
    private volatile boolean sourceIsLive=true;
    private volatile long written;
    private volatile File captureTempFile;
    private volatile boolean captureNeedsRemux;
    private volatile boolean recoveryPending;
    private volatile boolean hadNetworkInterruption;
    private volatile boolean completedWasAudio;
    private volatile String state="녹화 준비 중";
    private final Handler progressHandler=new Handler(Looper.getMainLooper());
    private static final String AUDIO_SAVED_CHANNEL="logosbox_audio_saved_v1";
    private long lastWearState;
    private final Runnable progressTick=new Runnable(){
        @Override public void run(){
            if(!running||finishingNow)return;
            long remaining=captureRemainingMillis();
            if(remaining==0&&activeNow){
                logRecLimit("TICK_STOP","limit");
                requestFinish(captureToken(),false);
                return;
            }
            if(captureStartElapsed>0)updateStatus();
            long now=SystemClock.elapsedRealtime();
            if(recordingAudioNow&&now-lastWearState>=10*60_000L){
                lastWearState=now;
                WearCaptureSync.publish(RecordingService.this);
            }
            progressHandler.postDelayed(this,Math.min(10_000L,remaining));
        }
    };

    @Override public void onCreate(){
        super.onCreate();
        instance=this;
        if(Build.VERSION.SDK_INT>=26) {
            NotificationManager nm=(NotificationManager)getSystemService(NOTIFICATION_SERVICE);
            nm.createNotificationChannel(new NotificationChannel(CHANNEL,
                 "연세중앙교회 백그라운드 녹화",NotificationManager.IMPORTANCE_LOW));
            nm.createNotificationChannel(new NotificationChannel(FINISHED_CHANNEL,
                 "연세중앙교회 저장 영상 열기",NotificationManager.IMPORTANCE_DEFAULT));
            NotificationChannel audioSaved=new NotificationChannel(AUDIO_SAVED_CHANNEL,
                 "녹음 저장 완료",NotificationManager.IMPORTANCE_DEFAULT);
            audioSaved.enableVibration(true);
            nm.createNotificationChannel(audioSaved);
        }
    }

    @Override public int onStartCommand(Intent intent,int flags,int startId){
        if(intent==null)return START_NOT_STICKY;
        boolean discard=ACTION_DISCARD.equals(intent.getAction());
        boolean limit=ACTION_STOP_AT_LIMIT.equals(intent.getAction());
        if(discard || limit || ACTION_STOP.equals(intent.getAction()) ||
           ACTION_STOP_SCHEDULE.equals(intent.getAction())) {
            if(ACTION_STOP_SCHEDULE.equals(intent.getAction())&&
                 (scheduleId<0||scheduleId!=intent.getIntExtra(EXTRA_SCHEDULE_ID,-1)))
                return START_NOT_STICKY;
            if(task==null||currentEnd==null){stopSelf();return START_NOT_STICKY;}
            long token=intent.getLongExtra(EXTRA_CAPTURE_TOKEN,discard||limit?0:captureToken());
            if(limit){
                if(token!=captureToken()||!deadlineReached())return START_NOT_STICKY;
                logRecLimit("ALARM_STOP","limit");
            }
            finishCapture(token,discard);
            return START_NOT_STICKY;
        }
        if(!ACTION_START.equals(intent.getAction()))return START_NOT_STICKY;
        // Stopping capture starts a potentially long finalization. Do not let
        // another request reuse this service while that worker still owns it.
        if(running||activeNow||task!=null||(captureGuard!=null&&captureGuard.otherCaptureActive())){
            int skipped=intent.getIntExtra(EXTRA_SCHEDULE_ID,-1);
            if(skipped>=0)ScheduledRecordingManager.reportSkipped(this,skipped,
                "다른 녹화가 진행 중이거나 저장 중이어서 예약을 시작하지 못했어요");
            abortStartWithoutCapture("다른 녹화가 진행 중이에요");
            return START_NOT_STICKY;
        }
        final String url=intent.getStringExtra(EXTRA_URL);
        resolveLive=intent.getBooleanExtra(EXTRA_RESOLVE_LIVE,false);
        sourceIsLive=resolveLive||intent.getBooleanExtra(EXTRA_IS_LIVE,true);
        waitForLive=intent.getBooleanExtra(EXTRA_WAIT_LIVE,false);
        liveWaitDeadlineMillis=intent.getLongExtra(EXTRA_WAIT_UNTIL,0);
        scheduleId=intent.getIntExtra(EXTRA_SCHEDULE_ID,-1);
        fromQuickWidget=intent.hasExtra(EXTRA_WIDGET_DURATION_MINUTES);
        int configured=intent.getIntExtra(EXTRA_WIDGET_DURATION_MINUTES,0);
        String recordMode=intent.getStringExtra(EXTRA_MODE);
        if(!sourceIsLive && MODE_AUDIO.equals(recordMode) && !MobileHomeActivity.hasTvEngine()){
            abortStartWithoutCapture("라이브 방송에서만 녹음할 수 있어요");
            return START_NOT_STICKY;
        }
        captureLimitMinutes=RecordingLimitPolicy.resolveMinutes(scheduleId>=0,fromQuickWidget,configured,
            MODE_AUDIO.equals(recordMode),AppSettings.audioDuration(this),AppSettings.widgetDuration(this));
        // Calendar reservations stop at their own absolute end time.
        // Widget duration is timed separately after the live stream opens.
        scheduledStopMillis=scheduleId>=0?liveWaitDeadlineMillis:0;
        if(scheduleId>=0 && !AppSettings.enabled(this,AppSettings.SCHEDULE_ENABLED)){
            abortStartWithoutCapture("자동 예약 녹화가 설정에서 꺼져 있어요");
            return START_NOT_STICKY;
        }
        if(!resolveLive &&
           (url==null||!(url.startsWith("https://")||url.startsWith("http://")))) {
            abortStartWithoutCapture("녹화할 방송 주소가 없어요");
            return START_NOT_STICKY;
        }
        if(!AppSettings.wifiAllowed(this)){
            abortStartWithoutCapture("Wi-Fi 전용 녹화 설정으로 시작하지 못했어요");
            return START_NOT_STICKY;
        }
        recordingAudioNow=MODE_AUDIO.equals(intent.getStringExtra(EXTRA_MODE));
        completedWasAudio=recordingAudioNow;
        if(recordingAudioNow && !AppSettings.enabled(this,AppSettings.AUDIO_RECORD)){
            abortStartWithoutCapture("설정에서 라이브 음성 녹음이 꺼져 있어요");
            return START_NOT_STICKY;
        }
        if(!recordingAudioNow && !AppSettings.enabled(this,AppSettings.VIDEO_RECORD)){
            abortStartWithoutCapture("설정에서 라이브 영상 녹화가 꺼져 있어요");
            return START_NOT_STICKY;
        }
        startWallClock=System.currentTimeMillis();
        captureStartElapsed=0;publicBytes=0;
        RecordingEnd ending=new RecordingEnd(SystemClock.elapsedRealtimeNanos());
        currentEnd=ending;
        running=true;activeNow=true;finishingNow=false;written=0;
        state=resolveLive?"라이브 방송 시작 확인 중":
            (recordingAudioNow?"음성 녹음 연결 중":"영상 녹화 연결 중");
        destination=null;savedMediaUri=null;savedMediaMime=null;savedMediaName=null;originalStreamUrl=url;
        recoveryPending=false;
        hadNetworkInterruption=false;
        widgetState=state;
        ForegroundServiceNotifications.promote(this, ID, notifyBuild(state, true),
            ForegroundServiceNotifications.TYPE_MEDIA_PROCESSING);
        if(recordingAudioNow){
            lastWearState=SystemClock.elapsedRealtime();
            WearCaptureSync.publish(this);
        }
        progressHandler.removeCallbacks(progressTick);
        progressHandler.postDelayed(progressTick,10000);
        ChurchQuickWidget.updateAll(this);
        PlaybackSessionService.recordingStateChanged();
        task=new Thread(new Runnable(){
            @Override public void run(){record(url,ending);}
        },"ChurchRecorder");
        task.start();
        return START_NOT_STICKY;
    }

    private boolean finishCapture(long token,boolean discard){
        RecordingEnd end=currentEnd;
        if(token==0||task==null||end==null||!end.request(token,discard))return false;
        finishingNow=true;
        state=discard?"저장하지 않고 취소하는 중":recordingAudioNow?"녹음 중지 · 파일 저장 중":"녹화 중지 · 파일 저장 중";
        lastUiUpdate=0;
        running=false;
        interruptCapture();
        updateStatus();
        PlaybackSessionService.recordingStateChanged();
        return true;
    }

    private void interruptCapture(){
        Thread worker=task;if(worker!=null)worker.interrupt();
        HttpURLConnection connection=current;
        // ponytail: Close only the current connection. Its existing timeout bounds slow teardown.
        if(connection!=null)new Thread(connection::disconnect,"ChurchRecorderDisconnect").start();
    }

    /** Network streaming is independent of any Activity or screen visibility. */
    private void record(String url,RecordingEnd ending) {
        File captured=null;
        File converted=null;
        PowerManager.WakeLock cpu=null;
        OutputStream destStream=null;
        boolean published=false;
        boolean audio=recordingAudioNow;
        boolean fallbackAac=false;
        boolean originalPreserved=false;
        boolean playbackUnverified=false;
        int originalScheduleId=scheduleId;
        long captureStartedAt=startWallClock;
        String outcome="녹화 종료";
        try {
            PowerManager pm=(PowerManager)getSystemService(POWER_SERVICE);
            if(pm!=null){
                cpu=pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK,"ChurchMod:Recording");
                cpu.acquire();
            }
            File cache=getExternalCacheDir();
            if(cache==null)cache=getCacheDir();
            String workingUrl=url;
            if(resolveLive){
                workingUrl=waitForAvailableLive();
                if(workingUrl==null)throw new IOException(
                    waitForLive?"예약 종료까지 라이브 방송이 열리지 않았어요":
                        "현재 진행 중인 라이브 방송이 없어요");
                originalStreamUrl=workingUrl;
            }
            if(!running)throw new InterruptedException();
            captureStartedAt=System.currentTimeMillis();
            boolean hls=isHls(workingUrl);
            captureNeedsRemux=audio || (hls && AppSettings.preferMp4(this));
            captureStartedElapsedRealtime=SystemClock.elapsedRealtime();
            captureDeadlineElapsedRealtime=RecordingLimitPolicy.deadlineElapsed(
                captureStartedElapsedRealtime,captureLimitMinutes);
            if(captureDeadlineElapsedRealtime>0||scheduledStopMillis>0){
                armCaptureLimitAlarm();
                logRecLimit("ARM",scheduledStopMillis>0?"schedule_end":"stream_open");
            }else if(fromQuickWidget){
                android.util.Log.i("ChurchRecorder","WIDGET_RECORD_STOP_POLICY unlimited");
            }
            // Record into durable app files, not an evictable cache. A process
            // kill or failed publication must not silently erase the capture.
            captured=RecordingRecovery.createCapture(this,audio,hls);
            activeCaptureFile=captured;
            captureTempFile=captured;
            state=audio?"음성 녹음 연결 중":"영상 녹화 연결 중";
            updateStatus();
            String captureError=null;
            OutputStream raw=null;
            try {
                raw=new FileOutputStream(captured);
                if(hls)recordHls(workingUrl,raw);else copy(workingUrl,raw);
            }catch(InterruptedException stop){
                outcome=deadlineReached()?"설정한 녹화 시간이 끝났어요":"녹화가 중지됐어요";
                Thread.interrupted(); // clear interrupt so we can finalize the file
            }catch(Exception error){
                captureError=error.getMessage()==null?error.getClass().getSimpleName():error.getMessage();
                if(!running) outcome="녹화 중지";
                else outcome="연결 오류: "+captureError;
                Thread.interrupted();
            }finally{
                if(raw!=null)try{raw.flush();raw.close();}catch(IOException ignored){}
                HttpURLConnection c=current;if(c!=null)c.disconnect();
                current=null;
            }
            if(deadlineReached())logRecLimit("STOP","duration_limit");
            // Capture stop time, not the later conversion/save time.
            if(ending.finish()){
                outcome="파일을 저장하지 않고 취소했어요.";
                return;
            }
            finishingNow=true;
            state=audio?"음성 파일 저장 중":"영상 파일 저장 중";
            lastUiUpdate=0;
            updateStatus();
            PlaybackSessionService.recordingStateChanged();
            long recordingEndedAt=System.currentTimeMillis();
            if(captured==null || captured.length()<512){
                if(captureError!=null)throw new IOException("저장할 데이터가 없습니다: "+captureError);
                throw new IOException("저장할 영상 데이터가 없습니다");
            }
            state=audio?"음성 파일 저장 중":"영상 파일 저장 중";
            updateStatus();
            File finished=captured;
            // Android MediaStore normalizes video/mp2t to .m2ts. Use the
            // matching extension to avoid accidental *.ts.m2ts names.
            String ext=hls?".m2ts":".mp4";
            String mime=hls?"video/mp2t":"video/mp4";
            String conversionError=null;
            if((hls && AppSettings.preferMp4(this)) || audio) {
                converted=File.createTempFile("church_final_",audio?".m4a":".mp4",cache);
                try {
                    StreamFinalizer.remux(captured,converted,audio,captureLimitUs());
                    finished=converted;
                    ext=audio?".m4a":".mp4";
                    mime=audio?"audio/mp4":"video/mp4";
                }catch(Exception error){
                    conversionError=error.getMessage();
                    AppLog.w("ChurchRecorder",
                        "MP4/M4A remux unavailable; preserving audio via fallback",error);
                    if(audio){
                        // Do not delete the user's full recording when the
                        // device's MediaMuxer rejects live PTS. AAC ADTS is
                        // losslessly playable and avoids the fragile MP4 muxer.
                        if(converted!=null)converted.delete();
                        converted=File.createTempFile("church_audio_recovery_",".aac",cache);
                        try{
                            StreamFinalizer.extractAdtsAac(captured,converted);
                            ext=".aac";
                            mime="audio/aac";
                            finished=converted;
                            fallbackAac=true;
                        }catch(Exception audioError){
                            AppLog.w("ChurchRecorder",
                                "AAC recovery failed; preserving original capture",audioError);
                            // Even when audio extraction fails, don't erase a
                            // long stream. Preserve the original readable media.
                            finished=captured;
                            ext=hls?".m2ts":".mp4";
                            mime=hls?"video/mp2t":"video/mp4";
                            originalPreserved=true;
                        }
                    }else{
                        // Never label an MPEG-TS stream as MP4.
                        if(!hls)throw new IOException("MP4 변환 불가: "+conversionError);
                        ext=".m2ts";mime="video/mp2t";finished=captured;
                    }
                }
            }
            // Compare the saved tracks to the source, without claiming that
            // every phone's hardware decoder has successfully played them.
            // IMPORTANT: never delete a captured worship service merely because
            // this device's MediaExtractor cannot verify its format.
            try{
                boolean expectedAudio=false;
                if(!audio){
                    try{expectedAudio=StreamFinalizer.hasTrack(captured,"audio/");}
                    catch(IOException unknown){AppLog.w("ChurchRecorder","Source audio track unknown",unknown);}
                }
                StreamFinalizer.verifyPlayable(finished,
                    audio && mime.startsWith("audio/"),expectedAudio);
            }catch(Exception verifyError){
                AppLog.w("ChurchRecorder",
                    "Playable media verification failed; preserving capture",verifyError);
                if(captured==null || captured.length()<512)
                    throw new IOException("녹화 원본 파일이 비어 있습니다",verifyError);
                finished=captured;
                ext=hls?".m2ts":".mp4";
                mime=hls?"video/mp2t":"video/mp4";
                originalPreserved=true;
                playbackUnverified=true;
                conversionError="이 기기에서 재생 확인이 되지 않음";
            }
            String playbackTitle=null;
            PlaybackSessionService playback=PlaybackSessionService.get();
            if(playback!=null)playbackTitle=playback.getTitle();
            String name=RecordingNames.generatedName(audio,ext,captureStartedAt,recordingEndedAt,playbackTitle);
            state="파일 저장 중 · "+name;
            updateStatus();
            destStream=openOutput(name,mime);
            long copied=0;
            try(FileInputStream input=new FileInputStream(finished);OutputStream output=destStream) {
                byte[] buffer=new byte[65536];int n;
                while((n=input.read(buffer))!=-1){output.write(buffer,0,n);copied+=n;}
                output.flush();
            }finally{destStream=null;}
            if(copied!=finished.length()||copied<512)
                throw new IOException("녹화본이 끝까지 저장되지 않았습니다");
            if(destination!=null&&Build.VERSION.SDK_INT>=29){
                try(android.os.ParcelFileDescriptor check=getContentResolver().openFileDescriptor(destination,"r")){
                    if(check==null)throw new IOException("저장한 녹화본을 다시 열지 못했습니다");
                    long savedSize=check.getStatSize();
                    if(savedSize>=0&&savedSize!=finished.length())
                        throw new IOException("저장된 녹화본의 크기가 일치하지 않습니다");
                }
            }
            finishOutput(true);
            savedMediaUri=destination;
            if(savedMediaUri==null && Build.VERSION.SDK_INT<29) {
                File privateFile=new File(getExternalFilesDir(Environment.DIRECTORY_MOVIES),name);
                savedMediaUri=Uri.fromFile(privateFile);
            }
            savedMediaMime=mime;
            savedMediaName=name;
            RecordingNames.enqueue(this,savedMediaUri,name,mime);
            published=true;
            outcome=playbackUnverified?
                "파일은 저장했지만 이 앱에서 재생을 확인하지 못했어요: "+name:
                audio?
                (originalPreserved?"음성만 저장하지 못해 방송 원본을 보관했어요: ":
                 "음성 저장 완료: ")+name:
                "영상 저장 완료: "+name;
            if(captureError!=null && captureError.contains("복구 실패"))
                outcome="녹화가 중단되어 일부만 저장됨: "+name;
            else if(captureError!=null)
                outcome="연결이 끊겨 일부만 저장됐어요. 파일을 확인해 주세요: "+name;
            else if(hadNetworkInterruption)
                outcome="연결이 끊겼다가 다시 이어졌어요. 일부 구간이 비었을 수 있어요: "+name;
        }catch(Exception ex){
            if(ending.finish()){
                outcome="파일을 저장하지 않고 취소했어요.";
                return;
            }
            AppLog.e("ChurchRecorder","Recording could not be saved",ex);
            String why=ex.getMessage();
            outcome=why!=null&&why.contains("지원하지")?
                "이 방송은 녹화·녹음할 수 없어요.":
                "저장하지 못했어요. 인터넷 연결과 저장 공간을 확인해 주세요.";
            if(originalScheduleId>=0)ScheduledRecordingManager.reportSkipped(this,originalScheduleId,
                "예약 녹화를 저장하지 못했어요. 저장 공간과 인터넷 연결을 확인해 주세요.");
            if(destStream!=null){try{destStream.close();}catch(IOException ignored){}destStream=null;}
            if(!published)try{finishOutput(false);}catch(IOException ignored){}
        }finally{
            running=false;finishingNow=true;
            progressHandler.removeCallbacks(progressTick);
            resolveLive=false;waitForLive=false;liveWaitDeadlineMillis=0;
            cancelCaptureLimitAlarm();
            scheduledStopMillis=0;scheduleId=-1;
            captureLimitMinutes=0;fromQuickWidget=false;
            captureStartedElapsedRealtime=0;captureDeadlineElapsedRealtime=0;
            HttpURLConnection c=current;if(c!=null)c.disconnect();
            current=null;
            if(destStream!=null)try{destStream.close();}catch(IOException ignored){}
            if(captured!=null){
                if(ending.isDiscarding()||published||captured.length()<512){
                    if(!captured.delete()&&captured.exists()){
                        AppLog.w("ChurchRecorder","Could not remove completed temporary capture");
                        if(ending.isDiscarding()){
                            recoveryPending=captured.length()>=512;
                            outcome=recoveryPending?"임시 파일을 지우지 못했어요. 보관함에서 확인해 주세요.":
                                "임시 파일을 지우지 못했어요.";
                        }
                    }
                }else{
                    recoveryPending=true;
                    outcome=outcome+" · 보관함에서 복구할 수 있어요";
                }
            }
            if(converted!=null)converted.delete();
            captureTempFile=null;
            activeCaptureFile=null;
            captureNeedsRemux=false;
            if(cpu!=null&&cpu.isHeld())cpu.release();
            state=outcome;
            widgetState=outcome;
            activeNow=false;recordingAudioNow=false;
            if(audio)WearCaptureSync.publish(this);
            NotificationManager nm=(NotificationManager)getSystemService(NOTIFICATION_SERVICE);
            nm.notify(ID+1,notifyBuild(state,false));
            if(published){
                // Android blocks forced background Activity launches over lock.
                // A visible screen prompts now; otherwise notification or next
                // foreground launch opens the persisted naming queue.
                Intent ready=new Intent(RecordingNames.ACTION_READY);
                ready.setPackage(getPackageName());
                sendBroadcast(ready);
            }
            ChurchQuickWidget.showResult(this,published?"저장 완료":
                ending.isDiscarding()&&!recoveryPending?"저장 없이 취소했어요":outcome);
            currentEnd=null;
            task=null;
            finishingNow=false;
            PlaybackSessionService.recordingStateChanged();
            stopForeground(true);
            stopSelf();
        }
    }

    private boolean deadlineReached(){
        return captureRemainingMillis()==0;
    }
    private long captureRemainingMillis(){
        return RecordingLimitPolicy.remainingMillis(captureDeadlineElapsedRealtime,
            SystemClock.elapsedRealtime(),scheduledStopMillis,System.currentTimeMillis());
    }
    private void logRecLimit(String phase,String reason){
        PowerManager power=(PowerManager)getSystemService(POWER_SERVICE);
        boolean screenOn=power!=null&&power.isInteractive();
        boolean foreground=AppSettings.appInForeground();
        long elapsed=captureStartedElapsedRealtime>0?
            SystemClock.elapsedRealtime()-captureStartedElapsedRealtime:0;
        android.util.Log.i("ChurchRecorder","REC_LIMIT phase="+phase+" reason="+reason
            +" limitMin="+captureLimitMinutes
            +" startedElapsed="+captureStartedElapsedRealtime
            +" deadlineElapsed="+captureDeadlineElapsedRealtime
            +" deadlineWall="+scheduledStopMillis
            +" elapsedMs="+elapsed
            +" screenOn="+screenOn+" appForeground="+foreground);
    }
    private void armCaptureLimitAlarm(){
        try{
            AlarmManager alarm=(AlarmManager)getSystemService(ALARM_SERVICE);
            if(alarm==null)return;
            Intent stop=new Intent(this,RecordingService.class);
            stop.setAction(ACTION_STOP_AT_LIMIT);
            stop.putExtra(EXTRA_CAPTURE_TOKEN,captureToken());
            int flags=PendingIntent.FLAG_UPDATE_CURRENT;
            if(Build.VERSION.SDK_INT>=23)flags|=PendingIntent.FLAG_IMMUTABLE;
            PendingIntent pending=PendingIntent.getService(this,LIMIT_ALARM_REQUEST,stop,flags);
            boolean scheduled=scheduledStopMillis>0;
            int clock=scheduled?AlarmManager.RTC_WAKEUP:AlarmManager.ELAPSED_REALTIME_WAKEUP;
            long trigger=scheduled?scheduledStopMillis:captureDeadlineElapsedRealtime;
            boolean exact=Build.VERSION.SDK_INT<31||alarm.canScheduleExactAlarms();
            if(Build.VERSION.SDK_INT>=23){
                if(exact){
                    try{alarm.setExactAndAllowWhileIdle(clock,trigger,pending);}
                    catch(SecurityException denied){exact=false;}
                }
                if(!exact)alarm.setAndAllowWhileIdle(clock,trigger,pending);
            }else alarm.setExact(clock,trigger,pending);
            logRecLimit("ALARM_ARM","clock="+(scheduled?"wall":"elapsed")+" exact="+exact);
        }catch(Exception error){
            AppLog.w("ChurchRecorder","REC_LIMIT alarm arm failed",error);
        }
    }
    private void cancelCaptureLimitAlarm(){
        try{
            Intent stop=new Intent(this,RecordingService.class);
            stop.setAction(ACTION_STOP_AT_LIMIT);
            int flags=PendingIntent.FLAG_UPDATE_CURRENT;
            if(Build.VERSION.SDK_INT>=23)flags|=PendingIntent.FLAG_IMMUTABLE;
            PendingIntent pending=PendingIntent.getService(this,LIMIT_ALARM_REQUEST,stop,flags);
            AlarmManager alarm=(AlarmManager)getSystemService(ALARM_SERVICE);
            if(alarm!=null)alarm.cancel(pending);
        }catch(Exception ignored){}
    }
    private long captureLimitUs(){
        return captureLimitMinutes>0?captureLimitMinutes*60_000_000L:Long.MAX_VALUE;
    }
    /** Check the public liveflag rather than trying to bypass scheduled access. */
    private String waitForAvailableLive() throws Exception {
        String lastProblem="";
        long until=liveWaitDeadlineMillis>0?liveWaitDeadlineMillis:
            System.currentTimeMillis()+120000L;
        while(running&&!Thread.currentThread().isInterrupted()&&System.currentTimeMillis()<until){
            try{
                LiveBroadcastApi.LiveInfo info=LiveBroadcastApi.current(this);
                if(info.open && info.url!=null)return info.url;
                lastProblem=info.message;
                state="라이브 시작 대기 중";
            }catch(Exception ex){
                lastProblem=ex.getMessage()==null?"서버 통신 오류":ex.getMessage();
                state="라이브 서버 재연결 중";
            }
            updateStatus();
            if(!waitForLive)break;
            long remaining=until-System.currentTimeMillis();
            if(remaining<=0)break;
            Thread.sleep(Math.max(200,Math.min(10000,remaining)));
        }
        if(!running)throw new InterruptedException();
        if(!lastProblem.isEmpty())
            android.util.Log.i("ChurchRecorder","Live unavailable: "+lastProblem);
        return null;
    }
    private void announceFailure(String message){
        if(scheduleId>=0)ScheduledRecordingManager.reportSkipped(this,scheduleId,message);
        state=message;widgetState=message;
        try{
            NotificationManager nm=(NotificationManager)getSystemService(NOTIFICATION_SERVICE);
            nm.notify(ID+1,notifyBuild(message,false));
        }catch(Exception ignored){}
        ChurchQuickWidget.updateAll(this);
    }
    /** Satisfies the FGS startForeground deadline when capture never begins. */
    private void abortStartWithoutCapture(String message){
        announceFailure(message);
        try{
            ForegroundServiceNotifications.promote(this, ID, notifyBuild(message, true),
                ForegroundServiceNotifications.TYPE_MEDIA_PROCESSING);
            if(Build.VERSION.SDK_INT>=24)stopForeground(STOP_FOREGROUND_REMOVE);
            else stopForeground(true);
        }catch(Exception ignored){}
        stopSelf();
    }
    private static String duration(long millis){
        long t=Math.max(0,millis/1000L);
        return String.format(Locale.KOREA,"%02d:%02d:%02d",
            t/3600,(t/60)%60,t%60);
    }

    private OutputStream openOutput(String name,String type) throws IOException {
        if(Build.VERSION.SDK_INT>=29) {
            ContentValues v=new ContentValues();
            boolean audio=type.startsWith("audio/");
            v.put(MediaStore.MediaColumns.DISPLAY_NAME,name);
            v.put(MediaStore.MediaColumns.MIME_TYPE,type);
            v.put(MediaStore.MediaColumns.RELATIVE_PATH,
                  (audio?Environment.DIRECTORY_MUSIC:Environment.DIRECTORY_MOVIES)
                     +(audio?"/"+AUDIO_FOLDER:"/연세중앙교회 녹화"));
            v.put(MediaStore.MediaColumns.IS_PENDING,1);
            ContentResolver cr=getContentResolver();
            destination=cr.insert(audio?MediaStore.Audio.Media.EXTERNAL_CONTENT_URI:
                MediaStore.Video.Media.EXTERNAL_CONTENT_URI,v);
            if(destination==null)throw new IOException("미디어 저장 위치 생성 실패");
            OutputStream stream=cr.openOutputStream(destination);
            if(stream==null)throw new IOException("저장소 열기 실패");
            return stream;
        }
        File dir=getExternalFilesDir(Environment.DIRECTORY_MOVIES);
        if(dir==null)throw new IOException("저장 폴더를 찾을 수 없습니다");
        if(!dir.isDirectory()&&!dir.mkdirs())throw new IOException("저장 폴더 생성 실패");
        return new FileOutputStream(new File(dir,name));
    }

    private void finishOutput(boolean keep) throws IOException {
        if(Build.VERSION.SDK_INT<29 || destination==null)return;
        if(!keep){
            try{getContentResolver().delete(destination,null,null);}
            catch(Exception ex){AppLog.e("ChurchRecorder","Cleanup failed",ex);}
            return;
        }
        // Android hides pending media from the library; failure cannot be
        // silently ignored or a saved recording appears to be missing.
        ContentValues v=new ContentValues();
        v.put(MediaStore.MediaColumns.IS_PENDING,0);
        try{
            int changed=getContentResolver().update(destination,v,null,null);
            if(changed<1)throw new IOException("녹화 파일 공개 처리에 실패했어요 (MediaStore)");
        }catch(SecurityException e){throw new IOException("녹화 파일 저장 권한이 없습니다",e);}
    }

    private HttpURLConnection connect(String path)throws IOException {
        HttpURLConnection c=(HttpURLConnection)new URL(path).openConnection();
        c.setInstanceFollowRedirects(true);
        c.setConnectTimeout(12000);c.setReadTimeout(15000);
        c.setRequestProperty("User-Agent","Mozilla/5.0 (Android) ChurchRecorder/1.0");
        c.setRequestProperty("Accept-Encoding","identity");
        current=c;
        int code=c.getResponseCode();
        if(code<200||code>=300){c.disconnect();throw new IOException("HTTP "+code);}
        return c;
    }

    private boolean isHls(String url)throws IOException {
        if(url.toLowerCase(Locale.US).contains(".m3u8"))return true;
        HttpURLConnection c=connect(url);
        try{
            String ct=c.getContentType();
            if(ct!=null&&(ct.contains("mpegurl")||ct.contains("m3u")))return true;
            byte[] bytes=new byte[7];
            int n=c.getInputStream().read(bytes);
            return n==7&&"#EXTM3U".equals(new String(bytes,"UTF-8"));
        }finally{c.disconnect();current=null;}
    }

    private String playlist(String url)throws IOException {
        HttpURLConnection c=connect(url);
        try{
            InputStream in=c.getInputStream();
            ByteArrayOutputStream b=new ByteArrayOutputStream();
            byte[] buf=new byte[4096];int n;
            while((n=in.read(buf))>=0){
                if(!running)throw new IOException("녹화 중단");
                if(b.size()+n>PLAYLIST_LIMIT)throw new IOException("HLS 재생목록 용량 제한");
                b.write(buf,0,n);
            }
            return b.toString("UTF-8");
        }finally{c.disconnect();current=null;}
    }

    private static String variant(String list,String base) {
        String best=null;
        int bestRate=-1,rate=0;
        boolean next=false;
        for(String line:list.split("\\r?\\n")) {
            line=line.trim();
            if(line.startsWith("#EXT-X-STREAM-INF:")){
                next=true;rate=0;
                int p=line.indexOf("BANDWIDTH=");
                if(p>=0){
                    String tail=line.substring(p+10);
                    int k=0;while(k<tail.length()&&Character.isDigit(tail.charAt(k)))k++;
                    try{rate=Integer.parseInt(tail.substring(0,k));}catch(Exception ignored){}
                }
            }else if(next&&!line.isEmpty()&&!line.startsWith("#")){
                next=false;
                if(best==null||rate>bestRate){
                    best=URI.create(base).resolve(line).toString();bestRate=rate;
                }
            }
        }
        return best;
    }

    /**
     * Reserve room for the finished MediaStore file. For HLS->MP4 or M4A,
     * both the converted temp file and the final output may coexist with
     * the capture temp file, so stopping only at 96MB was unsafe.
     */
    private void checkStorage() throws IOException{
        File directory=captureTempFile==null?getExternalFilesDir(null):captureTempFile.getParentFile();
        if(directory==null)directory=getFilesDir();
        if(directory==null)return;
        long extra=MIN_CACHE_FREE_BYTES;
        File capturedNow=captureTempFile;
        if(capturedNow!=null){
            long size=Math.max(0,capturedNow.length());
            int copies=captureNeedsRemux?2:1;
            if(size>(Long.MAX_VALUE-extra)/copies)
                extra=Long.MAX_VALUE;
            else extra+=size*copies;
        }
        long free=directory.getUsableSpace();
        if(free<extra)
            throw new IOException("녹화본 변환 및 저장에 필요한 공간이 부족해 "+
                "파일 보존을 위해 녹화를 종료합니다. "+
                "필요한 여유 공간: "+(extra/1048576L)+"MB, 현재: "+(free/1048576L)+"MB");
    }

    private static final class UnsupportedStreamException extends IOException {
        UnsupportedStreamException(String reason){super(reason);}
    }
    private static final class RecordingStorageException extends IOException {
        RecordingStorageException(String reason,Exception cause){super(reason,cause);}
    }
    private void recordHls(String input,OutputStream out)throws Exception {
        String target=input;
        Set<String> seen=new HashSet<String>();
        int noUpdate=0,failures=0,variantDepth=0;
        boolean resolved=false;
        boolean joinLiveEdge=captureLimitUs()!=Long.MAX_VALUE;
        // Raw transport streams can only be cut at complete segment boundaries.
        long rawRemainingUs=!recordingAudioNow&&!AppSettings.preferMp4(this)?captureLimitUs():Long.MAX_VALUE;
        while(running&&!Thread.currentThread().isInterrupted()&&!deadlineReached()){
            checkStorage();
            try{
                String m=playlist(target);
                if(!m.trim().startsWith("#EXTM3U"))throw new UnsupportedStreamException("HLS 재생목록이 아닙니다");
                if(!resolved){
                    String next=variant(m,target);
                    if(next!=null){
                        if(++variantDepth>4)throw new UnsupportedStreamException("HLS 방송 주소가 너무 많이 중첩되어 있습니다");
                        target=next;
                        continue;
                    }
                    resolved=true;
                }
                if(m.contains("#EXT-X-MAP"))throw new UnsupportedStreamException("fMP4 HLS는 지원하지 않습니다");
                if(m.contains("#EXT-X-BYTERANGE"))throw new UnsupportedStreamException("바이트 범위 HLS는 지원하지 않습니다");
                boolean end=false,expects=false;
                long sequence=-1,segmentIndex=0;
                if(m.contains("#EXT-X-ENDLIST"))joinLiveEdge=false;
                String edgeUrl=null,edgeKey=null;
                long listedUs=0,edgeUs=0;
                int newCount=0,period=2000;
                for(String raw:m.split("\\r?\\n")){
                    if(!running||deadlineReached())throw new InterruptedException();
                    String line=raw.trim();
                    if(line.startsWith("#EXT-X-KEY:")&&!line.contains("METHOD=NONE"))
                        throw new UnsupportedStreamException("암호화/DRM HLS 녹화는 지원하지 않습니다");
                    if(line.startsWith("#EXT-X-MEDIA-SEQUENCE:")){
                        try{sequence=Long.parseLong(line.substring(line.indexOf(':')+1).trim());}
                        catch(NumberFormatException ignored){sequence=-1;}
                    }
                    if(line.startsWith("#EXT-X-TARGETDURATION:")){
                        try{period=1000*Integer.parseInt(line.substring(line.indexOf(':')+1));}
                        catch(NumberFormatException ignored){}
                    }
                    if(line.startsWith("#EXT-X-ENDLIST"))end=true;
                    if(line.startsWith("#EXTINF:")){
                        expects=true;
                        int comma=line.indexOf(',');
                        try{listedUs=Math.max(0L,Math.round(Double.parseDouble(
                            line.substring(8,comma<0?line.length():comma))*1_000_000));}
                        catch(NumberFormatException invalid){listedUs=0;}
                    }
                    else if(expects&&!line.isEmpty()&&!line.startsWith("#")){
                        expects=false;
                        String seg=URI.create(target).resolve(line).toString();
                        String key=sequence>=0?"sequence:"+(sequence+segmentIndex):"url:"+seg;
                        segmentIndex++;
                        if(joinLiveEdge){
                            if(edgeKey!=null)seen.add(edgeKey);
                            edgeUrl=seg;edgeKey=key;edgeUs=listedUs;
                        }else if(!seen.contains(key)){
                            if(listedUs>rawRemainingUs)return;
                            copyHlsSegment(seg,out);
                            seen.add(key);
                            newCount++;
                            android.util.Log.i("ChurchRecorder","REC_AV_SYNC segment seq="+(sequence+segmentIndex-1)
                                +" listedUs="+listedUs+" written="+written+" remainingUs="+rawRemainingUs);
                            if(rawRemainingUs!=Long.MAX_VALUE)rawRemainingUs-=listedUs;
                        }
                    }
                }
                if(edgeUrl!=null){
                    if(edgeUs>rawRemainingUs)return;
                    copyHlsSegment(edgeUrl,out);
                    seen.add(edgeKey);
                    joinLiveEdge=false;
                    newCount++;
                    if(rawRemainingUs!=Long.MAX_VALUE)rawRemainingUs-=edgeUs;
                }
                if(failures>0){
                    android.util.Log.i("ChurchRecorder","REC_HLS_RESUMED");
                    failures=0;
                    state=recordingAudioNow?"방송 연결이 다시 이어졌어요 · 녹음 중":"방송 연결이 다시 이어졌어요 · 녹화 중";
                    lastUiUpdate=0;updateStatus();
                }
                if(end)return;
                updateStatus();
                noUpdate=newCount==0?noUpdate+1:0;
                if(noUpdate>40)throw new IOException("방송 데이터가 갱신되지 않습니다");
                Thread.sleep(Math.max(1000,Math.min(5000,period/2)));
            }catch(UnsupportedStreamException unsupported){
                throw unsupported;
            }catch(RecordingStorageException storage){
                throw storage;
            }catch(IOException network){
                if(!running||deadlineReached()||Thread.currentThread().isInterrupted())
                    throw new InterruptedException();
                // A storage failure is not repaired by retrying the network.
                checkStorage();
                hadNetworkInterruption=true;
                failures++;
                AppLog.w("ChurchRecorder","REC_AV_SYNC HLS_RETRY count="+failures
                    +" written="+written+" remainingUs="+rawRemainingUs,network);
                if(failures>5)throw new IOException("방송 연결 복구 실패: "+network.getMessage(),network);
                AppLog.w("ChurchRecorder","REC_HLS_RETRY "+failures,network);
                state="방송에 다시 연결하고 있어요";
                lastUiUpdate=0;updateStatus();
                Thread.sleep(Math.min(10000L,2000L*failures));
            }
        }
    }

    /** Append only a complete segment, so reconnecting cannot duplicate half a segment. */
    private void copyHlsSegment(String url,OutputStream destination)throws Exception{
        File base=getExternalCacheDir();
        if(base==null)base=getCacheDir();
        File part;
        try{part=File.createTempFile("church_segment_",".part",base);}
        catch(IOException error){throw new RecordingStorageException("방송 조각 저장 위치 오류",error);}
        HttpURLConnection connection=null;
        long startedAt=android.os.SystemClock.elapsedRealtime();
        long expected=-1;
        long received=0;
        String responseLength=null;
        try{
            connection=connect(url);
            expected=connection.getContentLengthLong();
            responseLength=connection.getHeaderField("Content-Length");
            String transferEncoding=connection.getHeaderField("Transfer-Encoding");
            android.util.Log.i("ChurchRecorder","HLS_SEGMENT_GET url="+url
                +" code="+connection.getResponseCode()
                +" expected="+expected+" headerCL="+responseLength
                +" transfer="+(transferEncoding==null?"":transferEncoding)
                +" ua="+connection.getRequestProperty("User-Agent")
                +" accept="+connection.getRequestProperty("Accept-Encoding"));
            try(InputStream input=connection.getInputStream();FileOutputStream temp=new FileOutputStream(part)){
                byte[] bytes=new byte[32768];int count;
                while(running&&!Thread.currentThread().isInterrupted()&&!deadlineReached()&&
                      (count=input.read(bytes))!=-1){
                    try{temp.write(bytes,0,count);}
                    catch(IOException error){throw new RecordingStorageException("방송 조각 저장 오류",error);}
                    received+=count;
                }
                temp.flush();
            }
            if(!running||Thread.currentThread().isInterrupted()||deadlineReached())throw new InterruptedException();
            if(received<=0||(expected>=0&&received!=expected)){
                long elapsed=android.os.SystemClock.elapsedRealtime()-startedAt;
                AppLog.w("ChurchRecorder","HLS_SEGMENT_INCOMPLETE url="+url
                    +" received="+received+" expected="+expected+" headerCL="+responseLength
                    +" elapsedMs="+elapsed);
                throw new IOException("방송 조각을 끝까지 받지 못했습니다");
            }
            android.util.Log.i("ChurchRecorder","HLS_SEGMENT_OK url="+url+" bytes="+received
                +" elapsedMs="+(android.os.SystemClock.elapsedRealtime()-startedAt)
                +" totalWritten="+written);
            try(FileInputStream complete=new FileInputStream(part)){
                byte[] bytes=new byte[32768];int count;
                while((count=complete.read(bytes))!=-1)destination.write(bytes,0,count);
                destination.flush();
            }catch(IOException error){throw new RecordingStorageException("녹화 원본 저장 오류",error);}
            reportCaptured(received);
        }catch(Exception error){
            long elapsed=android.os.SystemClock.elapsedRealtime()-startedAt;
            AppLog.w("ChurchRecorder","HLS_SEGMENT_FAIL url="+url
                +" received="+received+" expected="+expected
                +" headerCL="+(responseLength==null?"":responseLength)
                +" elapsedMs="+elapsed,error);
            throw error;
        }finally{
            if(connection!=null)connection.disconnect();
            current=null;
            part.delete();
        }
    }

    private void reportCaptured(long count){
        if(count<=0)return;
        boolean first=written==0;
        written+=count;
        publicBytes=written;
        if(first&&!finishingNow){
            captureStartElapsed=Math.max(1,SystemClock.elapsedRealtime());
            state=recordingAudioNow?"음성 녹음 중":"영상 녹화 중";
            lastUiUpdate=0;
            updateStatus();
        }
    }

    private void copy(String url,OutputStream out)throws Exception {
        HttpURLConnection c=connect(url);
        long lastUpdate=written;
        try {
            InputStream in=c.getInputStream();
            byte[] buf=new byte[32768];int n;
            while(running&&!Thread.currentThread().isInterrupted()&&!deadlineReached()&&
                   (n=in.read(buf))!=-1) {
                out.write(buf,0,n);
                reportCaptured(n);
                if(written-lastUpdate>1024*1024){
                    lastUpdate=written;
                    checkStorage();
                    updateStatus();
                }
            }
            out.flush();
            if(!running||Thread.currentThread().isInterrupted()||deadlineReached())
                throw new InterruptedException();
        }finally{c.disconnect();current=null;}
    }

    private static int mutableFlags() {
        int flags=PendingIntent.FLAG_UPDATE_CURRENT;
        if(Build.VERSION.SDK_INT>=23)flags|=PendingIntent.FLAG_IMMUTABLE;
        return flags;
    }

    private PendingIntent openPlayer(){
        Intent i;
        if(originalStreamUrl!=null){
            i=new Intent(this,MobilePlayerActivity.class);
            i.putExtra(PlaybackSource.recordingPlayerExtra(sourceIsLive),originalStreamUrl);
        }else{
            i=new Intent(this,MobileHomeActivity.class);
            i.putExtra("open_tab","live");
        }
        i=FlutterNotificationRoute.open(this,originalStreamUrl!=null?"player":"live",i);
        i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK|Intent.FLAG_ACTIVITY_CLEAR_TOP|
                    Intent.FLAG_ACTIVITY_SINGLE_TOP);
        return PendingIntent.getActivity(this,92,i,mutableFlags());
    }
    private Notification notifyBuild(String message,boolean ongoing) {
        boolean details=AppSettings.enabled(this,AppSettings.NOTIFICATION_DETAIL);
        boolean savedAudio=!ongoing&&savedMediaUri!=null&&savedMediaMime!=null&&savedMediaMime.startsWith("audio/");
        // ponytail: Let Android bridge the save notification from the phone to the watch once.
        // The watch app only publishes the ongoing shortcut.
        Notification.Builder b=Build.VERSION.SDK_INT>=26?
              new Notification.Builder(this,ongoing?CHANNEL:savedAudio?AUDIO_SAVED_CHANNEL:FINISHED_CHANNEL):
              new Notification.Builder(this);
        boolean capturing=ongoing&&!finishingNow&&written>0&&captureStartElapsed>0;
        String title=ongoing?(finishingNow?
            (discardingNow()?"녹화·녹음 취소 중":recordingAudioNow?"음성 파일 저장 중":"영상 파일 저장 중"):
            (written<=0?(recordingAudioNow?"음성 녹음 연결 중":"영상 녹화 연결 중"):
            (recordingAudioNow?"음성 녹음 중":"영상 녹화 중"))):
            savedMediaUri!=null?(completedWasAudio?"녹음 저장 완료 · 이름 정하기":"녹화 저장 완료 · 이름 정하기"):
                (completedWasAudio?"음성 녹음 결과":"영상 녹화 결과");
        long elapsed=capturing?Math.max(0,SystemClock.elapsedRealtime()-captureStartElapsed):0;
        String size=String.format(Locale.KOREA,"%.1f MB",written/1048576.0);
        String recorderMode=scheduleId>=0?"예약 녹화":
            (fromQuickWidget?(recordingAudioNow?"위젯 녹음":"위젯 녹화"):
                (recordingAudioNow?"수동 녹음":"수동 녹화"));
        long remainingMillis=captureRemainingMillis();
        String remaining=remainingMillis!=Long.MAX_VALUE?" · 남은 "+duration(remainingMillis):
            fromQuickWidget?" · 수동 종료":"";
        String detail=details && capturing?
            duration(elapsed)+" 경과  ·  "+size+
            "  ·  "+recorderMode+remaining:
            message;
        String content=ongoing&&details&&capturing?message+"  ·  "+detail:message;
        b.setSmallIcon(ongoing?android.R.drawable.stat_sys_download:
                       android.R.drawable.stat_sys_download_done)
         .setContentTitle(title)
         .setContentText(content)
         .setSubText(capturing&&details?"연세중앙교회":null)
         .setWhen(capturing?System.currentTimeMillis()-elapsed:System.currentTimeMillis())
         .setShowWhen(!ongoing||capturing)
         .setUsesChronometer(capturing)
         .setOnlyAlertOnce(ongoing).setOngoing(ongoing).setAutoCancel(!ongoing)
         .setGroup(ongoing?"church_active_recording":"church_completed_recording")
         .setCategory(ongoing?Notification.CATEGORY_SERVICE:Notification.CATEGORY_STATUS)
         .setStyle(new Notification.BigTextStyle().bigText(content));
        if(ongoing){
            long token=captureToken();
            if(!finishingNow&&token!=0){
                Intent stop=new Intent(this,RecordingService.class).setAction(ACTION_STOP)
                    .setData(Uri.parse("logosbox:save-recording:"+token))
                    .putExtra(EXTRA_CAPTURE_TOKEN,token);
                PendingIntent stopButton=PendingIntent.getService(this,83,stop,mutableFlags());
                b.addAction(android.R.drawable.ic_media_pause,"중지·저장",stopButton);
                b.addAction(android.R.drawable.ic_menu_close_clear_cancel,RecordingDiscardActivity.LABEL,
                    RecordingDiscardActivity.confirmationAction(this,token));
            }
            PendingIntent now=openPlayer();
            b.setContentIntent(now);
            Intent schedules=new Intent(this,RecordingScheduleActivity.class);
            schedules.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            schedules=FlutterNotificationRoute.open(this,"schedule",schedules);
            PendingIntent calendar=PendingIntent.getActivity(this,96,schedules,mutableFlags());
            b.addAction(android.R.drawable.ic_menu_my_calendar,"예약",calendar);
        }else if(savedMediaUri!=null){
            Intent naming=new Intent(this,RecordingNameActivity.class);
            naming.setAction("com.church.recordmod.NAME_SAVED_RECORDING");
            naming.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK|Intent.FLAG_ACTIVITY_CLEAR_TOP);
            naming.setData(savedMediaUri);
            // Flutter app: tapping the saved notification opens the Flutter library.
            naming=FlutterNotificationRoute.open(this,"library",naming);
            PendingIntent openNaming=PendingIntent.getActivity(this,94,naming,mutableFlags());
            b.setContentIntent(openNaming);
            b.addAction(android.R.drawable.ic_menu_edit,"파일 이름 정하기",openNaming);
            Intent library=new Intent(this,RecordingLibraryActivity.class);
            library.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
            library=FlutterNotificationRoute.open(this,"library",library);
            PendingIntent openLibrary=PendingIntent.getActivity(this,95,library,mutableFlags());
            b.addAction(android.R.drawable.ic_media_play,"보관함",openLibrary);
            Intent direct=new Intent(this,RecordedMediaActivity.class);
            direct.setAction("com.church.recordmod.OPEN_FINISHED_RECORDING");
            direct.setData(savedMediaUri);
            direct.putExtra(RecordedMediaActivity.EXTRA_MEDIA_URI,savedMediaUri.toString());
            direct.putExtra(RecordedMediaActivity.EXTRA_MIME,savedMediaMime);
            direct.putExtra(RecordedMediaActivity.EXTRA_FILENAME,savedMediaName);
            direct.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK|Intent.FLAG_ACTIVITY_CLEAR_TOP|
                Intent.FLAG_ACTIVITY_SINGLE_TOP|Intent.FLAG_GRANT_READ_URI_PERMISSION);
            direct=FlutterNotificationRoute.open(this,"library",direct);
            PendingIntent play=PendingIntent.getActivity(this,97,direct,mutableFlags());
            b.addAction(android.R.drawable.ic_media_play,"저장 파일 재생",play);
        }else if(recoveryPending){
            Intent library=new Intent(this,RecordingLibraryActivity.class);
            library.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK|Intent.FLAG_ACTIVITY_CLEAR_TOP);
            library=FlutterNotificationRoute.open(this,"library",library);
            PendingIntent open=PendingIntent.getActivity(this,98,library,mutableFlags());
            b.setContentIntent(open);
            b.addAction(android.R.drawable.ic_menu_save,"보관함 열기",open);
        }else{
            Intent schedules=new Intent(this,RecordingScheduleActivity.class);
            schedules=FlutterNotificationRoute.open(this,"schedule",schedules);
            PendingIntent open=PendingIntent.getActivity(this,96,schedules,mutableFlags());
            b.setContentIntent(open);
        }
        return b.build();
    }
    private void updateStatus() {
        long now=SystemClock.elapsedRealtime();
        if(now-lastUiUpdate<1300) return;
        lastUiUpdate=now;
        widgetState=state;
        publicBytes=written;
        NotificationManager nm=(NotificationManager)getSystemService(NOTIFICATION_SERVICE);
        nm.notify(ID,notifyBuild(state,true));
        ChurchQuickWidget.updateAll(this);
    }
    @Override public void onTimeout(int startId,int fgsType) {
        AppLog.w("ChurchRecorder","FGS_TIMEOUT type="+fgsType+" active="+activeNow);
        if(task!=null&&currentEnd!=null){
            finishCapture(captureToken(),false);
        }else{
            stopForeground(true);
            stopSelf(startId);
        }
    }
    @Override public void onDestroy() {
        if(instance==this)instance=null;
        progressHandler.removeCallbacksAndMessages(null);
        running=false;
        interruptCapture();
        super.onDestroy();
    }
    @Override public IBinder onBind(Intent intent){return null;}
}
