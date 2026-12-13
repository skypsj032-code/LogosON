package com.church.recordmod;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Context;
import android.content.Intent;
import android.content.SharedPreferences;
import android.graphics.ImageFormat;
import android.media.AudioAttributes;
import android.media.Image;
import android.media.ImageReader;
import android.media.MediaPlayer;
import android.media.session.MediaSession;
import android.media.session.PlaybackState;
import android.media.MediaMetadata;
import android.net.Uri;
import android.os.Build;
import android.os.Bundle;
import android.os.Handler;
import android.os.SystemClock;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;
import android.util.Log;
import android.view.Surface;
import android.view.SurfaceHolder;
import android.widget.Toast;
import java.lang.ref.WeakReference;

/**
 * One foreground MediaPlayer owns the stream for the entire session. Video
 * surfaces can be attached/detached without pausing or rebuilding its audio.
 * The player outlives home/settings/portrait transitions.
 */
public final class PlaybackSessionService extends Service {
    public static final String ACTION_PLAY="com.church.recordmod.SESSION_PLAY";
    public static final String ACTION_PAUSE="com.church.recordmod.SESSION_PAUSE";
    public static final String ACTION_RESUME="com.church.recordmod.SESSION_RESUME";
    public static final String ACTION_TOGGLE="com.church.recordmod.SESSION_TOGGLE";
    public static final String ACTION_STOP="com.church.recordmod.SESSION_STOP";
    public static final String ACTION_PIP_LISTEN="com.church.recordmod.PIP_LISTEN";
    public static final String ACTION_RECORD_VIDEO="com.church.recordmod.SESSION_RECORD_VIDEO";
    public static final String ACTION_RECORD_AUDIO="com.church.recordmod.SESSION_RECORD_AUDIO";
    public static final String EXTRA_URL="session_url";
    public static final String EXTRA_TITLE="session_title";
    public static final String EXTRA_LIVE="session_live";
    public static final String EXTRA_RESUME_KEY="session_sermon_resume_key";
    private static final String EXTRA_POSITION="session_handoff_position";
    private static final String EXTRA_SAVED="session_saved_handoff";
    private static final String CHANNEL="church_playback_session_v5";
    private static final int NOTIFY_ID=9611;
    private static final String PREFS="church_playback_session_state";
    private static final String TAG="ChurchSession";
    private static volatile PlaybackSessionService active;
    private static SavedPlaybackRecovery.Result pendingRecovery;
    private static WeakReference<PersistentVideoSurface> currentView=
        new WeakReference<PersistentVideoSurface>(null);

    private final Handler main=new Handler(Looper.getMainLooper());
    private MediaPlayer media;
    private MediaSession mediaSession;
    private SavedPlaybackRecovery.Result ownedRecovery;
    private SurfaceHolder surface;
    private String currentUrl;
    private String currentTitle="연세중앙교회 영상";
    private boolean live;
    private boolean listeningMode;
    private boolean pipListeningExitInProgress;
    private boolean manuallyPaused;
    private boolean ready;
    private boolean videoRendered;
    private boolean destroyed;
    private int retries;
    private int prepareFailureRetries;
    private int resumePosition;
    private String sermonResumeKey;
    private int videoRecoveryAttempts;
    private boolean videoRecoveryPending;
    private long lastPersist;
    private long lastSurfaceChangeUptimeMs;
    // Off-screen sink so MediaPlayer is never switched to setDisplay(null)
    // (which flushes audio) while no visible SurfaceView exists.
    private ImageReader parkingReader;
    private Surface parkingSurface;
    private final Runnable heartbeat=new Runnable(){
        @Override public void run(){
            if(destroyed || media==null)return;
            long now=System.currentTimeMillis();
            if(now-lastPersist>=12000){
                savePlaybackSnapshot();lastPersist=now;
            }
            main.postDelayed(this,6000);
        }
    };

    public static PlaybackSessionService get(){return active;}
    public static void attachView(PersistentVideoSurface view){
        currentView=new WeakReference<PersistentVideoSurface>(view);
        PlaybackSessionService srv=active;
        if(srv!=null){
            // Keep the current display until the incoming surface is ready.
            // Its own destruction callback handles any necessary detach.
            if(view.hasSurface())srv.attach(view.getHolder());
            srv.dispatchState();
        }
    }
    public static void removeView(PersistentVideoSurface view){
        if(currentView.get()==view)currentView.clear();
        PlaybackSessionService srv=active;
        if(srv==null)return;
        SurfaceHolder lost=view.getHolder();
        if(srv.surface!=lost)return;
        PersistentVideoSurface keeper=currentView.get();
        if(keeper!=null&&keeper!=view&&keeper.hasSurface()){
            playerLog("SURFACE_HANDOFF from="+view+" to="+keeper);
            srv.attach(keeper.getHolder());
            return;
        }
        // No replacement yet: park the player on an off-screen surface right now,
        // before this SurfaceView's native surface is destroyed. Never go through
        // setDisplay(null), which cuts the audio.
        playerLog("SURFACE_PARK_REQUEST view="+view);
        srv.attach(null);
    }
    public static void start(Context context,String url,String title,boolean live){
        start(context,url,title,live,null);
    }
    public static void start(Context context,String url,String title,boolean live,String resumeKey){
        Intent request=new Intent(context,PlaybackSessionService.class);
        request.setAction(ACTION_PLAY).putExtra(EXTRA_URL,url)
            .putExtra(EXTRA_TITLE,title).putExtra(EXTRA_LIVE,live);
        if(resumeKey!=null&&!resumeKey.isEmpty())
            request.putExtra(EXTRA_RESUME_KEY,resumeKey);
        CoverNowPlayingActivity.rememberStream(context,url,title,live);
        ForegroundServiceStarts.launch(context,request);
    }
    /** Transfer a saved video at its current position without modifying it. */
    public static void startSaved(Context context,String url,String title,int position,
                                  SavedPlaybackRecovery.Result recovery){
        if(!PlaybackSource.isSaved(url))throw new IllegalArgumentException("저장 영상 주소 오류");
        if(pendingRecovery!=null&&pendingRecovery!=recovery)pendingRecovery.deleteTemporary();
        pendingRecovery=recovery;
        Intent request=new Intent(context,PlaybackSessionService.class);
        request.setAction(ACTION_PLAY).putExtra(EXTRA_URL,url).putExtra(EXTRA_TITLE,title)
            .putExtra(EXTRA_LIVE,false).putExtra(EXTRA_POSITION,Math.max(0,position))
            .putExtra(EXTRA_SAVED,true);
        if(!ForegroundServiceStarts.launch(context,request)){
            pendingRecovery=null;
            throw new IllegalStateException("재생 세션을 백그라운드에서 시작하지 못했습니다");
        }
    }
    public static void command(Context context,String action){
        Intent i=new Intent(context,PlaybackSessionService.class);
        i.setAction(action);
        // Only send commands to an already running service.
        if(active!=null)context.startService(i);
    }
    public static boolean hasSession(){
        return active!=null && active.currentUrl!=null;
    }
    public static String sessionUrl(){
        return active==null?null:active.currentUrl;
    }
    public static void recordingStateChanged(){
        PlaybackSessionService session=active;
        if(session!=null)session.main.post(()->{
            if(active==session)session.refreshNotification();
        });
    }

    @Override public void onCreate(){
        super.onCreate();
        active=this;destroyed=false;
        mediaSession=new MediaSession(this,"연세중앙교회 영상");
        mediaSession.setFlags(MediaSession.FLAG_HANDLES_MEDIA_BUTTONS|
            MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS);
        mediaSession.setCallback(new MediaSession.Callback(){
            @Override public void onPlay(){userResume();}
            @Override public void onPause(){userPause();}
            @Override public void onStop(){stopByUser();}
            @Override public void onSeekTo(long pos){seek((int)Math.max(0,Math.min(Integer.MAX_VALUE,pos)));}
            @Override public void onCustomAction(String action,Bundle extras){
                if(ACTION_RECORD_VIDEO.equals(action))recordFromNotification(false);
                else if(ACTION_RECORD_AUDIO.equals(action))recordFromNotification(true);
            }
        });
        mediaSession.setActive(true);
        // A video surface may already exist when Android starts the service.
        // Attach it before preparing the MediaPlayer to avoid a black frame.
        PersistentVideoSurface view=currentView.get();
        if(view!=null && view.hasSurface())attach(view.getHolder());
        if(Build.VERSION.SDK_INT>=26){
            NotificationManager manager=(NotificationManager)getSystemService(NOTIFICATION_SERVICE);
            manager.createNotificationChannel(new NotificationChannel(CHANNEL,
                "연세중앙교회 끊김 없는 영상 재생",NotificationManager.IMPORTANCE_LOW));
        }
    }

    @Override public int onStartCommand(Intent intent,int flags,int startId){
        String action=intent==null?null:intent.getAction();
        if(ACTION_STOP.equals(action)){
            stopByUser();
            return START_NOT_STICKY;
        }
        if(ACTION_PIP_LISTEN.equals(action)){
            if(currentUrl==null){abortForegroundExit("재생 중인 영상이 없어요");return START_NOT_STICKY;}
            listenFromPip();return START_STICKY;
        }
        if(ACTION_RECORD_VIDEO.equals(action)||ACTION_RECORD_AUDIO.equals(action)){
            recordFromNotification(ACTION_RECORD_AUDIO.equals(action));
            if(currentUrl==null){abortForegroundExit("재생 중인 영상이 없어요");return START_NOT_STICKY;}
            return START_STICKY;
        }
        if(ACTION_PAUSE.equals(action)){
            userPause();return START_STICKY;
        }
        if(ACTION_TOGGLE.equals(action)){
            if(isPlaying())userPause();else userResume();
            return START_STICKY;
        }
        if(ACTION_RESUME.equals(action)){
            userResume();return START_STICKY;
        }
        if(ACTION_PLAY.equals(action)){
            String url=intent.getStringExtra(EXTRA_URL);
            if(!PlaybackSource.supported(url)){
                abortForegroundExit("재생할 수 없는 주소예요");
                return START_NOT_STICKY;
            }
            boolean handoff=intent.getBooleanExtra(EXTRA_SAVED,false);
            SavedPlaybackRecovery.Result transferred=handoff?pendingRecovery:null;
            if(handoff)pendingRecovery=null;
            String title=intent.getStringExtra(EXTRA_TITLE);
            boolean isLive=intent.getBooleanExtra(EXTRA_LIVE,false);
            String resumeKey=intent.getStringExtra(EXTRA_RESUME_KEY);
            if(url.equals(currentUrl)&&media!=null){
                if(transferred!=null&&ownedRecovery!=transferred){
                    if(ownedRecovery!=null)ownedRecovery.deleteTemporary();
                    ownedRecovery=transferred;
                }
                if(handoff){resumePosition=Math.max(0,intent.getIntExtra(EXTRA_POSITION,0));
                    seek(resumePosition);userResume();}
                // Returning from PiP, settings or home must not restart the stream.
                PersistentVideoSurface view=currentView.get();
                if(view!=null&&view.hasSurface())attach(view.getHolder());
                dispatchState();
                ForegroundServiceNotifications.promote(this, NOTIFY_ID, notification(),
                    ForegroundServiceNotifications.TYPE_MEDIA_PLAYBACK);
                return START_STICKY;
            }
            SharedPreferences snapshot=getSharedPreferences(PREFS,MODE_PRIVATE);
            int lastPosition=(!isLive && url.equals(snapshot.getString("url",null))
                 &&snapshot.getBoolean("active",false))?snapshot.getInt("position",0):0;
            if(handoff)lastPosition=intent.getIntExtra(EXTRA_POSITION,lastPosition);
            if(!isLive&&!handoff&&resumeKey!=null&&!resumeKey.isEmpty()){
                int saved=SermonPlaybackResume.read(this,resumeKey);
                if(saved>lastPosition)lastPosition=saved;
            }
            if(ownedRecovery!=null&&ownedRecovery!=transferred){
                releaseMedia();ownedRecovery.deleteTemporary();ownedRecovery=null;
            }
            ownedRecovery=transferred;
            open(url,title,isLive,lastPosition,resumeKey);
            return START_STICKY;
        }
        if(intent==null){
            SharedPreferences old=getSharedPreferences(PREFS,MODE_PRIVATE);
            String recover=old.getString("url",null);
            if(old.getBoolean("active",false)&&PlaybackSource.supported(recover)){
                open(recover,old.getString("title","연세중앙교회 영상"),
                    old.getBoolean("live",false),old.getInt("position",0),null);
                return START_STICKY;
            }
        }
        return START_NOT_STICKY;
    }

    private void open(String url,String title,boolean isLive,int position,String resumeKey){
        main.removeCallbacks(heartbeat);
        releaseMedia();
        currentUrl=url;
        Log.i(TAG,"SESSION_START one foreground media player, resumeMs="+position);
        sermonResumeKey=isLive||resumeKey==null||resumeKey.isEmpty()?null:resumeKey;
        currentTitle=(title!=null&&!title.isEmpty())?title:"연세중앙교회 영상";
        if(mediaSession!=null)mediaSession.setMetadata(new MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE,currentTitle)
            .putString(MediaMetadata.METADATA_KEY_ARTIST,"연세중앙교회").build());
        live=isLive;
        listeningMode=false;
        manuallyPaused=false;
        ready=false;
        retries=0;
        prepareFailureRetries=0;
        videoRecoveryAttempts=0;
        videoRecoveryPending=false;
        resumePosition=Math.max(0,position);
        savePlaybackSnapshot();
        ForegroundServiceNotifications.promote(this, NOTIFY_ID, notification(),
            ForegroundServiceNotifications.TYPE_MEDIA_PLAYBACK);
        prepareMedia();
    }

    private void prepareMedia(){
        if(destroyed || currentUrl==null)return;
        releaseMedia();
        ready=false;
        videoRendered=false;
        Log.i(TAG,"SESSION_PREPARE continuous stream");
        try{
            final MediaPlayer player=new MediaPlayer();
            media=player;
            player.setAudioAttributes(new AudioAttributes.Builder()
                .setUsage(AudioAttributes.USAGE_MEDIA)
                .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE).build());
            player.setWakeMode(getApplicationContext(),PowerManager.PARTIAL_WAKE_LOCK);
            player.setDataSource(this,Uri.parse(currentUrl));
            if(surface!=null && surface.getSurface()!=null && surface.getSurface().isValid())
                player.setDisplay(surface);
            player.setOnPreparedListener(p->{
                if(media!=p)return;
                ready=true;retries=0;
                Log.i(TAG,"SESSION_READY player prepared");
                if(!live && resumePosition>0){
                    try{p.seekTo(resumePosition);}catch(Exception ignored){}
                }
                if(!manuallyPaused){
                    try{p.start();}catch(Exception ignored){}
                }
                savePlaybackSnapshot();
                refreshNotification();
                dispatchPrepared(p);
                main.removeCallbacks(heartbeat);
                main.postDelayed(heartbeat,6000);
            });
            player.setOnErrorListener((p,what,extra)->{
                if(media!=p)return true;
                try{resumePosition=Math.max(0,p.getCurrentPosition());}
                catch(Exception ignored){}
                ready=false;
                AppLog.w(TAG,"SESSION_ERROR "+what+"; scheduling retry, userPaused="+manuallyPaused);
                dispatchError(p,what,extra);
                // Do not silently abandon a live stream on a transient error.
                if(!manuallyPaused && currentUrl!=null && retries<UiPolling.MAX_PLAYBACK_ERROR_RETRIES){
                    retries++;
                    int delay=Math.min(30000,2500*Math.min(retries,12));
                    main.postDelayed(()->{
                        if(!destroyed&&media==p&&!manuallyPaused&&currentUrl!=null&&retries<=UiPolling.MAX_PLAYBACK_ERROR_RETRIES)
                            prepareMedia();
                    },delay);
                }else if(!manuallyPaused){
                    manuallyPaused=true;
                    refreshNotification();
                }
                return true;
            });
            player.setOnInfoListener((p,what,extra)->{
                if(media!=p)return false;
                if(what==MediaPlayer.MEDIA_INFO_VIDEO_RENDERING_START){
                    videoRendered=true;
                    videoRecoveryAttempts=0;
                    videoRecoveryPending=false;
                }else if(what==MediaPlayer.MEDIA_INFO_VIDEO_NOT_PLAYING &&
                        recentSurfaceSwitch()){
                    // Right after a player <-> mini player switch the decoder may report
                    // this briefly. Rebuilding MediaPlayer would cut the audio; just re-bind.
                    playerLog("VIDEO_NOT_PLAYING ignored after surface switch");
                    try{if(surface!=null&&surface.getSurface()!=null&&surface.getSurface().isValid())
                        p.setDisplay(surface);}catch(Exception ignored){}
                }else if(what==MediaPlayer.MEDIA_INFO_VIDEO_NOT_PLAYING &&
                        !manuallyPaused && !listeningMode && surface!=null &&
                        surface.getSurface()!=null && surface.getSurface().isValid() &&
                        !videoRecoveryPending && videoRecoveryAttempts<2){
                    // A decoder may fail when a running player changes surfaces.
                    // Retry only twice without disturbing an audio-only session.
                    videoRecoveryPending=true;
                    videoRecoveryAttempts++;
                    try{resumePosition=Math.max(0,p.getCurrentPosition());}catch(Exception ignored){}
                    AppLog.w(TAG,"VIDEO_NOT_PLAYING; retry="+videoRecoveryAttempts);
                    main.postDelayed(()->{
                        if(media!=p||!videoRecoveryPending)return;
                        videoRecoveryPending=false;
                        if(recentSurfaceSwitch())return;
                        if(!destroyed&&!manuallyPaused&&!listeningMode&&
                                surface!=null&&surface.getSurface()!=null&&surface.getSurface().isValid())
                            prepareMedia();
                    },1200);
                }
                return false;
            });
            player.setOnCompletionListener(p->{
                if(media!=p)return;
                if(live && !manuallyPaused){
                    main.postDelayed(()->{
                        if(!destroyed&&media==p&&!manuallyPaused)prepareMedia();
                    },2500);
                }else{
                    manuallyPaused=true;
                    completeSermonResume();
                    savePlaybackSnapshot();
                    refreshNotification();
                    dispatchCompletion(p);
                }
            });
            player.prepareAsync();
            refreshNotification();
        }catch(Exception error){
            ready=false;
            dispatchError(media,-1,-1);
            if(++prepareFailureRetries<=UiPolling.MAX_PREPARE_FAILURE_RETRIES){
                main.postDelayed(()->{
                    if(!destroyed&&currentUrl!=null&&!manuallyPaused)
                        prepareMedia();
                },5500);
            }else{
                manuallyPaused=true;
                refreshNotification();
            }
        }
    }

    public void attach(SurfaceHolder newSurface){
        if(destroyed)return;
        if(surface==newSurface){
            playerLog("SURFACE_ATTACH_NOOP same="+(newSurface!=null));
            return;
        }
        lastSurfaceChangeUptimeMs=SystemClock.uptimeMillis();
        SurfaceHolder previous=surface;
        surface=newSurface;
        playerLog("SURFACE_ATTACH from="+previous+" to="+newSurface
            +" playing="+isPlaying()+" live="+live);
        if(media!=null){
            try{
                if(newSurface==null)parkSurface(media,"detach");
                else media.setDisplay(newSurface);
            }catch(Exception error){
                playerLog("SURFACE_ATTACH_FAIL "+error.getMessage());
                AppLog.w(TAG,"Video surface attachment failed",error);
            }
        }
    }
    /** Route the player's video to an off-screen sink without setDisplay(null). */
    private void parkSurface(MediaPlayer p,String reason){
        Surface park=ensureParkingSurface();
        if(park!=null&&park.isValid()){
            playerLog("SURFACE_PARK reason="+reason);
            p.setSurface(park);
        }else{
            playerLog("SURFACE_PARK_UNAVAILABLE reason="+reason);
            p.setDisplay(null);
        }
    }
    private Surface ensureParkingSurface(){
        if(parkingSurface!=null&&parkingSurface.isValid())return parkingSurface;
        releaseParkingSurface();
        try{
            int format=Build.VERSION.SDK_INT>=23?ImageFormat.PRIVATE:ImageFormat.YUV_420_888;
            final ImageReader reader=ImageReader.newInstance(16,16,format,3);
            reader.setOnImageAvailableListener(r->{
                Image image=null;
                try{image=r.acquireLatestImage();}
                catch(Exception ignored){}
                finally{
                    if(image!=null){try{image.close();}catch(Exception ignored){}}
                }
            },main);
            parkingReader=reader;
            parkingSurface=reader.getSurface();
        }catch(Exception error){
            AppLog.w(TAG,"Parking surface unavailable",error);
            parkingReader=null;parkingSurface=null;
        }
        return parkingSurface;
    }
    private void releaseParkingSurface(){
        ImageReader reader=parkingReader;
        parkingReader=null;parkingSurface=null;
        if(reader!=null){
            try{reader.setOnImageAvailableListener(null,null);}catch(Exception ignored){}
            try{reader.close();}catch(Exception ignored){}
        }
    }
    private boolean recentSurfaceSwitch(){
        return lastSurfaceChangeUptimeMs>0 &&
            SystemClock.uptimeMillis()-lastSurfaceChangeUptimeMs<2500L;
    }
    private static void playerLog(String message){
        Log.i("LogosboxPlayer",message);
    }
    public void userPause(){
        playerLog("USER_PAUSE playing="+isPlaying()+" live="+live);
        Log.i(TAG,"USER_PAUSE pressed");
        manuallyPaused=true;
        if(media!=null&&ready){
            try{if(media.isPlaying())media.pause();}catch(Exception ignored){}
        }
        savePlaybackSnapshot();
        refreshNotification();
        dispatchState();
    }
    public void userResume(){
        playerLog("USER_RESUME prepared="+ready+" live="+live);
        Log.i(TAG,"USER_RESUME pressed");
        manuallyPaused=false;
        if(media!=null&&ready){
            try{media.start();}catch(Exception ignored){}
        }else if(currentUrl!=null)prepareMedia();
        savePlaybackSnapshot();
        refreshNotification();
        dispatchState();
    }
    public void seek(int ms){
        if(!live && ready && media!=null){
            try{media.seekTo(Math.max(0,ms));}catch(Exception ignored){}
            savePlaybackSnapshot();
        }
    }
    public boolean isPlaying(){
        try{return ready&&media!=null&&media.isPlaying();}catch(Exception ignored){return false;}
    }
    public boolean isPrepared(){return ready;}
    boolean isCurrentSource(String url){return url.equals(currentUrl);}
    boolean hasRenderedVideo(){return videoRendered;}
    String sessionTitle(){return currentTitle;}
    public boolean isPausedByUser(){return manuallyPaused;}
    public int getPosition(){
        try{return ready&&media!=null?Math.max(0,media.getCurrentPosition()):resumePosition;}
        catch(Exception ignored){return 0;}
    }
    public int getDuration(){
        try{return ready&&media!=null?Math.max(0,media.getDuration()):0;}
        catch(Exception ignored){return 0;}
    }
    public int getBufferPercentage(){return 0;}
    public boolean isLive(){return live;}
    public boolean isListeningMode(){return listeningMode;}
    public void setListeningMode(boolean value){
        if(listeningMode==value)return;
        listeningMode=value;
        refreshNotification();
    }
    private void listenFromPip(){
        if(currentUrl==null)return;
        if(!AppSettings.enabled(this,AppSettings.BACKGROUND_AUDIO)){
            Toast.makeText(this,"설정에서 화면 꺼짐 음성 재생을 켜 주세요",Toast.LENGTH_SHORT).show();
            return;
        }
        // Finishing the PiP activity may remove its task. Do not interpret
        // that one transition as the user deliberately stopping playback.
        pipListeningExitInProgress=true;
        main.postDelayed(()->pipListeningExitInProgress=false,5000);
        Log.i(TAG,"PIP_LISTEN preserving playback");
        setListeningMode(true);
        attach(null);
        MobilePlayerActivity.listenFromPip();
        MobileHomeActivity.listenFromPip();
    }
    private void recordFromNotification(boolean audio){
        RecordingShortcutPolicy.Decision decision=RecordingShortcutPolicy.decide(
            audio,RecordingService.activeNow,RecordingService.recordingAudioNow,
            RecordingService.finishingNow,currentUrl,
            AppSettings.enabled(this,audio?AppSettings.AUDIO_RECORD:AppSettings.VIDEO_RECORD),
            AppSettings.wifiAllowed(this));
        Log.i(TAG,"NOTIFICATION_RECORD audio="+audio+" decision="+decision);
        if(decision==RecordingShortcutPolicy.Decision.START_AUDIO ||
                decision==RecordingShortcutPolicy.Decision.START_VIDEO){
            Intent start=new Intent(this,RecordingService.class)
                .setAction(RecordingService.ACTION_START)
                .putExtra(RecordingService.EXTRA_URL,currentUrl)
                .putExtra(RecordingService.EXTRA_IS_LIVE,live)
                .putExtra(RecordingService.EXTRA_MODE,audio?RecordingService.MODE_AUDIO:"video");
            if(!ForegroundServiceStarts.launch(this,start)){
                AppLog.e(TAG,"Recording start from notification denied");
                Toast.makeText(this,"녹화·녹음을 시작하지 못했어요. 앱에서 다시 시도해 주세요",Toast.LENGTH_LONG).show();
            }
        }else if(decision==RecordingShortcutPolicy.Decision.STOP){
            try{startService(new Intent(this,RecordingService.class).setAction(RecordingService.ACTION_STOP));}
            catch(Exception error){
                AppLog.e(TAG,"Recording stop from notification failed",error);
                Toast.makeText(this,"녹화·녹음 중지를 요청하지 못했어요",Toast.LENGTH_LONG).show();
            }
        }else{
            String message=decision==RecordingShortcutPolicy.Decision.BUSY?
                "진행 중인 녹화·녹음을 먼저 중지해 주세요":
                decision==RecordingShortcutPolicy.Decision.SAVING?"이전 녹화 파일을 저장하고 있어요":
                decision==RecordingShortcutPolicy.Decision.DISABLED?"설정에서 해당 녹화·녹음 기능을 켜 주세요":
                decision==RecordingShortcutPolicy.Decision.WIFI_REQUIRED?"Wi-Fi 전용 녹화 설정을 확인해 주세요":
                "현재 영상은 녹화·녹음을 지원하지 않아요";
            Toast.makeText(this,message,Toast.LENGTH_SHORT).show();
        }
    }
    public MediaPlayer getMedia(){return media;}
    public String getTitle(){return currentTitle;}

    private void dispatchState(){
        PersistentVideoSurface view=currentView.get();
        if(view!=null)view.onSessionChanged(this);
    }
    private void dispatchPrepared(MediaPlayer m){
        PersistentVideoSurface view=currentView.get();
        if(view!=null)view.onSessionReady(m);
    }
    private void dispatchError(MediaPlayer m,int what,int extra){
        PersistentVideoSurface view=currentView.get();
        if(view!=null)view.onSessionError(m,what,extra);
    }
    private void dispatchCompletion(MediaPlayer m){
        PersistentVideoSurface view=currentView.get();
        if(view!=null)view.onSessionComplete(m);
    }
    private void savePlaybackSnapshot(){
        if(currentUrl==null)return;
        persistSermonResume();
        getSharedPreferences(PREFS,MODE_PRIVATE).edit()
            .putString("url",currentUrl)
            .putString("title",currentTitle)
            .putBoolean("live",live)
            .putInt("position",live?0:getPosition())
            .putBoolean("active",!manuallyPaused)
            .apply();
    }
    private PendingIntent playerIntent(){
        Intent intent=new Intent(this,MobilePlayerActivity.class);
        intent.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK|Intent.FLAG_ACTIVITY_SINGLE_TOP|
            Intent.FLAG_ACTIVITY_CLEAR_TOP);
        intent.putExtra(PlaybackSource.isSaved(currentUrl)?"savedVideoUrl":live?"liveUrl":"bannerUrl",currentUrl);
        intent.putExtra("session_title",currentTitle);
        int flags=PendingIntent.FLAG_UPDATE_CURRENT;
        if(Build.VERSION.SDK_INT>=23)flags|=PendingIntent.FLAG_IMMUTABLE;
        return PendingIntent.getActivity(this,951,intent,flags);
    }
    private void updateMediaSession(){
        if(mediaSession==null)return;
        int state=manuallyPaused?PlaybackState.STATE_PAUSED:
            (ready?PlaybackState.STATE_PLAYING:PlaybackState.STATE_BUFFERING);
        long pos=live?PlaybackState.PLAYBACK_POSITION_UNKNOWN:getPosition();
        long options=PlaybackState.ACTION_PLAY|PlaybackState.ACTION_PAUSE|
                PlaybackState.ACTION_PLAY_PAUSE|PlaybackState.ACTION_STOP;
        if(!live)options|=PlaybackState.ACTION_SEEK_TO;
        PlaybackState.Builder stateBuilder=new PlaybackState.Builder()
            .setActions(options)
            .setState(state,pos,manuallyPaused?0f:1f);
        if(showRecordingActions()){
            stateBuilder.addCustomAction(ACTION_RECORD_VIDEO,recordLabel(false),recordIcon(false));
            stateBuilder.addCustomAction(ACTION_RECORD_AUDIO,recordLabel(true),recordIcon(true));
        }
        mediaSession.setPlaybackState(stateBuilder.build());
    }
    private boolean showRecordingActions(){
        return RecordingShortcutPolicy.supports(currentUrl) || RecordingService.activeNow || RecordingService.finishingNow;
    }
    private String recordLabel(boolean audio){
        if(RecordingService.finishingNow&&RecordingService.recordingAudioNow==audio)
            return audio?"녹음 저장 중":"녹화 저장 중";
        if(RecordingService.activeNow && RecordingService.recordingAudioNow==audio)
            return audio?"녹음 중지":"녹화 중지";
        return audio?"음성 녹음":"영상 녹화";
    }
    private int recordIcon(boolean audio){
        String name=audio?"logos_record_audio":"logos_record_video";
        int id=getResources().getIdentifier(name,"drawable",getPackageName());
        return id!=0?id:(audio?android.R.drawable.ic_btn_speak_now:android.R.drawable.presence_video_online);
    }
    private PendingIntent control(String action,int request){
        Intent command=new Intent(this,PlaybackSessionService.class);
        command.setAction(action);
        int flags=PendingIntent.FLAG_UPDATE_CURRENT;
        if(Build.VERSION.SDK_INT>=23)flags|=PendingIntent.FLAG_IMMUTABLE;
        return PendingIntent.getService(this,request,command,flags);
    }
    private Notification notification(){
        updateMediaSession();
        Notification.Builder b=Build.VERSION.SDK_INT>=26?
            new Notification.Builder(this,CHANNEL):new Notification.Builder(this);
        b.setSmallIcon(android.R.drawable.ic_media_play)
         .setContentTitle(currentTitle)
         .setContentText(manuallyPaused?"일시정지됨 · 눌러 재생 화면 열기":
                          (listeningMode?"듣기 모드 · 화면 잠금 중에도 재생":
                           "영상 재생 중 · 눌러 재생 화면 열기"))
         .setOngoing(!manuallyPaused)
         .setOnlyAlertOnce(true)
         .setGroup("church_active_media_playback")
         .setCategory(Notification.CATEGORY_TRANSPORT)
         .setContentIntent(playerIntent());
        if(mediaSession!=null){
            mediaSession.setSessionActivity(playerIntent());
            if(Build.VERSION.SDK_INT>=21)
                b.setStyle(new Notification.MediaStyle().setMediaSession(mediaSession.getSessionToken())
                    .setShowActionsInCompactView(showRecordingActions()?new int[]{0,1,2}:new int[]{0,1}));
        }
        if(manuallyPaused)
            b.addAction(android.R.drawable.ic_media_play,"계속 재생",control(ACTION_RESUME,953));
        else
            b.addAction(android.R.drawable.ic_media_pause,"일시정지",control(ACTION_PAUSE,953));
        if(showRecordingActions()){
            b.addAction(recordIcon(false),recordLabel(false),control(ACTION_RECORD_VIDEO,954));
            b.addAction(recordIcon(true),recordLabel(true),control(ACTION_RECORD_AUDIO,955));
        }
        Intent stop=new Intent(this,PlaybackSessionService.class);
        stop.setAction(ACTION_STOP);
        int flags=PendingIntent.FLAG_UPDATE_CURRENT;
        if(Build.VERSION.SDK_INT>=23)flags|=PendingIntent.FLAG_IMMUTABLE;
        PendingIntent stopAction=PendingIntent.getService(this,952,stop,flags);
        b.addAction(android.R.drawable.ic_menu_close_clear_cancel,"영상 종료",stopAction);
        return b.build();
    }
    private void refreshNotification(){
        if(currentUrl==null)return;
        NotificationManager manager=(NotificationManager)getSystemService(NOTIFICATION_SERVICE);
        manager.notify(NOTIFY_ID,notification());
    }
    private Notification placeholderNotification(String text){
        Notification.Builder b=Build.VERSION.SDK_INT>=26?
            new Notification.Builder(this,CHANNEL):new Notification.Builder(this);
        return b.setSmallIcon(android.R.drawable.ic_media_play)
            .setContentTitle(currentTitle)
            .setContentText(text==null||text.isEmpty()?"연세중앙교회 영상":text)
            .setOngoing(false).setOnlyAlertOnce(true).build();
    }
    private void abortForegroundExit(String text){
        try{
            ForegroundServiceNotifications.promote(this, NOTIFY_ID, placeholderNotification(text),
                ForegroundServiceNotifications.TYPE_MEDIA_PLAYBACK);
            if(Build.VERSION.SDK_INT>=24)stopForeground(STOP_FOREGROUND_REMOVE);
            else stopForeground(true);
        }catch(Exception ignored){}
        stopSelf();
    }
    private void persistSermonResume(){
        if(live||sermonResumeKey==null)return;
        SermonPlaybackResume.save(this,sermonResumeKey,getPosition(),getDuration());
    }
    /** Natural end: apply 15s rules so near-end positions clear stored resume. */
    private void completeSermonResume(){
        if(live||sermonResumeKey==null)return;
        int duration=getDuration();
        int position=getPosition();
        if(duration>0)position=Math.max(position,duration);
        SermonPlaybackResume.save(this,sermonResumeKey,position,duration);
    }
    private void stopByUser(){
        Log.i(TAG,"USER_STOP pressed");
        persistSermonResume();
        sermonResumeKey=null;
        getSharedPreferences(PREFS,MODE_PRIVATE).edit().putBoolean("active",false).remove("url").apply();
        main.removeCallbacksAndMessages(null);
        releaseMedia();
        if(ownedRecovery!=null){ownedRecovery.deleteTemporary();ownedRecovery=null;}
        currentUrl=null;
        listeningMode=false;
        manuallyPaused=true;
        ready=false;
        dispatchState();
        stopForeground(true);
        stopSelf();
    }
    private void releaseMedia(){
        if(media!=null){
            try{media.reset();}catch(Exception ignored){}
            try{media.release();}catch(Exception ignored){}
            media=null;
        }
        releaseParkingSurface();
        ready=false;
    }
    @Override public void onTaskRemoved(Intent rootIntent){
        // Recents swipe is an explicit exit, unlike Home or screen lock.
        // RecordingService is independent and must keep saving recordings.
        if(pipListeningExitInProgress && listeningMode){
            pipListeningExitInProgress=false;
            Log.i(TAG,"PIP_LISTEN task removed; keeping audio");
            super.onTaskRemoved(rootIntent);
            return;
        }
        stopByUser();
        super.onTaskRemoved(rootIntent);
    }
    @Override public void onDestroy(){
        destroyed=true;
        if(active==this)active=null;
        main.removeCallbacksAndMessages(null);
        releaseMedia();
        releaseParkingSurface();
        if(mediaSession!=null){
            try{mediaSession.setActive(false);mediaSession.release();}
            catch(Exception ignored){}
            mediaSession=null;
        }
        super.onDestroy();
    }
    @Override public IBinder onBind(Intent intent){return null;}
}
